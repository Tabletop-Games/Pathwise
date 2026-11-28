#!/bin/sh
# Builds and drives the catalogue validator on macOS or Linux.
#
#   tool/validate.sh build
#   tool/validate.sh bench [--workers 1,4,6,8,10] [--levels 240]
#   tool/validate.sh start  [DIR] [--levels 1-100000] [--workers 8]
#   tool/validate.sh stop   [DIR]
#   tool/validate.sh resume [DIR] [--workers 8]
#   tool/validate.sh status [DIR]
#   tool/validate.sh report [DIR] [--confirm-duplicates 50]
#   tool/validate.sh rerun  FROM_DIR [NEW_DIR] [--workers 8]
#
# DIR defaults to validation/catalogue. Everything else is passed to the
# validator; see `build/validate_catalogue help`.
set -eu
cd "$(dirname "$0")/.."
BIN=build/validate_catalogue
DEFAULT=validation/catalogue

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

need_binary() {
  if [ ! -x "$BIN" ]; then echo "Run tool/validate.sh build first." >&2; exit 2; fi
}

dir_arg() {
  # First argument is a directory unless it starts with --.
  case "${1:-}" in
    ''|--*) echo "$DEFAULT" ;;
    *) echo "$1" ;;
  esac
}

command=${1:-help}
[ $# -gt 0 ] && shift
case "$command" in
  build) build ;;
  bench) need_binary; "$BIN" bench "$@" ;;
  start)
    need_binary
    dir=$(dir_arg "${1:-}"); case "${1:-}" in ''|--*) ;; *) shift ;; esac
    exec "$BIN" run --dir "$dir" --levels 1-100000 "$@" ;;
  resume)
    need_binary
    dir=$(dir_arg "${1:-}"); case "${1:-}" in ''|--*) ;; *) shift ;; esac
    exec "$BIN" resume --dir "$dir" "$@" ;;
  stop)
    need_binary
    dir=$(dir_arg "${1:-}")
    exec "$BIN" stop --dir "$dir" ;;
  status)
    need_binary
    dir=$(dir_arg "${1:-}")
    exec "$BIN" status --dir "$dir" ;;
  report)
    need_binary
    dir=$(dir_arg "${1:-}"); case "${1:-}" in ''|--*) ;; *) shift ;; esac
    exec "$BIN" report --dir "$dir" "$@" ;;
  rerun)
    need_binary
    from=${1:?usage: rerun FROM_DIR [NEW_DIR]}; shift
    new=validation/rerun
    case "${1:-}" in ''|--*) ;; *) new=$1; shift ;; esac
    exec "$BIN" rerun --from "$from" --dir "$new" "$@" ;;
  *) sed -n '2,15p' "$0" ;;
esac
