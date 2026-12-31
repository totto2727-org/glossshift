// In-process macOS selection capture for GlossShift (Swift 5.10 / Swift 6).
// Stage 1 (primary): pure macOS Accessibility API (frontmost app resolution,
// lazy AX tree activation for Electron/Chromium/browsers, multi-strategy selection
// extraction, bounded ancestor walk, and bounded focused-window AXWebArea search).
// Stage 2 (fallback, only when AX returns .unsupported): Copy -> Clipboard capture
// (AXPress on the standard Copy menu item, then synthetic Cmd+C via privateState
// CGEvent), fail-closed when changeCount does not advance, and immediate pasteboard
// snapshot restore. Never leaks raw OS errors, clipboard contents, or selected text.

import AppKit
import ApplicationServices
import Foundation

private let gsSelectionTimeoutSeconds: Float = 0.5
private let gsMaxSelectionBytes = 1_048_576
private let gsLazyAXPollAttempts = 10
private let gsLazyAXPollIntervalSeconds: TimeInterval = 0.02
private let gsMaxAncestorDepth = 8
private let gsMaxBfsNodes = 48
private let gsMaxBfsDepth = 6
private let gsMaxBfsChildrenSliceHalf = 12

private let gsClipboardPollIntervalSeconds: TimeInterval = 0.015
private let gsCopyMenuPollAttempts = 6
private let gsSyntheticCopyPollAttempts = 15
private let gsAnsiCKeyCode: CGKeyCode = 8
private let gsMaxMenuSearchNodes = 192
private let gsMaxMenuSearchDepth = 4
private let gsMaxMenuItemsPerMenu = 48
private let gsMaxTopLevelMenus = 12

// Declared as String (not CFString) for Swift 6 Sendable strict concurrency.
private let gsAttrManualAccessibility = "AXManualAccessibility"
private let gsAttrEnhancedUserInterface = "AXEnhancedUserInterface"
private let gsAttrSelectedTextMarkerRange = "AXSelectedTextMarkerRange"
private let gsAttrStringForTextMarkerRange = "AXStringForTextMarkerRange"

private let gsSelectionCandidateRoles: Set<String> = [
    "AXWebArea",
    kAXTextAreaRole as String,
    kAXTextFieldRole as String,
    kAXStaticTextRole as String,
    kAXGroupRole as String,
]

private let gsNonExpandableChromeRoles: Set<String> = [
    kAXButtonRole as String,
    kAXImageRole as String,
    kAXScrollBarRole as String,
    kAXMenuButtonRole as String,
    kAXPopUpButtonRole as String,
    kAXCheckBoxRole as String,
    kAXRadioButtonRole as String,
    kAXSliderRole as String,
    kAXProgressIndicatorRole as String,
    kAXBusyIndicatorRole as String,
    kAXIncrementorRole as String,
    kAXRulerRole as String,
    kAXMatteRole as String,
    kAXGrowAreaRole as String,
    kAXToolbarRole as String,
    kAXMenuBarRole as String,
    kAXMenuRole as String,
    kAXMenuItemRole as String,
    kAXStaticTextRole as String,
]

private struct GlossShiftSelectionPayload: Encodable {
    let schemaVersion: Int = 1
    let kind: String
    var text: String? = nil
    var code: String? = nil
}

private enum GlossShiftExtractResult {
    case found(String)
    case emptySupported
    case unsupported
}

private struct GlossShiftAXElementBox: Hashable {
    let element: AXUIElement

    init(_ element: AXUIElement) {
        self.element = element
    }

    static func == (lhs: GlossShiftAXElementBox, rhs: GlossShiftAXElementBox) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(element))
    }
}

private struct GlossShiftPasteboardSnapshot: Sendable {
    let initialChangeCount: Int
    let items: [[(String, Data)]]
}

private func gsEncodeSelectionPayload(_ payload: GlossShiftSelectionPayload) -> String {
    guard let data = try? JSONEncoder().encode(payload),
          let text = String(data: data, encoding: .utf8)
    else {
        return "{\"schemaVersion\":1,\"kind\":\"error\",\"code\":\"selection-unavailable\"}"
    }
    return text
}

private func gsSelectionErrorJson(_ code: String) -> String {
    gsEncodeSelectionPayload(GlossShiftSelectionPayload(kind: "error", code: code))
}

