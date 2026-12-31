# GlossShift icon assets

The original artwork uses offset language cards, hand-drawn `A` and `文` glyphs, and reversible shift arrows on a blue-to-teal macOS tile.
No fonts, downloaded artwork, or runtime rendering dependencies are required.

## Reproduction

Run these commands from the repository root on macOS with the Swift developer tools installed:

```bash
just generate-icons
just package-app
```

`just generate-icons` runs `scripts/generateIcons.swift` using AppKit/Core Graphics and the system `iconutil`.
The Swift file is the canonical vector geometry and palette source, and it also exports editable SVG artwork.
All generated assets live in `macos/packaging/` and are checked in so ordinary application builds do not regenerate icons; `GlossShift.icns` and `tray-icon.svg` are also synced into `cmd/glossshift/`.
Generation is byte-for-byte repeatable on the same macOS toolchain, although Apple renderer or PNG encoder changes may change binary output across OS versions.
Intermediate iconset PNGs are written under the ignored `tmp/icons/GlossShift.iconset` directory.

## Files and integration

- `GlossShift.icns` contains all ten standard macOS iconset representations, from 16×16 through 512×512@2x (1024×1024 pixels).
- `app-icon.svg` and `app-icon.png` provide the original vector artwork and a 1024×1024 raster preview.
- `tray-icon.svg` and `tray-icon.png` provide the simplified monochrome small-size artwork and a 32×32 raster preview.
- `tray-icon.rgba` is exactly 4096 bytes: 32×32 pixels in top-to-bottom row-major RGBA8 order with no header or row padding.

Every tray RGB component is black, including transparent pixels, and its alpha channel contains transparent, opaque, and antialiased edge pixels.
The black-only pixels make premultiplied and straight RGBA representations equivalent.
The raw RGBA asset remains an artwork export, but the desktop does not embed it as a native pixel buffer.
`cmd/glossshift/main.tky` resolves `tray-icon.svg` from the bundle resources via `@ui_desktop_macos.resolveBundleResourcePath` (with `GLOSSSHIFT_TRAY_ICON` fallback) and passes it to `@ui_desktop_macos.runAppKitMainLoop`.
The tray silhouette is deliberately simpler than the application icon for legibility in the menu bar.

`cmd/glossshift/tky.app.json` selects `"icon": "GlossShift.icns"` and `"assets": ["tray-icon.svg"]`, relative to `cmd/glossshift/`, for `just package-app` (`tky app build --target macos --release cmd/glossshift`) and `nix/swift-macos.nix`.
`macos/packaging/Info.plist` retains the canonical icon metadata.
