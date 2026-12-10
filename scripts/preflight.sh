#!/usr/bin/env bash
# Preflight gate for VexPortal, run locally and by CI (.github/workflows/ci.yml).
#
# Every command runs through `nix develop -c ...` so GTK4/libadwaita/glib are
# on PKG_CONFIG_PATH — never bare `cargo`, never `nix shell` (see "Forbidden
# commands" in AGENTS.md).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

echo "==> cargo fmt --check"
nix develop -c cargo fmt --all -- --check

echo "==> cargo check --workspace"
nix develop -c cargo check --workspace

echo "==> cargo clippy --workspace --all-targets"
nix develop -c cargo clippy --workspace --all-targets

echo "==> cargo test --workspace"
nix develop -c cargo test --workspace

echo "==> preflight passed"