private func gsFinalizeSelectionText(_ text: String) -> String {
    guard gsIsNonBlank(text) else {
        return gsSelectionErrorJson("no-selection")
    }
    guard text.utf8.count <= gsMaxSelectionBytes else {
        return gsSelectionErrorJson("selection-too-large")
    }
    return gsEncodeSelectionPayload(GlossShiftSelectionPayload(kind: "selection", text: text))
}

private func gsIsNonBlank(_ text: String) -> Bool {
    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

private func gsAsAXUIElement(_ value: CFTypeRef?) -> AXUIElement? {
    guard let value = value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
        return nil
    }
    return unsafeDowncast(value, to: AXUIElement.self)
}

private func gsAsAXValue(_ value: CFTypeRef?) -> AXValue? {
    guard let value = value, CFGetTypeID(value) == AXValueGetTypeID() else {
        return nil
    }
    return unsafeDowncast(value, to: AXValue.self)
}

private func gsAsString(_ value: CFTypeRef?) -> String? {
    guard let value = value, CFGetTypeID(value) == CFStringGetTypeID() else {
        return nil
    }
    return value as? String
}

private func gsAsBool(_ value: CFTypeRef?) -> Bool? {
    guard let value = value else { return nil }
    let typeID = CFGetTypeID(value)
    if typeID == CFBooleanGetTypeID() {
        return CFBooleanGetValue(unsafeDowncast(value, to: CFBoolean.self))
    }
    if typeID == CFNumberGetTypeID() {
        return (value as? NSNumber)?.boolValue
    }
    return nil
}

private func gsAsInt(_ value: CFTypeRef?) -> Int? {
    guard let value = value, CFGetTypeID(value) == CFNumberGetTypeID() else {
        return nil
    }
    return (value as? NSNumber)?.intValue
}

private func gsAsAXUIElementArray(_ value: CFTypeRef?) -> [AXUIElement] {
    guard let value = value,
          CFGetTypeID(value) == CFArrayGetTypeID(),
          let items = value as? [AnyObject]
    else {
        return []
    }
    return items.compactMap { gsAsAXUIElement($0) }
}

private func gsRunOnMainThread<T: Sendable>(_ work: @MainActor @Sendable () -> T) -> T {
    if Thread.isMainThread {
        return MainActor.assumeIsolated(work)
    }
    return DispatchQueue.main.sync {
        MainActor.assumeIsolated(work)
    }
}

private func gsFrontmostApplicationPid() -> pid_t? {
    gsRunOnMainThread {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }
}

private func gsResolveFrontmostAppElement(systemWide: AXUIElement) -> AXUIElement? {
    var focusedAppValue: CFTypeRef?
    if AXUIElementCopyAttributeValue(
        systemWide,
        kAXFocusedApplicationAttribute as CFString,
        &focusedAppValue
    ) == .success,
        let appElement = gsAsAXUIElement(focusedAppValue)
    {
        _ = AXUIElementSetMessagingTimeout(appElement, gsSelectionTimeoutSeconds)
        return appElement
    }
    guard let pid = gsFrontmostApplicationPid(), pid > 0 else {
        return nil
    }
    let appElement = AXUIElementCreateApplication(pid)
    _ = AXUIElementSetMessagingTimeout(appElement, gsSelectionTimeoutSeconds)
    return appElement
}

private func gsRole(of element: AXUIElement) -> String? {
    _ = AXUIElementSetMessagingTimeout(element, gsSelectionTimeoutSeconds)
    var roleValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        element,
        kAXRoleAttribute as CFString,
        &roleValue
    ) == .success else {
        return nil
    }
    return gsAsString(roleValue)
}

private func gsTitle(of element: AXUIElement) -> String? {
    var titleValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        element,
        kAXTitleAttribute as CFString,
        &titleValue
    ) == .success else {
        return nil
    }
    return gsAsString(titleValue)
}

private func gsIsBareContainerRole(_ element: AXUIElement) -> Bool {
    guard let role = gsRole(of: element) else {
        return false
    }
    return role == (kAXWindowRole as String) || role == (kAXApplicationRole as String)
}

