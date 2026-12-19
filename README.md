# GlossShift

GlossShift is a macOS translation application with a GPUI desktop popup (`glossshift`) and a Markdown translation CLI (`gshift`) that share OpenAI-compatible providers, prompts, credentials, and streaming behavior.

## Usage

Launch the desktop popup, select text in any macOS app, and press a configured shortcut. GlossShift captures the selection into **SOURCE**, streams the translation into **TRANSLATION**, and lets you copy either pane.

```bash
open ~/.nix-profile/Applications/GlossShift.app
```

![GlossShift desktop popup showing the Accessibility permission status, empty source and translation panes, and copy controls](./docs/assets/glossshift-desktop.png)

Translate Markdown files with `gshift`:

```bash
# Write sibling files document.ja.md and notes.ja.mbt.md in input order
gshift document.md notes.mbt.md --lang ja

# Stream plain translated text to standard output for pipelines
gshift document.md --lang ja --stdout --color never
```

On first run, GlossShift creates default app settings under `~/.config/glossshift` (or `$XDG_CONFIG_HOME/glossshift`) and shared provider files under `~/.agents`, then prompts you to replace the placeholder `api_key`.

## Key features

- Native macOS GPUI popup with global shortcuts, menu-bar status item, resizable window, copy controls, and request cancellation when a newer shortcut fires.
- Streaming translations over any OpenAI Chat Completions-compatible server, with custom base URLs, headers (`${session_id}` per translation), timeouts, and `request_parameters`.
- Shared `~/.agents` provider and credential configuration via `llm-profiles`, reusable across tools.
- Ordered multi-file Markdown translation (`gshift`) with sibling-file or `--stdout` output and optional Tree-sitter ANSI highlighting.
- Separated system/user prompts so source documents remain inert and preserve Markdown structure one-to-one.
- Optional login startup (`glossshift autostart enable|disable|status`) and hidden startup (`glossshift --background`). See [docs/desktop-integration.md](./docs/desktop-integration.md).

## Prerequisites

- **Apple Silicon Mac** (`aarch64-darwin`; Intel Macs are not supported).
- **Nix with flakes enabled**.
- **OpenAI-compatible API credentials** (base URL including API prefix such as `/v1`, model, and API key).
- **Accessibility permission** for `GlossShift.app` (System Settings > Privacy & Security > Accessibility) for global selection capture and its simulated `Cmd+C` fallback.

## Setup

Run without installing:

```bash
nix run 'github:totto2727-org/glossshift#glossshift'
nix run 'github:totto2727-org/glossshift#gshift' -- --help
```

Install into your Nix profile:

```bash
nix profile add 'github:totto2727-org/glossshift#glossshift'
nix profile add 'github:totto2727-org/glossshift#gshift'
```

Or consume `glossshift.packages.aarch64-darwin.{glossshift,gshift}` from the `github:totto2727-org/glossshift` flake.

### Configuration

- **App settings** (`~/.config/glossshift/config.toml`, honoring `XDG_CONFIG_HOME`): `source_language`, unique `[[shortcuts]]` (`keys`, non-empty `target_language`), and positive `[window]` dimensions. See [examples/config.toml](./examples/config.toml).
- **Shared providers** (`~/.agents/config.toml`, overrideable with absolute `AGENTS_CONFIG`): `active_provider`, named `[providers.<name>]` entries (`base_url`, `model`, `credential`, timeouts defaulting to 30s first-chunk / 60s idle, optional `headers` and `request_parameters`). See [examples/agents-config.toml](./examples/agents-config.toml).
- **Credentials** (`~/.agents/credentials.toml`, mode `0600`, beside the selected shared config): named `[credentials.<name>]` `api_key` entries. Never commit real keys. See [examples/credentials.toml](./examples/credentials.toml).
- **Legacy migration**: When the shared config does not yet exist, GlossShift non-destructively imports legacy provider settings (and credentials if absent) from its XDG config directory without overwriting existing shared files.

## API

GlossShift exposes two end-user binaries: `glossshift` (desktop app and `autostart` subcommand) and `gshift` (Markdown CLI).

```text
gshift <FILES>... --lang <LANGUAGE> [--force | --stdout [--color <MODE>]]
```

| Input or option | Meaning |
| --- | --- |
| `<FILES>...` | One or more `.md` or `.mbt.md` files, translated sequentially in input order. |
| `-l`, `--lang <LANGUAGE>` | Required target-language code (trimmed, lowercased, ASCII letters/digits/internal hyphens). |
| `-f`, `--force` | Replace existing sibling outputs (including replacing a symlink itself without modifying its target). Conflicts with `--stdout`. |
| `--stdout` | Concatenate translations to stdout in input order without inserted separators. |
| `--color <auto\|always\|never>` | ANSI Markdown highlighting for `--stdout` (default: `auto`, requires `--stdout`). |
| `-h`, `--help` / `-V`, `--version` | Print help or version without loading configuration. |

Without `--stdout`, `gshift` inserts `.<lang>` before `.md` (preserving `.mbt.md` and replacing an existing trailing `.ja`/`.en` segment), rejects input/output collisions before translating, and never writes ANSI escapes to files. With `--stdout --color auto`, redirected output streams byte-plain while terminal output buffers and highlights each translation. Errors print `gshift failed: ...` to stderr with exit code `1`.

For desktop menu-bar, `--background`, and `glossshift autostart` commands, see [docs/desktop-integration.md](./docs/desktop-integration.md).

## Development

See [AGENTS.md](./AGENTS.md) for development commands, constraints, and formal specifications (`specs/*.fsl`).

## License

MIT (declared in `Cargo.toml`; this repository does not currently include a `LICENSE` file).
