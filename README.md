# GlossShift

GlossShift translates text locally on an Apple Silicon Mac using the Tsukuyomi language (`.tky`).
Its native macOS desktop popup (`GlossShift.app`) integrates Swift 6 AppKit and Accessibility APIs in-process via `foreign swift`.
The standalone `gshift` CLI is a pure-native binary with zero Swift, AppKit, or UI dependencies.

## Usage

Open the installed desktop application:

```bash
open ~/.nix-profile/Applications/GlossShift.app
```

Select text in another application and press a configured shortcut.
GlossShift captures the focused selection before activating the popup, displays the source, and streams the translation into the second pane.
Copy always uses the raw domain text, including Markdown syntax.
The **Plain text** toggle switches both panes between Markdown preview and plain text.
Desktop selection capture requires macOS Accessibility permission.
GlossShift reads selected text through the macOS Accessibility API first (touching the clipboard only when the focused application does not expose selection attributes).
When that fallback runs, GlossShift triggers Copy, restores the previous clipboard contents, and returns an error if Copy does not update the clipboard.

Show command help:

```bash
gshift
gshift --help
```

`gshift` is noninteractive and does not need Accessibility permission.
`--tui` is rejected.

Translate Markdown files in the supplied order:

```bash
gshift document.md notes.mbt.md --lang ja
# Write plain output without creating sibling files:
gshift document.md --lang en --stdout --color never
```

File mode writes `document.ja.md` and `notes.ja.mbt.md` atomically and reports their paths to stderr.
Plain stdout concatenates translations without inserted separators.
The first translation automatically downloads the official PLaMo 3 Translate 0.8B Q4_K_M GGUF (approximately 573 MB) into the user cache using resumable HTTPS with full SHA-256 verification.
Subsequent runs reuse the verified cached file offline.
No hosted-model account or API key is required; text stays on the Mac.

> [!IMPORTANT]
> The default model uses the [PLaMo Community License](https://plamo.preferredai.jp/info/plamo-community-license-en), not the application's MIT metadata license.
> Commercial use requires prior registration and eligibility under that license.
> Review the terms before use.
> GlossShift does not register users or accept commercial terms on their behalf.

## Features

- Native macOS popup (`GlossShift.app`) with menu bar tray, global hotkeys, hide-on-close, and `--background` startup via `std/ui_desktop_macos` and `@platform.SystemPermissions`.
- In-process Swift 6 Accessibility selected-text capture module (`GlossShiftSelection.swift`).
- Pure-native standalone `gshift` CLI with zero Swift, AppKit, `curl`, `coreutils`, or `launchctl` subprocesses.
- Local Metal inference via pinned unmodified `llama-server` on loopback with per-launch 32-byte random bearer auth in a `0600` temp file.
- Native resumable HTTPS model downloads (`std/http_native`) and streaming SHA-256 verification (`std/crypto`).
- Pinned PLaMo 3 Translate `0.8b` (default), `2b`, `8b`, and `31b` Q4_K_M presets with full `262144`-token context limits.
- Ordered Markdown file translation (`.md` and `.mbt.md`), collision/symlink preflight, and atomic writes (unified `std/platform.FileSystem`).
- Safe macOS LaunchAgent `autostart` management with duplicate-key-rejecting XML/`bplist00` parsing (`std/plist`).

## Setup

### Run without installing

```bash
nix run 'github:totto2727-org/glossshift#glossshift'
nix run 'github:totto2727-org/glossshift#gshift' -- --help
```

### Install

```bash
nix profile add 'github:totto2727-org/glossshift#glossshift'
# Or CLI only (no Swift/AppKit):
nix profile add 'github:totto2727-org/glossshift#gshift'
```

## Configuration

### Local translation (`local.json`)

Optional settings live in `~/.config/glossshift/local.json` (honoring `XDG_CONFIG_HOME` or explicit absolute `GLOSSSHIFT_CONFIG`).
Default cache directory is `~/.cache/glossshift/models` (honoring `XDG_CACHE_HOME`).

| Model selector                     | Quantization | Download size          |
| ---------------------------------- | ------------ | ---------------------- |
| `plamo-3-translate-0.8b` (default) | Q4_K_M       | Approximately 573 MB   |
| `plamo-3-translate-2b`             | Q4_K_M       | Approximately 1.81 GB  |
| `plamo-3-translate-8b`             | Q4_K_M       | Approximately 5.28 GB  |
| `plamo-3-translate-31b`            | Q4_K_M       | Approximately 19.53 GB |

Select a preset without editing a file:

```sh
GLOSSSHIFT_MODEL=plamo-3-translate-2b gshift README.md --lang ja
```

Custom single-file GGUFs require `uri` (`https:` or `file:` without credentials), `sha256` (64-hex), `prompt` (`"plamo"` or `"chat"`), and explicit `contextSize` when the digest does not match a built-in preset.

### Desktop settings (`config.toml`)

Window and shortcut settings live in `~/.config/glossshift/config.toml` (created atomically only if absent):

```toml
[[shortcuts]]
keys = "Ctrl+Super+KeyJ"
target_language = "Japanese"

[window]
width = 560
height = 360
min_width = 320
min_height = 180
```

## Command reference

### `gshift`

```text
gshift
gshift --help
gshift --version
gshift --autostart <enable --app PATH | disable | status>
gshift <FILES>... --lang <LANGUAGE> [--force | --stdout [--color <MODE>]]
```

| Option                    | Behavior                                                                              |
| ------------------------- | ------------------------------------------------------------------------------------- |
| `<FILES>...`              | Process `.md` and `.mbt.md` inputs in order.                                          |
| `-l`, `--lang <LANGUAGE>` | Select the target language (60+ aliases supported).                                   |
| `-f`, `--force`           | Replace existing sibling outputs or symlinks without mutating targets.                |
| `--stdout`                | Concatenate translations to stdout without writing files. Conflicts with `--force`.   |
| `--color <MODE>`          | `auto`, `always`, or `never` whole-output ANSI cyan styling. Requires `--stdout`.     |
| `-h`, `--help`            | Show help without loading configuration or a model.                                   |
| `-V`, `--version`         | Show version (`0.2.0`) without loading configuration or a model.                      |

### `glossshift`

```text
glossshift [--background | --help | --version | --self-check | --permission-check]
glossshift autostart <enable --app PATH | disable | status>
```

## Development

See [AGENTS.md](./AGENTS.md) (including pointers to `specs/*.fsl`), [Runtime architecture](./docs/runtime-architecture.md), [Desktop integration](./docs/desktop-integration.md), and [Dependency compatibility](./docs/dependency-compatibility.md).

## License

The application metadata declares MIT, but this repository does not currently include a `LICENSE` file.
The default model is separate software under the PLaMo Community License.
Built with PLaMo.
