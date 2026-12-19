# GlossShift

GlossShift translates text locally on Apple Silicon macOS. Its desktop popup runs on NSH 0.5.0, TypeScript, and Effect with a separate Swift Accessibility helper; its standalone `gshift` CLI runs on Node.js 26 with Effect 4 CLI and shares the same local translation engine.

## Usage

Open the installed desktop app, select text in any macOS app, and press a configured shortcut:

```bash
open ~/.nix-profile/Applications/GlossShift.app
```

GlossShift captures the focused selection via macOS Accessibility (without simulating `Cmd+C` or modifying the clipboard) and streams the translation into the second pane. **Copy** always copies raw text; **Plain** toggles between Markdown preview and plain text.

Translate Markdown files in order with `gshift` (noninteractive; requires no NSH, Swift, or Accessibility permission):

```bash
gshift document.md notes.mbt.md --lang ja
gshift document.md --lang en --stdout --color never
```

The first translation downloads the official PLaMo 3 Translate 0.8B Q4_K_M GGUF (~573 MB), verifies its SHA-256 digest, and reuses the cached file offline on subsequent runs. No hosted API key is required; text stays on your Mac.

> [!IMPORTANT]
> The default model is distributed under the [PLaMo Community License](https://plamo.preferredai.jp/info/plamo-community-license-en), not the application's MIT metadata license. Commercial use requires prior registration and eligibility; GlossShift does not register users or accept terms on their behalf.

## Key features

- Native macOS NSH popup with global shortcuts, menu-bar status item, hide-on-close state retention, and request replacement.
- Local Metal inference via pinned `llama-server` (`llama-cpp` 0.9.0) and an `effect/ai` `LanguageModel` adapter bound only to `127.0.0.1` with a per-launch random auth key.
- Built-in PLaMo 3 Translate presets (`0.8B`, `2B`, `8B`, `31B`) with immutable URLs, SHA-256 verification, resumable downloads, and dynamic remaining-context token budgets.
- Standalone Node.js 26 + Effect 4 CLI (`gshift`) with ordered `.md`/`.mbt.md` translation, preflight collision/symlink checks, and `--stdout` / `--color` modes.
- Opt-in login startup (`autostart enable|disable|status`) and hidden `--background` launch. See [docs/desktop-integration.md](./docs/desktop-integration.md).

## Prerequisites

- Apple Silicon macOS (`aarch64-darwin`) and [Nix](https://nixos.org/) with flakes enabled.
- Network access and disk space for the initial model download; memory sufficient for the chosen model and context.
- Accessibility permission for `GlossShift.app` (desktop selection capture only).

## Setup

Run without installing:

```bash
nix run 'github:totto2727-org/glossshift#glossshift'
nix run 'github:totto2727-org/glossshift#gshift' -- --help
```

Install the combined package (`GlossShift.app` + `gshift`) or the standalone CLI only (without NSH or Swift):

```bash
nix profile add 'github:totto2727-org/glossshift#glossshift'
nix profile add 'github:totto2727-org/glossshift#gshift'
```

## Configuration

### Local translation (`~/.config/glossshift/local.json`)

No configuration is needed for the default 0.8B model. Built-in presets (all 262,144-token context limit, pinned in `package/runtime/src/models.ts`):

| Model selector                     | Quantization | Download size |
| ---------------------------------- | ------------ | ------------- |
| `plamo-3-translate-0.8b` (default) | Q4_K_M       | ~573 MB       |
| `plamo-3-translate-2b`             | Q4_K_M       | ~1.81 GB      |
| `plamo-3-translate-8b`             | Q4_K_M       | ~5.28 GB      |
| `plamo-3-translate-31b`            | Q4_K_M       | ~19.53 GB     |

Override the model without editing a file via `GLOSSSHIFT_MODEL=plamo-3-translate-2b`, or select an alternate config path with absolute `GLOSSSHIFT_CONFIG`. Optional keys in `local.json`: `sourceLanguage` (default `"auto"`), `model` (preset ID or custom `{ uri, sha256, prompt }`), `cacheDirectory` (default `$XDG_CACHE_HOME/glossshift/models`), `contextSize` (required for unknown custom digests), and `maxTokens`. Oversized inputs or truncated outputs fail rather than writing partial results.

### Desktop settings (`~/.config/glossshift/config.toml`)

Honors `XDG_CONFIG_HOME` and defines unique `[[shortcuts]]` (`keys`, non-empty `target_language`) and `[window]` dimensions. Created only when absent; GlossShift never reads or modifies `~/.agents`.

## Command reference

```text
gshift
gshift --help
gshift <FILES>... --lang <LANGUAGE> [--force | --stdout [--color <MODE>]]
```

| Option                             | Behavior                                                                                                                                     |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `<FILES>...`                       | Process `.md` and `.mbt.md` inputs sequentially in order.                                                                                    |
| `-l`, `--lang <LANGUAGE>`          | Target language code (e.g. `ja`, `en`).                                                                                                      |
| `-f`, `--force`                    | Replace existing sibling outputs (unlinking symlinks without modifying their targets); never overwrites an input. Conflicts with `--stdout`. |
| `--stdout`                         | Concatenate translations to stdout without inserted separators.                                                                              |
| `--color <auto\|always\|never>`    | Whole-output ANSI styling for `--stdout` (requires `--stdout`; plain when redirected under `auto`).                                          |
| `-h`, `--help` / `-V`, `--version` | Show help or version without loading configuration or a model.                                                                               |

`gshift` with no arguments prints help; `--tui` is rejected. Sibling paths insert `.<lang>` before `.md`/`.mbt.md` (replacing trailing `.ja`/`.en`), and all collisions or unforced existing outputs fail before loading configuration or a model.

## Development

See [AGENTS.md](./AGENTS.md) for workspace layout, commands, constraints, and formal specifications (`specs/*.fsl`), [docs/runtime-architecture.md](./docs/runtime-architecture.md) for process/packaging boundaries, [docs/dependency-compatibility.md](./docs/dependency-compatibility.md) for pinned NSH/patch details, and [package/nsh-platform/platform/README.md](./package/nsh-platform/platform/README.md) for the reusable NSH Effect Platform layer.

## License

MIT (declared in `package.json`; this repository does not currently include a `LICENSE` file). The default model is separate software under the PLaMo Community License. Built with PLaMo.
