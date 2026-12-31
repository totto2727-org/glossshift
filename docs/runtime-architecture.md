# Runtime architecture

GlossShift is built in Tsukuyomi (`.tky`) as two native entrypoints sharing pure policy packages:

- `cmd/gshift/`: standalone pure-native Markdown translation CLI (zero Swift, AppKit, or UI dependencies).
- `cmd/glossshift/`: native macOS desktop application (`GlossShift.app`) integrating Swift 6 AppKit and Accessibility APIs in-process via `foreign swift`.

```mermaid
flowchart TD
  Combined[Combined glossshift package] --> App[GlossShift.app]
  Combined --> Link[Symlink to standalone gshift]
  Standalone[nix/gshift.nix] --> GShift[cmd/gshift pure-native binary]
  Link --> GShift
  App --> SwiftHost[std/ui_desktop_macos AppKit host + SystemPermissions]
  App --> SwiftAX[cmd/glossshift/swift/GlossShiftSelection.swift]
  App --> Bridge[pkg/desktop_bridge + pkg/desktop_controller + pkg/desktop_domain]
  App --> Selection[pkg/selection pure decoder]
  Bridge --> Core[pkg/models, config, prompt, model, inference, autostart]
  GShift --> CliPlan[pkg/cli_plan]
  GShift --> Core
  Core --> Cache[Verified SHA-256 GGUF via std/http_native + std/crypto]
  Core --> Server[Owned loopback llama-server with Metal]
  Server --> HTTP[Bearer-authenticated loopback HTTP + bounded SSE]
  HTTP --> Core
```

## Pure shared packages

- `pkg/models`: pinned PLaMo 3 Translate Q4_K_M presets (`0.8b`, `2b`, `8b`, `31b`), exact revisions, SHA-256 digests, `262144` context limits, and 53 supported languages.
- `pkg/config`: `local.json` and `config.toml` Schema decoders, strict validation, and atomic create-if-absent loaders via unified `std/platform.FileSystem`.
- `pkg/prompt`: PFML3 and chat prompt formatting, 60+ language aliases, whitespace/injection checks (`<|plamo:`), and collision-free chat markers.
- `pkg/cli_plan`: flag parsing, `.md`/`.mbt.md` target resolution, collision/symlink/overwrite preflight, bounded UTF-8 byte cap (`8 MiB`), and ANSI cyan formatting.
- `pkg/model`: `file:` URI resolution, offline cache hit verification, and resumable HTTPS downloads (`std/http_native.downloadResumeWithProgress`) with live progress tracking, `CancelToken` checks across download and SHA-256 verification, `0600` partial files, and HTTP 416 handling.
- `pkg/inference`: multipart GGUF rejection, 32-byte CSPRNG bearer auth key in a `0600` temp file, minimal-env `llama-server` spawning (`std/platform.Process.spawnPiped`), bounded 8,192-char startup log tail, loopback-only fetches with full-stage `CancelToken` propagation across startup polling (`/health`, `/props`, `/v1/models`), prompt preprocessing (`/apply-template`, `/props`, `/tokenize`), and streaming SSE decoding (`/completion`), fine-grained stage progress callbacks, and `Semaphore(1)` request serialization.
- `pkg/autostart`: safe `~/Library/LaunchAgents/com.totto2727.glossshift.plist` management (`enable`, `disable`, `status`) with duplicate-key-rejecting XML/`bplist00` parsing via `std/plist` and atomic `0600` writes. No `launchctl` invocation.

## In-process Swift 6 boundary

Tsukuyomi links `std/ui_desktop_macos` (AppKit host, bundle resource lookup, OS main-thread check, and `NativeMacosPermissions`) plus GlossShift's single package-local Swift file `cmd/glossshift/swift/GlossShiftSelection.swift` directly into `GlossShift.app/Contents/MacOS/GlossShift` via `tky app build --target macos`:

- No external helper executable is spawned; `cmd/glossshift/tky.pkg` inherits `-framework AppKit -framework Carbon -framework ApplicationServices` transitively from `std/ui_desktop_macos`.
- Tsukuyomi's `main()` runs on a 64 MB worker pthread; `@ui_desktop_macos.runAppKitMainLoop` and `@ui_desktop_macos.checkOsMainThread` trampoline via `tky_rt_run_on_main_thread` (`tkyRunOnMainThread`) onto OS thread 0 (`pthread_main_np() == 1`).
- `cmd/glossshift/swift/GlossShiftSelection.swift` and `tky.app.json` icon/asset paths live inside `cmd/glossshift/` to satisfy Tsukuyomi's package-relative `safeRelativePath` constraint.

## Process and security guarantees

- `gshift` and `GlossShift.app` use zero `curl`, `coreutils`, `sha256sum`, or `launchctl` subprocesses.
- `llama-server` binds strictly to `127.0.0.1` on port `0` with `inheritEnv = false` (passing only `HOME` and `TMPDIR` when present).
- Model weights stay in the user's cache outside the Nix store.
- Test files (`*_test.tky`, `*_wbtest.tky`, `*_e2e_test.tky`) are excluded from Nix derivations via `lib.fileset`.