private func gsCopyFocusedElement(
    appElement: AXUIElement?,
    systemWide: AXUIElement
) -> AXUIElement? {
    if let appElement = appElement {
        var focusedValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        ) == .success,
            let focused = gsAsAXUIElement(focusedValue)
        {
            _ = AXUIElementSetMessagingTimeout(focused, gsSelectionTimeoutSeconds)
            return focused
        }
    }
    var systemFocusedValue: CFTypeRef?
    if AXUIElementCopyAttributeValue(
        systemWide,
        kAXFocusedUIElementAttribute as CFString,
        &systemFocusedValue
    ) == .success,
        let focused = gsAsAXUIElement(systemFocusedValue)
    {
        _ = AXUIElementSetMessagingTimeout(focused, gsSelectionTimeoutSeconds)
        return focused
    }
    return nil
}

private func gsEnableLazyAccessibility(on appEl: AXUIElement, allowEnhancedUI: Bool) -> Bool {
    var manualValue: CFTypeRef?
    let manualReadStatus = AXUIElementCopyAttributeValue(
        appEl,
        gsAttrManualAccessibility as CFString,
        &manualValue
    )
    if manualReadStatus == .success, gsAsBool(manualValue) == true {
        return false
    }
    let manualSetStatus = AXUIElementSetAttributeValue(
        appEl,
        gsAttrManualAccessibility as CFString,
        kCFBooleanTrue
    )
    if manualSetStatus == .success {
        return true
    }
    if (manualReadStatus == .attributeUnsupported || manualSetStatus == .attributeUnsupported),
       allowEnhancedUI
    {
        var enhancedValue: CFTypeRef?
        let enhancedReadStatus = AXUIElementCopyAttributeValue(
            appEl,
            gsAttrEnhancedUserInterface as CFString,
            &enhancedValue
        )
        if enhancedReadStatus == .success, gsAsBool(enhancedValue) == true {
            return false
        }
        return AXUIElementSetAttributeValue(
            appEl,
            gsAttrEnhancedUserInterface as CFString,
            kCFBooleanTrue
        ) == .success
    }
    return false
}

private func gsEnableElectronManualAXIfDisabled(on appEl: AXUIElement) -> Bool {
    var manualValue: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(
        appEl,
        gsAttrManualAccessibility as CFString,
        &manualValue
    )
    guard status == .success, gsAsBool(manualValue) == false else {
        return false
    }
    return AXUIElementSetAttributeValue(
        appEl,
        gsAttrManualAccessibility as CFString,
        kCFBooleanTrue
    ) == .success
}

private func gsPollFocusedElement(
    appElement: AXUIElement,
    systemWide: AXUIElement,
    initial: AXUIElement?
) -> AXUIElement? {
    var best = initial
    for _ in 0..<gsLazyAXPollAttempts {
        Thread.sleep(forTimeInterval: gsLazyAXPollIntervalSeconds)
        if let candidate = gsCopyFocusedElement(appElement: appElement, systemWide: systemWide) {
            best = candidate
            if !gsIsBareContainerRole(candidate) {
                return candidate
            }
        }
    }
    return best
}

private func gsSliceUTF16(_ text: String, location: Int, length: Int) -> String? {
    let utf16 = text.utf16
    guard location >= 0,
          length > 0,
          location <= utf16.count,
          length <= utf16.count - location
    else {
        return nil
    }
    let start = utf16.index(utf16.startIndex, offsetBy: location)
    let end = utf16.index(start, offsetBy: length)
    return String(utf16[start..<end])
}

