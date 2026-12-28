#!/usr/bin/env bash
# Reseed the bridge's Cargo.lock from upstream's, so the app ships the versions upstream tested.
# Run after every upstream merge.
set -euo pipefail
cd "$(dirname "$0")/.."
cp ../Cargo.lock bridge/Cargo.lock
cargo metadata --manifest-path bridge/Cargo.toml --format-version 1 >/dev/null
