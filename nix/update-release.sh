#!/usr/bin/env bash
# Refresh nix/release.nix from a published GitHub release, so the `nueon-bin`
# package in flake.nix has a matching hash for remote users.
#
# It downloads the release .deb, hashes it, and rewrites nix/release.nix. It
# does not commit, push, tag or open a pull request: review the diff, then
# commit and push yourself.
#
# Run it through the flake (note the `--`, which hands the flags to this script
# instead of to `nix run`):
#
#   nix run .#update-release -- -h
#   nix run .#update-release              # latest published release
#   nix run .#update-release -- v26.10.17 # a specific release
#   nix run .#update-release -- -v 26.10.17
set -euo pipefail

repo="https://github.com/y-jar/nueon"
release_file="nix/release.nix"
# Date versions, YY.M.D with no zero padding (same rule as version-lib.sh).
version_re='^[0-9]{2}\.([1-9]|1[0-2])\.(0|[1-9]|[12][0-9]|3[01])$'

usage() {
  cat <<'EOF'
update-release: refresh nix/release.nix from a published nueon release

usage: update-release [options] [VERSION]

  VERSION        release to use: 26.10.17 or v26.10.17 (default: latest
                 published release)
  -v, --version  same as VERSION, as an option
  -n, --dry-run  print what would be written; do not change any file
  -h, --help     show this help

Run from the repository root. Through the flake, pass the flags after `--`:

  nix run .#update-release -- -h
  nix run .#update-release
  nix run .#update-release -- v26.10.17

The script only edits nix/release.nix. Review `git diff`, then commit and push.
EOF
}

die() {
  echo "update-release: $*" >&2
  exit 1
}

version=""
dry_run=0
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    -n | --dry-run) dry_run=1 ;;
    -v | --version)
      [ $# -ge 2 ] || die "$1 needs a version, e.g. $1 26.10.17"
      version="$2"
      shift
      ;;
    -*) die "unknown option '$1' (try --help)" ;;
    *)
      [ -z "$version" ] || die "more than one version given"
      version="$1"
      ;;
  esac
  shift
done

[ -f flake.nix ] && [ -d nix ] || die "run this from the nueon repository root"

# The newest published (non-draft) release when no version was given.
latest_version() {
  local tag
  tag="$(curl -fsSL "https://api.github.com/repos/y-jar/nueon/releases/latest" |
    sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n 1)"
  [ -n "$tag" ] || die "could not find a published release (is one published, not a draft?)"
  echo "$tag"
}

[ -n "$version" ] || version="$(latest_version)"
version="${version#v}"
[[ "$version" =~ $version_re ]] || die "'$version' is not a YY.M.D version like 26.10.17"

tag="v${version}"
url="${repo}/releases/download/${tag}/nueon_${version}_amd64.deb"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

echo "downloading ${url}"
curl -fsSL --retry 3 -o "$tmp" "$url" ||
  die "download failed: is ${tag} published (not a draft) with its .deb attached?"

hash="$(nix hash file --type sha256 --sri "$tmp")"

new_contents="$(
  cat <<EOF
# The published release that \`nueon-bin\` fetches. Rewritten by
# \`nix run .#update-release -- <version>\` (nix/update-release.sh); do not edit
# by hand. It may trail \`Cargo.toml\` until the next release is published.
{
  version = "${version}";
  url = "${url}";
  hash = "${hash}";
}
EOF
)"

echo "version: ${version}"
echo "hash:    ${hash}"

if [ "$dry_run" -eq 1 ]; then
  echo "dry run: ${release_file} not changed"
  exit 0
fi

printf '%s\n' "$new_contents" >"$release_file"
echo "wrote ${release_file}"

if git diff --quiet -- "$release_file" 2>/dev/null; then
  echo "no change: ${release_file} was already up to date"
else
  git --no-pager diff -- "$release_file" 2>/dev/null || true
fi

echo "next: review the diff, then commit and push nix/release.nix"