private func gsExtractSelection(from element: AXUIElement) -> GlossShiftExtractResult {
    _ = AXUIElementSetMessagingTimeout(element, gsSelectionTimeoutSeconds)
    var sawSupportedEmpty = false

    // Strategy A: kAXSelectedTextAttribute.
    var selectedTextValue: CFTypeRef?
    let selectedStatus = AXUIElementCopyAttributeValue(
        element,
        kAXSelectedTextAttribute as CFString,
        &selectedTextValue
    )
    if selectedStatus == .success {
        if let text = gsAsString(selectedTextValue) {
            if gsIsNonBlank(text) {
                return .found(text)
            }
            sawSupportedEmpty = true
        }
    } else if selectedStatus == .noValue {
        sawSupportedEmpty = true
    }

    // Strategy B: kAXSelectedTextRangeAttribute + kAXStringForRangeParameterizedAttribute / kAXValueAttribute slice.
    var rangeValue: CFTypeRef?
    let rangeStatus = AXUIElementCopyAttributeValue(
        element,
        kAXSelectedTextRangeAttribute as CFString,
        &rangeValue
    )
    if rangeStatus == .success {
        if let axRange = gsAsAXValue(rangeValue), AXValueGetType(axRange) == .cfRange {
            var cfRange = CFRange(location: 0, length: 0)
            if AXValueGetValue(axRange, .cfRange, &cfRange) {
                if cfRange.length == 0 {
                    sawSupportedEmpty = true
                } else if cfRange.length > 0, cfRange.location >= 0 {
                    var rangedStrValue: CFTypeRef?
                    let rangedStatus = AXUIElementCopyParameterizedAttributeValue(
                        element,
                        kAXStringForRangeParameterizedAttribute as CFString,
                        axRange,
                        &rangedStrValue
                    )
                    if rangedStatus == .success, let text = gsAsString(rangedStrValue) {
                        if gsIsNonBlank(text) {
                            return .found(text)
                        }
                        sawSupportedEmpty = true
                    } else {
                        var valueRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(
                            element,
                            kAXValueAttribute as CFString,
                            &valueRef
                        ) == .success,
                            let valueStr = gsAsString(valueRef),
                            let sliced = gsSliceUTF16(
                                valueStr,
                                location: cfRange.location,
                                length: cfRange.length
                            )
                        {
                            if gsIsNonBlank(sliced) {
                                return .found(sliced)
                            }
                            sawSupportedEmpty = true
                        }
                    }
                }
            }
        }
    } else if rangeStatus == .noValue {
        sawSupportedEmpty = true
    }

    // Strategy C: AXSelectedTextMarkerRange + AXStringForTextMarkerRange (Chromium/Electron/WebKit).
    var markerRangeValue: CFTypeRef?
    let markerStatus = AXUIElementCopyAttributeValue(
        element,
        gsAttrSelectedTextMarkerRange as CFString,
        &markerRangeValue
    )
    if markerStatus == .success {
        if let markerRange = markerRangeValue {
            var markerStrValue: CFTypeRef?
            let markerStrStatus = AXUIElementCopyParameterizedAttributeValue(
                element,
                gsAttrStringForTextMarkerRange as CFString,
                markerRange,
                &markerStrValue
            )
            if markerStrStatus == .success, let text = gsAsString(markerStrValue) {
                if gsIsNonBlank(text) {
                    return .found(text)
                }
                sawSupportedEmpty = true
            } else if markerStrStatus == .noValue {
                sawSupportedEmpty = true
            }
        }
    } else if markerStatus == .noValue {
        sawSupportedEmpty = true
    }

    return sawSupportedEmpty ? .emptySupported : .unsupported
}

private func gsWalkAncestors(
    startingFrom start: AXUIElement,
    visited: inout Set<GlossShiftAXElementBox>
) -> GlossShiftExtractResult {
    var current: AXUIElement? = start
    var sawSupportedEmpty = false
    var depth = 0

    while let node = current, depth <= gsMaxAncestorDepth {
        let box = GlossShiftAXElementBox(node)
        if !visited.insert(box).inserted {
            break
        }
        switch gsExtractSelection(from: node) {
        case .found(let text):
            return .found(text)
        case .emptySupported:
            sawSupportedEmpty = true
        case .unsupported:
            break
        }
        if gsRole(of: node) == (kAXApplicationRole as String) {
            break
        }
        var parentValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            node,
            kAXParentAttribute as CFString,
            &parentValue
        ) == .success,
            let parent = gsAsAXUIElement(parentValue)
        else {
            break
        }
        current = parent
        depth += 1
    }
    return sawSupportedEmpty ? .emptySupported : .unsupported
}

private func gsCopyTargetWindow(of appEl: AXUIElement) -> AXUIElement? {
    var focusedWindowValue: CFTypeRef?
    if AXUIElementCopyAttributeValue(
        appEl,
        kAXFocusedWindowAttribute as CFString,
        &focusedWindowValue
    ) == .success,
        let window = gsAsAXUIElement(focusedWindowValue)
    {
        _ = AXUIElementSetMessagingTimeout(window, gsSelectionTimeoutSeconds)
        return window
    }
    var mainWindowValue: CFTypeRef?
    if AXUIElementCopyAttributeValue(
        appEl,
        kAXMainWindowAttribute as CFString,
        &mainWindowValue
    ) == .success,
        let window = gsAsAXUIElement(mainWindowValue)
    {
        _ = AXUIElementSetMessagingTimeout(window, gsSelectionTimeoutSeconds)
        return window
    }
    return nil
}

