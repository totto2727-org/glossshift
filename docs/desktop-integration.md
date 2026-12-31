# Desktop integration

## Menu bar and application bundle

GlossShift installs a monochrome template icon (`tray-icon.svg`) in the macOS menu bar via `TkyLiveAppKitController.installTray` with a lease-token guard.
Clicking the tray reveals and focuses the popup; right-clicking opens the tray menu with **Quit GlossShift**.
Closing the popup window hides it (`windowShouldClose` -> hide) while preserving popup state, tray icon, and global shortcuts.

`GlossShift.app` bundles `GlossShift.icns`, `tray-icon.svg`, `runtime.json`, and `Info.plist` (`CFBundleIdentifier = com.totto2727.glossshift`, `CFBundleExecutable = GlossShift`, `LSMinimumSystemVersion = 14.0`).
In Nix (`nix/swift-macos.nix`), the unwrapped native `Contents/MacOS/GlossShift` Mach-O executable stays directly inside the bundle, `Contents/Resources/runtime.json` carries the Nix store paths for `llamaServer` and `sslCertFile`, and the bundle is offline-signed directly with `rcodesign` so macOS TCC binds Accessibility trust to `com.totto2727.glossshift`.
Interactive foreground launch calls `@platform.SystemPermissions.request @platform.Accessibility` once when Accessibility is not yet granted; `--background`, `--self-check`, and `--permission-check` remain non-prompting.

## Launch at login

Automatic startup manages `~/Library/LaunchAgents/com.totto2727.glossshift.plist` directly through `pkg/autostart` with zero `launchctl` subprocesses:

```bash
glossshift autostart enable --app "$HOME/.nix-profile/Applications/GlossShift.app"
glossshift autostart status
glossshift autostart disable
```

Enabling validates the `.app` bundle's `Info.plist` (`CFBundleIdentifier == com.totto2727.glossshift`, readable `CFBundleExecutable` with execute bits), rejects symlinks and group/world-writable `Library`/`LaunchAgents` directories, rejects duplicate keys in existing XML or `bplist00` plists via `std/plist`, and writes the plist atomically with mode `0600`.
If `XDG_CONFIG_HOME` is set to an absolute path, it is saved in `EnvironmentVariables`; no credentials or other environment variables are copied.

Start hidden without activating the popup:

```bash
glossshift --background
```

## Non-GUI verification flags

- `glossshift --permission-check`: checks `@platform.SystemPermissions.check @platform.Accessibility` (provided by `@ui_desktop_macos.NativeMacosPermissions`), prints nonprompting permission JSON (`{"granted":...,"kind":"permission","schemaVersion":1}`), and exits `0`.
- `glossshift --self-check`: checks `@ui_desktop_macos.checkOsMainThread ()` on OS thread 0 (`pthread_main_np() == 1`) plus `@platform.SystemPermissions.check @platform.Accessibility`, and exits `0`.

## Accessibility selection capture

`cmd/glossshift/swift/GlossShiftSelection.swift` runs in-process inside `GlossShift.app` exclusively for focused-element selected-text capture (`gs02_axCaptureSelectionJson`); permission checks use `@ui_desktop_macos.NativeMacosPermissions`.

- Nonprompting `AXIsProcessTrusted()` check and best-effort `0.5 s` messaging timeouts with `CFGetTypeID` / `unsafeDowncast` guards.
- Primary pure-AX stage: resolves the frontmost application (`kAXFocusedApplicationAttribute` with `NSWorkspace.shared.frontmostApplication` fallback), enables lazy Accessibility trees when needed (`AXManualAccessibility`, or `AXEnhancedUserInterface` only when `AXManualAccessibility` is unsupported and no focused element is returned), extracts selected text across `kAXSelectedTextAttribute`, `kAXSelectedTextRangeAttribute` (`kAXStringForRangeParameterizedAttribute` / UTF-16 `kAXValueAttribute` slice), and `AXSelectedTextMarkerRange` (`AXStringForTextMarkerRange`), walks ancestors up to depth `8`, and searches the focused/main window via bounded BFS (`48` nodes, depth `6`) for `AXWebArea` and text controls.
- Copy -> Clipboard fallback (runs **only** when the pure-AX stage returns `.unsupported`, never on `.found` or `.emptySupported`): snapshots all `NSPasteboard.general` items and types on the main thread, triggers `AXPress` on the frontmost app's enabled standard Copy menu item (`Cmd+C`, modifiers `0`) or posts a synthetic `Cmd+C` (`CGEventSource(stateID: .privateState)` to `.cgSessionEventTap`) if needed, polls `changeCount`, fails closed with `selection-unavailable` without reading stale clipboard contents when `changeCount` does not advance, and immediately restores the snapshot when `changeCount` matches the copy.
- Rejects whitespace-only (`no-selection`) and `> 1_048_576` byte (`selection-too-large`) selections.
- Exact public error codes (`permission-required`, `selection-unavailable`, `no-selection`, `selection-too-large`).
- Zero raw OS error, clipboard-content, or selected-text leakage in error payloads.

## UI panes, menu, and global hotkeys

`cmd/glossshift/main.tky` drives `std/ui_desktop_macos` (`runAppKitMainLoop`, `postPanelSnapshot`, `postRevealWindow`, `postHideWindow`, `postStopMainLoop`, `resolveBundleResourcePath`) backed by `TkyLiveAppKitController`, `TkyHotkeyManager`, `TkyInteractivePanelView`, and `TkyMarkdownAttributedRenderer`:

- Application menu: **Copy translation** (`Cmd+C`), **Copy source** (`Cmd+Shift+C`), **Close window** (`Cmd+W`), **Quit GlossShift** (`Cmd+Q`).
- Header & settings subtitle displaying the active model name, prompt format, source/target language, context size, and max tokens.
- Dedicated status/progress row with stage text, live download progress bar (bytes / total / percentage when known) or indeterminate activity bar, failure stage reporting on errors, and a persistent **Cancel** button grouped directly next to status/progress (enabled only while an operation is active, transitioning immediately to disabled **Cancelling…**, and hidden when idle, completed, cancelled, or errored).
- Side-by-side **Source** and **Translation** panes with **Plain text** `NSSwitch`, plus a separate footer row containing only window/app controls (**Hide**, **Quit**) — never mixed or dual-purposed with **Cancel**.
- Active macOS Space presentation (`moveToActiveSpace = true`): backed by an `NSPanel` (`hidesOnDeactivate = false`) with `[.moveToActiveSpace, .fullScreenAuxiliary]` (never `.canJoinAllSpaces`), detaching via `orderOut(nil)` when off the active Space before ordering front and activating so re-invoking on Space B never jumps back to Space A.
- Global hotkeys from `config.toml` are normalized in `pkg/desktop_domain` and `pkg/desktop_bridge`, registered via Carbon `TkyHotkeyManager`, capture selection before revealing the popup, and drive `pkg/desktop_controller`'s priority-mailbox actor (`cancellation > urgent > controls > events`) with full-stage `CancelToken` propagation across download, SHA-256 verification, server startup polling, prompt preprocessing, and SSE streaming.
- Copy uses `std/clipboard` (`@clipboard.setText`) with the raw domain text regardless of Markdown/Plain display mode.
