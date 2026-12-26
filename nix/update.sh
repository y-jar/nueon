#!/usr/bin/env bash
# `nix run .#update -- <tag|hash|help> [args]`: dispatch to the release helpers.
#
# The real work lives in update-tag.sh and update-hash.sh; the flake puts the
# three scripts and the help text next to this one and exports their paths.
set -euo pipefail

usage() {
  cat <<'USAGE'
usage: nix run .#update -- <command> [args]

  tag [version|today]              bump the version in every file
  hash [version]                    refresh nix/release.nix from a release
  help                              the full guide

Flags go after the `--`. Try: nix run .#update -- tag --help
USAGE
}

cmd="${1:-help}"
[ $# -eq 0 ] || shift

case "$cmd" in
  tag) exec bash "$UPDATE_TAG_SCRIPT" "$@" ;;
  hash) exec bash "$UPDATE_HASH_SCRIPT" "$@" ;;
  help | -h | --help) cat "$HELP_TEXT" ;;
  *)
    echo "update: unknown command '$cmd'" >&2
    usage >&2
    exit 1
    ;;
esac