private func gsBoundedChildren(of element: AXUIElement) -> [AXUIElement] {
    var childrenValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        element,
        kAXChildrenAttribute as CFString,
        &childrenValue
    ) == .success else {
        return []
    }
    let children = gsAsAXUIElementArray(childrenValue)
    let limit = gsMaxBfsChildrenSliceHalf * 2
    guard children.count > limit else {
        return children
    }
    return Array(children.prefix(gsMaxBfsChildrenSliceHalf))
        + Array(children.suffix(gsMaxBfsChildrenSliceHalf))
}

private func gsSearchWindowBFS(
    window: AXUIElement,
    alreadyExtracted: inout Set<GlossShiftAXElementBox>
) -> GlossShiftExtractResult {
    // Keep enqueued separate from alreadyExtracted so ancestor nodes can still expand downward.
    var enqueued: Set<GlossShiftAXElementBox> = [GlossShiftAXElementBox(window)]
    var queue: [(AXUIElement, Int)] = [(window, 0)]
    var head = 0
    var visitedCount = 0
    var sawSupportedEmpty = false

    while head < queue.count, visitedCount < gsMaxBfsNodes {
        let (current, depth) = queue[head]
        head += 1
        visitedCount += 1

        _ = AXUIElementSetMessagingTimeout(current, gsSelectionTimeoutSeconds)
        let role = gsRole(of: current)
        let box = GlossShiftAXElementBox(current)

        if let role = role,
           gsSelectionCandidateRoles.contains(role),
           !alreadyExtracted.contains(box)
        {
            alreadyExtracted.insert(box)
            switch gsExtractSelection(from: current) {
            case .found(let text):
                return .found(text)
            case .emptySupported:
                sawSupportedEmpty = true
            case .unsupported:
                break
            }
        }

        guard depth < gsMaxBfsDepth else {
            continue
        }
        if let role = role, gsNonExpandableChromeRoles.contains(role) {
            continue
        }
        for child in gsBoundedChildren(of: current) {
            let childBox = GlossShiftAXElementBox(child)
            if enqueued.insert(childBox).inserted {
                queue.append((child, depth + 1))
            }
        }
    }

    return sawSupportedEmpty ? .emptySupported : .unsupported
}

private func gsCaptureSelectionViaAX(
    appElement: AXUIElement?,
    systemWide: AXUIElement
) -> GlossShiftExtractResult {
    var focused = gsCopyFocusedElement(appElement: appElement, systemWide: systemWide)
    var triedLazyEnable = false

    if let appElement = appElement, focused == nil || (focused.map { gsIsBareContainerRole($0) } ?? false) {
        triedLazyEnable = true
        let allowEnhancedUI = (focused == nil)
        if gsEnableLazyAccessibility(on: appElement, allowEnhancedUI: allowEnhancedUI) {
            focused = gsPollFocusedElement(
                appElement: appElement,
                systemWide: systemWide,
                initial: focused
            )
        }
    }

    var alreadyExtracted: Set<GlossShiftAXElementBox> = []
    var sawSupportedEmpty = false

    if let currentFocused = focused {
        switch gsWalkAncestors(startingFrom: currentFocused, visited: &alreadyExtracted) {
        case .found(let text):
            return .found(text)
        case .emptySupported:
            sawSupportedEmpty = true
        case .unsupported:
            break
        }
    }

    if !triedLazyEnable, let appElement = appElement, gsEnableElectronManualAXIfDisabled(on: appElement) {
        if let refreshed = gsPollFocusedElement(
            appElement: appElement,
            systemWide: systemWide,
            initial: focused
        ) {
            switch gsWalkAncestors(startingFrom: refreshed, visited: &alreadyExtracted) {
            case .found(let text):
                return .found(text)
            case .emptySupported:
                sawSupportedEmpty = true
            case .unsupported:
                break
            }
        }
    }

    if let appElement = appElement, let window = gsCopyTargetWindow(of: appElement) {
        switch gsSearchWindowBFS(window: window, alreadyExtracted: &alreadyExtracted) {
        case .found(let text):
            return .found(text)
        case .emptySupported:
            sawSupportedEmpty = true
        case .unsupported:
            break
        }
    }

    return sawSupportedEmpty ? .emptySupported : .unsupported
}

