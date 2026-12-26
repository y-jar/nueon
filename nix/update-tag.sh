#!/usr/bin/env bash
# `nix run .#update -- tag [version|today]`
#
# Sets the app version everywhere it is stored, so the git tag you push next
# matches what CI checks (check-version.sh requires the tag to equal v<version>).
#
# nueon versions are dates, YY.M.D with no zero padding (26.10.17). The real
# work is done by scripts/bump-version.sh, the same script the `bump` command
# in the dev shell runs; this wrapper adds the safety checks and prints the
# next steps.
#
# It only edits files. It never commits, tags or pushes.
set -euo pipefail

usage() {
  cat <<'USAGE'
update tag: set the app version in every file that carries it

usage: update tag [options] [VERSION | today]

  VERSION        an exact date version, YY.M.D with no zero padding: 26.10.17
                 (a leading v is fine)
  today          today's date (the default)
  -n, --dry-run  show what would change; do not edit any file
  -f, --force    allow a dirty working tree
  -h, --help     show this help

Files updated by scripts/bump-version.sh: Cargo.toml, Cargo.lock, package.json,
package-lock.json, src-tauri/tauri.conf.json and flake.nix.

It checks first: you are on a clean `main`, the new version is higher than the
current one, and the tag does not exist locally or on origin. It only edits
files, then prints the commands to commit, tag and push.
USAGE
}

die() {
  echo "update tag: $*" >&2
  exit 1
}

dry_run=0
force=0
target=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    -n | --dry-run) dry_run=1 ;;
    -f | --force) force=1 ;;
    -*) die "unknown option '$1' (try --help)" ;;
    *)
      [ -z "$target" ] || die "more than one version given"
      target="$1"
      ;;
  esac
  shift
done

[ -f Cargo.toml ] && [ -f scripts/bump-version.sh ] && [ -f scripts/version-lib.sh ] ||
  die "run this from the nueon repository root"

# Reuse nueon's own version rules (version_valid, version_gt).
# shellcheck source=scripts/version-lib.sh
. scripts/version-lib.sh

current="$(grep -m1 '^version' Cargo.toml | cut -d'"' -f2)"
version_valid "$current" || [ "$current" = "0.1.0" ] ||
  die "cannot read a valid current version from Cargo.toml (got '$current')"

case "${target:-today}" in
  today) new="$(date +%y.%-m.%-d)" ;;
  *) new="${target#v}" ;;
esac
version_valid "$new" || die "'$new' is not a date version like 26.10.17 (YY.M.D, no zero padding)"

if [ "$current" != "0.1.0" ]; then
  [ "$new" != "$current" ] || die "the version is already $current; pick a later date (e.g. tomorrow's)"
  version_gt "$new" "$current" || die "new version $new must be later than the current $current"
fi

tag="v${new}"

# --- safety checks -----------------------------------------------------------
if git rev-parse --git-dir >/dev/null 2>&1; then
  branch="$(git rev-parse --abbrev-ref HEAD)"
  [ "$branch" = "main" ] || die "you are on '$branch'; releases are cut from main"
  if [ "$force" -eq 0 ] && [ -n "$(git status --porcelain)" ]; then
    die "the working tree has uncommitted changes; commit or stash them (or pass --force)"
  fi
  git rev-parse -q --verify "refs/tags/${tag}" >/dev/null && die "tag ${tag} already exists locally"
  if git remote get-url origin >/dev/null 2>&1 &&
    git ls-remote --exit-code --tags origin "refs/tags/${tag}" >/dev/null 2>&1; then
    die "tag ${tag} already exists on origin"
  fi
  highest="$(git tag --list 'v*' | sed 's/^v//' | while IFS= read -r t; do
    version_valid "$t" && printf '%s\n' "$t"
  done | version_max)"
  if [ -n "$highest" ] && ! version_gt "$new" "$highest"; then
    die "new version $new must be later than the highest existing tag v$highest"
  fi
fi

echo "current version: ${current}"
echo "new version:     ${new}  (tag ${tag})"

if [ "$dry_run" -eq 1 ]; then
  echo "dry run: no files changed"
  exit 0
fi

# --- edit the files (the repo's own bump script) -----------------------------
sh scripts/bump-version.sh "$new" >/dev/null

# --- verify with the repo's own gate -----------------------------------------
sh scripts/check-version.sh >/dev/null || die "check-version.sh rejected the result (nothing was committed; use git checkout to undo)"

echo
echo "updated: Cargo.toml, Cargo.lock, package.json, package-lock.json, src-tauri/tauri.conf.json, flake.nix"
echo
cat <<NEXT
Next steps, in order:

  1. Check:   nix-shell --run gates
  2. Commit:  git commit -am "release: ${new}"
  3. Push:    git push origin main
  4. Tag:     git tag ${tag} && git push origin ${tag}
  5. Wait for the Release workflow (github.com/y-jar/nueon/actions). It builds
     the AppImage, .deb and .rpm and creates a DRAFT release.
  6. Publish the draft: gh release edit ${tag} --draft=false
  7. Hash:    nix run .#update -- hash ${new}
  8. Commit and push the new hash: git commit -am "packaging: nueon-bin hash for ${tag}" && git push origin main

Run 'nix run .#help' for the full guide.
NEXT
