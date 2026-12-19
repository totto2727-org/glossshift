# GlossShift

GlossShift is a macOS-only Rust application providing a GPUI translation popup (`glossshift`) and a Markdown translation CLI (`gshift`) backed by shared `~/.agents` provider configuration via `llm-profiles`.

## Development commands

Run all commands from the repository root (use `nix develop` when Rust or Just are not installed locally):

| Command | Purpose |
| --- | --- |
| `just fix` | Apply `cargo fmt --all` and strict Clippy fixes (`--all-targets --all-features -D warnings`) |
| `just check` | Run formatting and strict Clippy static analysis without modifying files |
| `just test` | Run Rust unit and integration tests (`cargo test`) |
| `just build` | Build debug binaries (`glossshift` and `gshift`) |
| `just ci` | Run the full local gate (`check`, `test`, `build`) |
| `just dev` | Run the desktop binary directly with Cargo |
| `just cli <ARGS>` | Run `gshift` through Cargo (e.g. `just cli README.md --lang ja --stdout`) |
| `just package-app` / `just run` | Build, ad-hoc sign, and verify `target/GlossShift.app` (and open it for `run`) |
| `just generate-icons` / `just check-icons` | Regenerate or verify app and menu-bar icon assets on macOS |

## Constraints and boundaries

- **Platform and tooling**: macOS-only (`aarch64-darwin` in Nix). Keep committed source, examples, and documentation in English only; do not create `CLAUDE.md` or `.ja.md` duplicates.
- **Pinned Git dependency**: `llm-profiles` is pinned to a Git revision in `Cargo.toml` (`features = ["rig"]`). When changing that revision, update both `Cargo.lock` and the fixed output hash in `package.nix`; do not claim a Nix build passes from Cargo checks alone.
- **Rust and module boundaries**: `unsafe_code` is forbidden and Clippy `all`/`pedantic`/`unwrap_used`/`expect_used` are denied. Keep `selection.rs` as the only macOS Accessibility/pasteboard boundary, `ui.rs` as the only GPUI view-state mutator, and `autostart.rs` free of `launchctl`/GUI calls.
- **Concurrency and streaming**: Use bounded channels across callback, UI, CLI, and network boundaries. Attach a `RequestId` to every `TranslationEvent`, cancel the active stream before starting a newer translation, and ignore stale `RequestId` events in the UI.
- **Config and safety**: Treat shortcuts, TOML, Accessibility values, and HTTP responses as untrusted input. Tests must use temporary paths and never read or migrate the developer's real home config. Legacy migration must never overwrite existing shared files or mutate legacy files. Never commit credentials, log API keys, or weaken failing tests/lints.
- **CLI output**: Never write ANSI escapes to files or to redirected stdout under `--color auto`.

## Specifications and docs

- [specs/translation-plan.fsl](./specs/translation-plan.fsl): `gshift` language validation, sibling-path resolution, collision/symlink preflight, and stdout/file output contract.
- [specs/inference-policy.fsl](./specs/inference-policy.fsl): Provider config migration, selection capture fallback, streaming worker cancellation/timeouts, and `RequestId` isolation.
- [specs/desktop-lifecycle.fsl](./specs/desktop-lifecycle.fsl): LaunchAgent autostart management, `--background` startup, popup hide-on-close, and menu-bar quit lifecycle.
- [docs/desktop-integration.md](./docs/desktop-integration.md): Read when changing the menu-bar status item, `--background` startup, or LaunchAgent autostart behavior.
- [packaging/ICONS.md](./packaging/ICONS.md): Read when modifying or regenerating application or tray icon assets.