@MainActor
private func gsCapturePasteboardSnapshotMain() -> GlossShiftPasteboardSnapshot {
    let pasteboard = NSPasteboard.general
    let initialChangeCount = pasteboard.changeCount
    var savedItems: [[(String, Data)]] = []
    for item in pasteboard.pasteboardItems ?? [] {
        var pairs: [(String, Data)] = []
        for type in item.types {
            if let data = item.data(forType: type) {
                pairs.append((type.rawValue, data))
            }
        }
        if !pairs.isEmpty {
            savedItems.append(pairs)
        }
    }
    return GlossShiftPasteboardSnapshot(initialChangeCount: initialChangeCount, items: savedItems)
}

@MainActor
private func gsReadAndRestorePasteboardMain(
    snapshot: GlossShiftPasteboardSnapshot
) -> (changed: Bool, text: String?) {
    let pasteboard = NSPasteboard.general
    let afterCopyCount = pasteboard.changeCount
    // Fail closed: never read pre-existing clipboard contents if Copy did not update it.
    guard afterCopyCount != snapshot.initialChangeCount else {
        return (false, nil)
    }
    let copied = pasteboard.string(forType: .string)
    if pasteboard.changeCount == afterCopyCount {
        _ = pasteboard.clearContents()
        if !snapshot.items.isEmpty {
            let restoredItems: [NSPasteboardItem] = snapshot.items.map { pairs in
                let item = NSPasteboardItem()
                for (rawType, data) in pairs {
                    _ = item.setData(data, forType: NSPasteboard.PasteboardType(rawValue: rawType))
                }
                return item
            }
            _ = pasteboard.writeObjects(restoredItems)
        }
    }
    return (true, copied)
}

private func gsPollPasteboardChange(initialChangeCount: Int, maxAttempts: Int) -> Bool {
    for _ in 0..<maxAttempts {
        Thread.sleep(forTimeInterval: gsClipboardPollIntervalSeconds)
        if gsRunOnMainThread({ NSPasteboard.general.changeCount }) != initialChangeCount {
            return true
        }
    }
    return false
}

private func gsMenuChildren(of element: AXUIElement) -> [AXUIElement] {
    var childrenValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        element,
        kAXChildrenAttribute as CFString,
        &childrenValue
    ) == .success else {
        return []
    }
    let children = gsAsAXUIElementArray(childrenValue)
    return Array(children.prefix(gsMaxMenuItemsPerMenu))
}

private func gsIsEnabledStandardCopyMenuItem(_ element: AXUIElement) -> Bool {
    var cmdCharValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        element,
        kAXMenuItemCmdCharAttribute as CFString,
        &cmdCharValue
    ) == .success,
        let cmdChar = gsAsString(cmdCharValue),
        cmdChar.uppercased() == "C"
    else {
        return false
    }
    var modifiersValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        element,
        kAXMenuItemCmdModifiersAttribute as CFString,
        &modifiersValue
    ) == .success,
        gsAsInt(modifiersValue) == 0
    else {
        return false
    }
    var enabledValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        element,
        kAXEnabledAttribute as CFString,
        &enabledValue
    ) == .success,
        gsAsBool(enabledValue) == true
    else {
        return false
    }
    return true
}

