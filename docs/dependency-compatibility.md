# Dependency compatibility

GlossShift is an original application written in Tsukuyomi (`.tky`) with in-process Swift 6 AppKit/Accessibility bindings on Apple Silicon macOS.

## Tsukuyomi toolchain

- `flake.nix` consumes `github:totto2727-org/tsukuyomi-lang` (`packages.<system>.tky`), which provides `tky`, `tkyx`, hermetic LLVM, `wasmtime`, and standard library modules.
- In-process macOS desktop compilation uses `tky app build --target macos` with `TkyAppKitHost.swift`, `TkySwiftBridge.swift`, and `tky_rt_run_on_main_thread`.
- `cmd/glossshift/tky.pkg` imports `std/ui_desktop_macos` and inherits `-framework AppKit -framework Carbon -framework ApplicationServices` transitively.
- `cmd/gshift` links only core native libraries and excludes Swift, AppKit, UI, and Accessibility frameworks.
- Sandboxed Nix builds and dev shells set `TKY_NO_AUTO_NIX=1` with `TKY_ARTIFACT_MAP` pointing to `tky.stdBridges` (`crypto` and `tls` for `gshift` and CI; plus `clipboard` for `GlossShift.app` and the macOS default dev shell).

## Inference runtime (`llama-server`)

The `nixpkgs-llama` input remains pinned to Nixpkgs revision `d4f25a3e562008648d45bcf2d70bcc7422cad84e` (unmodified Metal-enabled `llama-cpp` 0.9.0, llama.cpp revision `cd959bae99ff4bed22bef2604f25241c09bbb8c8`, build 12110).
The macOS arm64 derivation has a signed substitute in `cache.nixos.org`.
Do not override `llama-cpp` with local tweaks that would invalidate its substitute.
Model weights remain outside the Nix store and are fetched lazily into the user cache with resumable HTTPS and SHA-256 verification.

## Property list parsing

LaunchAgent XML and `bplist00` parsing uses Tsukuyomi's built-in `std/plist` module with duplicate-key rejection built in.

## System requirements

- Apple Silicon macOS 14.0 or later (`LSMinimumSystemVersion = 14.0`, matching Tsukuyomi's Swift 6 / macOS AppKit host target).
- Accessibility permission is required only for global-shortcut selection capture in `GlossShift.app`.
