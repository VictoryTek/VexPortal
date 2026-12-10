# AGENTS.md
**VexPortal** — Desktop GUI application + privileged system daemon (Nix-flake-packaged, NixOS-targeted). Languages: Rust (edition 2021). Frameworks: GTK4 (gtk4-rs 0.9), libadwaita (0.7), glib/gio, zbus 5 (D-Bus), tokio. Package manager(s): Cargo (crates.io) for Rust dependencies; Nix flake for native/system dependencies (gtk4, libadwaita, glib, dbus) and distribution.

## Commands

Build:
- `nix develop -c cargo build --workspace`
- `nix build .#default`

Test:
- `nix develop -c cargo fmt --all -- --check`
- `nix develop -c cargo check --workspace`
- `nix develop -c cargo clippy --workspace --all-targets`
- `nix develop -c cargo test --workspace`
- `nix flake check`
- `nix build .#default` when the change touches packaging, `nix/package.nix`, `nix/module.nix`, `data/`, or affects what ships in the final closure

Preflight (final gate): `bash scripts/preflight.sh`
Fast verify (also run by the Stop hook): `bash scripts/preflight.sh`

## Repository

- Key directories:
  - `src/` — the `vexportal` GTK4 GUI
  - `daemon/` — `vexportal-daemon`, the privileged backend
  - `catalog/` — `vexportal-catalog`: action metadata, argument validation, drift detection
  - `ops/` — `vexportal-ops`: native VexOS operations, no D-Bus and no GTK
  - `nix/`, `data/` — package, NixOS module, polkit actions, D-Bus policy, desktop assets
- Architecture: **Privilege-separated client/daemon over D-Bus.** The GTK4/libadwaita GUI (`vexportal`) never runs as root; it reads role/variant state locally and calls the system daemon (`io.github.vexportal.Daemon`, running as root) over `zbus` for daemon-mode actions. The daemon revalidates every action and argument against the compiled-in `vexportal-catalog`, gates execution through polkit at one of three risk tiers (`safe` / `medium` / `destructive`), then runs it natively (`vexportal-ops`) or `exec`s `just` directly (never through a shell), and audits to journald. `terminal` and `user` mode actions run as the user, without the daemon; a terminal recipe may call `sudo` itself. The catalog crate is the single source of truth shared by both binaries, cross-checked at test time against the justfile actually installed on a built host (drift detection).
- Constraints:
  - CI: `.github/workflows/ci.yml` runs on every pull request and push to `main`: `preflight` (`bash scripts/preflight.sh`) and `flake-check` (`nix flake check`).
  - OS requirements: Linux-only. The GUI links GTK4/libadwaita/glib via `pkg-config`; the daemon talks to the system D-Bus bus and polkit, and reads `/etc/nixos/vexos-variant`. None of this is portable to non-Linux hosts.
  - Build layout: 4-member Cargo workspace; Cargo invocations should target `--workspace`. Building requires GTK4/libadwaita dev files on `PKG_CONFIG_PATH`, which only `nix develop` (not `nix shell`, not a bare host toolchain) reliably provides.
  - Disk: `nix build .#default` and `nix develop` populate the local Nix store on first use. Not destructive, just a one-time fetch/build cost.
  - Drift test: a skipped `catalog_matches_the_installed_justfile` (no `/etc/nixos/justfile` or `just`) is expected off-host, not a failure, and must not be reported as one.
  - Daemon: D-Bus-activated, runs as root, gated by polkit; it cannot be meaningfully exercised by just running the binary outside a real system bus + polkit + systemd-unit context.
  - Security boundary: never propose changes that let the GUI construct a shell command line or bypass the daemon's catalog-validated argv path — this is deliberate (see README "How it runs things"), not an oversight.
  - Secrets (e.g. the RDP password) travel to the daemon's child process via stdin, never argv — preserve this if touching `executor.rs`, `native.rs`, or `ops/`.

### Project-specific rules

- GUI verification: GNOME Shell refuses `org.gnome.Shell.Screenshot.Screenshot` from an ordinary process, so a running VexPortal window cannot be screenshotted directly on this desktop. Confirming a UI change renders requires a nested wlroots compositor, e.g. `nix shell nixpkgs#cage nixpkgs#grim --command bash -c 'cage -- ./result/bin/vexportal & sleep 5; WAYLAND_DISPLAY=wayland-1 grim shot.png'`. `VEXPORTAL_VARIANT=<role>` (e.g. `vexos-server-amd`) can be set to preview another role's page layout without rebuilding or changing the host's actual role.
- `nix shell` itself is not forbidden — it is the documented way to pull in one-off tools (e.g. `nix shell nixpkgs#cage nixpkgs#grim` for GUI screenshot verification). Only using it as a substitute for `nix develop` to build/test this workspace is forbidden.

## Forbidden commands

Never run these. Settings block them where possible.

- `cargo build` / `cargo test` / `cargo check` / `cargo clippy` (bare, without the flake devShell) — reason: this workspace links against GTK4, libadwaita, and glib via `pkg-config`; only the `flake.nix` devShell puts these on `PKG_CONFIG_PATH`, and on NixOS an unwrapped PATH toolchain routinely fails outright. Use instead: `nix develop -c cargo build --workspace` (or `test`, `check`, `clippy`)
- `nix shell nixpkgs#cargo -c cargo build` (or any `cargo` build/test through `nix shell`) — reason: `nix shell` does not export `PKG_CONFIG_PATH`, so anything linking gtk4/libadwaita fails to find them. Use instead: `nix develop -c cargo build --workspace`
- `nixos-rebuild switch` / `boot` / `test` — reason: applies a configuration to the live host; applying is user-initiated. Use instead: `nix build .#default` or `nixos-rebuild dry-build`
- `just rebuild` / `switch` / `update` / `update-all` / `rollback` (the host's `/etc/nixos/justfile`) — reason: changes the live host; applying is user-initiated. Use instead: `nix build .#default`

## How to work

State the task's tier in one line before starting. If it fits two, use the larger.

- **Tier 1 — ask or explore** (questions, reading code, anything that changes no files): just answer.
- **Tier 2 — standard change** (bug fix, small feature, config or docs change, tests; a few files, no new dependency, no change to a public interface, schema, or build/CI config).
- **Tier 3 — major change** (new dependency; many files or modules; public interface, schema, or migration; security-sensitive code; build, CI, or deploy config; hard to reverse): plan mode, and **wait for approval** before editing.

For Tier 2 and 3, and whenever a workflow skill runs, load the `land` skill before the first edit: it holds the steps, the git and GitHub rules, review, merging, and commit text. If it is not installed, say so and stop at an open pull request. The user can ask for more or less process ("just do it", "full process"); forbidden commands, verification, review, and the merge rules still apply.

The git guard hook is for accidents: add no rules or parsing to it for contrived bypasses.

Merge policy: ask before merging, then merge when the `land` skill's merge rules hold. To make a human click merge instead, change this line to "Merge policy: stop at an open pull request."

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues (`VictoryTek/VexPortal`, via `gh`). See `docs/agents/issue-tracker.md`.

### Triage labels

Default labels: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context. See `docs/agents/domain.md`.
