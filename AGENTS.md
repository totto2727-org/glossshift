# GlossShift

GlossShift translates text locally on Apple Silicon macOS using Tsukuyomi (`.tky`).
Its native macOS popup (`GlossShift.app`) integrates Swift 6 AppKit and Accessibility APIs in-process via `foreign swift`; its standalone `gshift` CLI is a pure-native binary free of Swift, AppKit, and UI dependencies.

## Package map

- `cmd/gshift/`: standalone pure-native `gshift` CLI entrypoint and runner.
- `cmd/glossshift/`: native macOS `GlossShift.app` entrypoint, `tky.app.json`, and in-process `swift/GlossShiftSelection.swift` Accessibility capture (AppKit host and permissions come from `std/ui_desktop_macos`).
- `pkg/{models,config,prompt,cli_plan,model,inference,autostart}`: shared pure policy, PLaMo 3 presets, loaders, prompt guards, preflight planner, resumable SHA-256 downloads, loopback `llama-server`, and LaunchAgent plist management.
- `pkg/{selection,desktop_domain,desktop_controller,desktop_bridge}`: pure AX decoder, popup state machine, priority-mailbox actor controller, and AppKit JSON codecs.
- `nix/`, `package.nix`, `flake.nix`, `macos/packaging/`, `scripts/generateIcons.swift`: Nix derivations, pinned toolchain, Metal `llama-server`, canonical packaging metadata, and vector icon generator.

## Development commands

Run from the repository root inside `nix develop` (provides pinned `tky`, `just`, `swift`, and unmodified Metal `llama-server`; `.#ci` on `aarch64-darwin` and `x86_64-linux` provides `tky` and `just`):

| Command | Responsibility |
| --- | --- |
| `just ci` | Run `tky check .` and `tky test --no-sync .`. |
| `just check` | Check types, imports, and lint rules across the workspace. |
| `just test` | Run unit and contract tests (`tky test --no-sync .`). |
| `just test-e2e` | Run loopback HTTP/HTTPS and scripted server E2E tests. |
| `just build-cli` / `just package-app` | Build release `gshift` or macOS `GlossShift.app`. |
| `just cli -- FILES... --lang LANGUAGE` | Run `gshift` via `tky run cmd/gshift`. |
| `just generate-icons` | Regenerate `macos/packaging/` icons and sync `cmd/glossshift/`. |

Set `TKY_TARGET_DIR` outside the repository when invoking `tky` directly during local development.

## Core principles

- **Architecture & packaging**: Keep `cmd/gshift` and its dependency closure free of Swift, AppKit, and UI; keep `pkg/selection` pure `.tky`. Keep `foreign swift` and `tky.app.json` paths package-relative with no `../` segments or symlinks (`"icon": "GlossShift.icns"`). Keep `nixpkgs-llama` pinned at `d4f25a3e562008648d45bcf2d70bcc7422cad84e`, and keep Nix derivations test-free (via `lib.fileset`) and check-free.
- **Local inference & security**: Spawn only packaged `llama-server` on `127.0.0.1` port `0` with a 32-byte CSPRNG auth key in a `0600` temp file and minimal `HOME`/`TMPDIR` env. Download models via native resumable HTTPS (`std/http_native`) with full SHA-256 verification before atomic cache publication; require explicit `contextSize` for unknown custom GGUFs. Use unified `std/platform.FileSystem` and `std/plist` with zero `curl`, `coreutils`, `sha256sum`, or `launchctl` subprocesses.
- **Desktop & Accessibility**: Run `std/ui_desktop_macos` (`NativeMacosPermissions`) for AppKit/permissions and in-process `GlossShiftSelection.swift` with 0.5 s timeouts for two-stage selected-text capture: pure macOS Accessibility API primary (zero clipboard touch on `.found` or `.emptySupported`) plus Copy/clipboard fallback only when AX is `.unsupported` (with pasteboard snapshot/restore and fail-closed `selection-unavailable` if `changeCount` does not advance), rejecting whitespace-only and `> 1_048_576` byte selections, with zero raw OS error, clipboard-content, or selected-text leakage.
- **Code & repository hygiene**: Use explicit `tky.pkg` imports without redundant `as` aliases (`TKY-LINT-016`), never re-list `std/prelude`, put loopback server tests in `*_e2e_test.tky` (`TKY-LINT-010`), and verify zero Perceus RC leaks with `TKY_RT_STATS=1`. Use zero Python or ad-hoc `.mjs` scripts. Keep source, commits, and canonical docs in English; keep `AGENTS.md` canonical (no `CLAUDE.md` or `.ja.md` duplicates); never commit `_build/`, `.tky-cache/`, `tmp/`, `result*`, or credentials.

## Specifications and docs

- [specs/translation-plan.fsl](./specs/translation-plan.fsl) — `gshift` CLI dispatch, preflight validation, symlink safety, and output styling.
- [specs/inference-policy.fsl](./specs/inference-policy.fsl) — local config, SHA-256 cache integrity, loopback `llama-server`, and `RequestId` isolation.
- [specs/desktop-lifecycle.fsl](./specs/desktop-lifecycle.fsl) — LaunchAgent autostart safety, `--background` startup, and popup/tray/scope lifecycle.
- [docs/runtime-architecture.md](./docs/runtime-architecture.md) — entrypoints, pure packages, in-process Swift boundary, and security guarantees.
- [docs/desktop-integration.md](./docs/desktop-integration.md) — tray, bundle metadata, autostart, verification flags, AX capture, and hotkeys.
- [docs/dependency-compatibility.md](./docs/dependency-compatibility.md) — Tsukuyomi toolchain, pinned `llama-server`, `std/plist`, and macOS requirements.
