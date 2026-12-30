#!/bin/sh
# Builds and runs the catalogue tool on macOS or Linux.
#
#   tool/validate.sh build                  compile build/validate_catalogue (AOT)
#   tool/validate.sh COMMAND [FLAGS...]     run it, building first if needed
#
# COMMAND is any validate_catalogue command: produce, resume, retry, stop,
# status, inspect, explain, bench, export, keygen, sign, verify-packs,
# reproduce, sizes, publish-prepare, bundle, check-release, audit, modes.
# `tool/validate.sh help` lists them with their flags. The full walk-through
# is https://tabletop-games.github.io/Pathwise/catalogue/catalogue-production/.
set -eu
cd "$(dirname "$0")/.."
BIN=build/validate_catalogue

build() {
  rev=$(git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)
  dirty=false
  if [ -n "$(git status --porcelain -- lib/logic 2>/dev/null)" ]; then dirty=true; fi
  hash=$(dart run tool/catalogue/source_hash.dart)
  mkdir -p build
  dart compile exe tool/validate_catalogue.dart -o "$BIN" \
    -DENGINE_REV="$rev" -DENGINE_HASH="$hash" -DENGINE_DIRTY="$dirty"
  echo "Built $BIN for engine $hash (commit $rev, modified: $dirty)"
}

command=${1:-help}
case "$command" in
  build) build ;;
  help | -h | --help) [ -x "$BIN" ] || build; exec "$BIN" help ;;
  *)
    [ -x "$BIN" ] || build
    shift
    exec "$BIN" "$command" "$@" ;;
esac
