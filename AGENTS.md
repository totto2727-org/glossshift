# GlossShift

GlossShift is an Apple Silicon macOS local translation suite organized as a PNPM + Vite+ TypeScript workspace:

- `app/desktop`: NSH 0.5.0 macOS popup UI, controller, and desktop adapters (with one-shot Swift Accessibility helper in `helper/`).
- `app/cli`: Standalone Node.js 26 + Effect 4 CLI (`gshift`) for ordered Markdown translation and private autostart dispatch, free of NSH and Swift.
- `package/runtime`: Shared local translation policy, PLaMo 3 model presets, `llama-server` lifecycle, `local.json`/`config.toml` config, and LaunchAgent autostart.
- `package/nsh-platform`: Application-independent NSH Effect Platform services (`@glossshift/nsh-platform`).

## Development commands

Run from the repository root inside `nix develop` (provides Node.js 26, NSH 0.5.0, Swift helper, Metal-enabled `llama-server`, `curl`, `coreutils`, and `vp`):

| Command                                                              | Purpose                                                                                            |
| -------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| `vp install --frozen-lockfile`                                       | Install locked workspace dependencies via Vite+                                                    |
| `vp run check` / `vp run fix`                                        | Check or auto-fix formatting and lint (`just ci` runs `vp install --frozen-lockfile && vp run ci`) |
| `vp run typecheck`                                                   | Run each workspace package's host-specific TypeScript check (`nsh check .` or `tsc --project .`)   |
| `vp run dev` / `run` / `build` / `package`                           | Develop, run, bundle, or package `app/desktop` via NSH                                             |
| `vp run test` / `test-platform` / `test-inference` / `test-settings` | Run official NSH desktop, platform, inference, and settings test suites                            |
| `vp run test-cli` / `vp run cli -- <ARGS>`                           | Run Vitest CLI contract tests or invoke `gshift` on Node.js 26                                     |

## Constraints and boundaries

- **Platform and docs**: Apple Silicon macOS (`aarch64-darwin`) only. Keep source, config, commits, and canonical docs in English; do not create `CLAUDE.md` or `.ja.md` duplicates.
- **Workspace and TypeScript**: Use `workspace:*` and PNPM catalogs; resolve shared code via `@glossshift/runtime/*` and `@glossshift/nsh-platform` source exports. Keep `tsconfig.base.json` (`include: ["${configDir}/**/*"]`) and separate NSH vs Node type programs. No `index.ts`/`index.tsx` barrels; use kebab-case filenames (except NSH `App.tsx`) and `Data.TaggedError` / `Data.TaggedEnum` / `Schema.TaggedStruct`.
- **Desktop and Swift helper**: Use official prebuilt NSH 0.5.0 hosts without custom Rust code. Keep Accessibility capture in `helper/` (nonprompting, bounded JSON, never simulates `Cmd+C` or mutates clipboard). Use one scoped Effect runtime, bounded lossless delta transport, connection-namespaced `RequestId`, hide-on-close popup, and scope-safe teardown.
- **Local inference and config**: Bind `llama-server` only to `127.0.0.1` with a per-launch random auth key in a private temp file; never connect to hosted endpoints or read `~/.agents`. Verify SHA-256 before caching, reuse offline cache without network calls, compute completion budget from remaining context after prompt tokenization, require explicit `contextSize` for unknown custom GGUFs, and fail on context overflow or output truncation.
- **Native CLI and tests**: `gshift` with no args shows help; `--tui` is rejected. Validate language, sibling paths, collisions, and symlinks before loading config/model; never write ANSI to files or redirected `--color auto` stdout. Mark test-only files with `.test`, use isolated temp paths, keep production Nix inputs test-free, and do not add check phases to Nix derivations or change CI runners without approval.

## Specifications and docs

- [specs/translation-plan.fsl](./specs/translation-plan.fsl) — `gshift` CLI preflight, language/path normalization, collision/symlink safety, and output styling contract.
- [specs/inference-policy.fsl](./specs/inference-policy.fsl) — Local model config/preset resolution, SHA-256 cache/download integrity, loopback `llama-server` budget, and `RequestId` isolation.
- [specs/desktop-lifecycle.fsl](./specs/desktop-lifecycle.fsl) — LaunchAgent autostart safety, background startup, hide-on-close popup, and connection-scope teardown.
- [docs/runtime-architecture.md](./docs/runtime-architecture.md) — Process, host, and Nix packaging boundaries.
- [docs/desktop-integration.md](./docs/desktop-integration.md) — Menu-bar status item, icons, `--background`, and LaunchAgent autostart.
- [docs/dependency-compatibility.md](./docs/dependency-compatibility.md) — Pinned NSH 0.5.0 release and retained plist validation patch.
- [package/nsh-platform/platform/README.md](./package/nsh-platform/platform/README.md) — NSH Effect Platform composition API and host limitations.