private func gsFindEnabledCopyMenuItem(in appEl: AXUIElement) -> AXUIElement? {
    _ = AXUIElementSetMessagingTimeout(appEl, gsSelectionTimeoutSeconds)
    var menuBarValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
        appEl,
        kAXMenuBarAttribute as CFString,
        &menuBarValue
    ) == .success,
        let menuBar = gsAsAXUIElement(menuBarValue)
    else {
        return nil
    }
    _ = AXUIElementSetMessagingTimeout(menuBar, gsSelectionTimeoutSeconds)
    var rawTopItems = gsMenuChildren(of: menuBar)
    if rawTopItems.count > 1 {
        // Skip the Apple menu at index 0.
        rawTopItems.removeFirst()
    }
    rawTopItems = Array(rawTopItems.prefix(gsMaxTopLevelMenus))

    var prioritized: [AXUIElement] = []
    var remaining: [AXUIElement] = []
    for item in rawTopItems {
        let title = gsTitle(of: item)
        if title == "Edit" || title == "編集" {
            prioritized.append(item)
        } else {
            remaining.append(item)
        }
    }

    var queue: [(AXUIElement, Int)] = (prioritized + remaining).map { ($0, 0) }
    var head = 0
    var inspected = 0

    while head < queue.count, inspected < gsMaxMenuSearchNodes {
        let (node, depth) = queue[head]
        head += 1
        inspected += 1

        _ = AXUIElementSetMessagingTimeout(node, gsSelectionTimeoutSeconds)
        let role = gsRole(of: node)
        if role == (kAXMenuItemRole as String), gsIsEnabledStandardCopyMenuItem(node) {
            return node
        }
        guard depth < gsMaxMenuSearchDepth else {
            continue
        }
        if role == (kAXMenuBarItemRole as String)
            || role == (kAXMenuRole as String)
            || role == (kAXMenuItemRole as String)
        {
            for child in gsMenuChildren(of: node) {
                queue.append((child, depth + 1))
            }
        }
    }
    return nil
}

private func gsPostSyntheticCommandC() -> Bool {
    guard let source = CGEventSource(stateID: .privateState),
          let keyDown = CGEvent(keyboardEventSource: source, virtualKey: gsAnsiCKeyCode, keyDown: true),
          let keyUp = CGEvent(keyboardEventSource: source, virtualKey: gsAnsiCKeyCode, keyDown: false)
    else {
        return false
    }
    keyDown.flags = .maskCommand
    keyUp.flags = .maskCommand
    keyDown.post(tap: .cgSessionEventTap)
    keyUp.post(tap: .cgSessionEventTap)
    return true
}

private func gsCaptureViaClipboardFallback(appElement: AXUIElement?) -> String {
    guard let appElement = appElement else {
        return gsSelectionErrorJson("selection-unavailable")
    }
    let snapshot = gsRunOnMainThread {
        gsCapturePasteboardSnapshotMain()
    }

    var copiedUpdated = false
    if let copyMenuItem = gsFindEnabledCopyMenuItem(in: appElement),
       AXUIElementPerformAction(copyMenuItem, kAXPressAction as CFString) == .success
    {
        copiedUpdated = gsPollPasteboardChange(
            initialChangeCount: snapshot.initialChangeCount,
            maxAttempts: gsCopyMenuPollAttempts
        )
    }

    if !copiedUpdated,
       gsRunOnMainThread({ NSPasteboard.general.changeCount }) == snapshot.initialChangeCount,
       gsPostSyntheticCommandC()
    {
        copiedUpdated = gsPollPasteboardChange(
            initialChangeCount: snapshot.initialChangeCount,
            maxAttempts: gsSyntheticCopyPollAttempts
        )
    } else if !copiedUpdated {
        copiedUpdated = gsRunOnMainThread({ NSPasteboard.general.changeCount }) != snapshot.initialChangeCount
    }

    let result = gsRunOnMainThread {
        gsReadAndRestorePasteboardMain(snapshot: snapshot)
    }
    guard copiedUpdated || result.changed, result.changed else {
        return gsSelectionErrorJson("selection-unavailable")
    }
    guard let text = result.text else {
        return gsSelectionErrorJson("no-selection")
    }
    return gsFinalizeSelectionText(text)
}

public func gs02_axCaptureSelectionJson() -> String {
    guard AXIsProcessTrusted() else {
        return gsSelectionErrorJson("permission-required")
    }
    let systemWide = AXUIElementCreateSystemWide()
    _ = AXUIElementSetMessagingTimeout(systemWide, gsSelectionTimeoutSeconds)
    let appElement = gsResolveFrontmostAppElement(systemWide: systemWide)

    switch gsCaptureSelectionViaAX(appElement: appElement, systemWide: systemWide) {
    case .found(let text):
        return gsFinalizeSelectionText(text)
    case .emptySupported:
        return gsSelectionErrorJson("no-selection")
    case .unsupported:
        return gsCaptureViaClipboardFallback(appElement: appElement)
    }
}
