# Releasing

How to publish a release. One version bump, one tag, one CI run, then publish
the draft. You only need `git` (and a browser or the `gh` CLI).

## The short version

```sh
nix run .#update -- tag        # 1. bump every version file (to today's date)
nix-shell --run gates          # 2. check, then commit
git commit -am "release: <version>"
git push origin main           # 3. push
git tag v<version> && git push origin v<version>   # 4. tag and push the tag
                               # 5. wait for the Release workflow
gh release edit v<version> --draft=false           # 6. publish the draft
nix run .#update -- hash       # 7. refresh the Nix hash, commit and push it
```

`nix run .#help` prints this guide, and `nix run .#update -- tag` prints the
exact commands for the version it just set. Flags go after the `--`.

GitHub Releases are just a place to attach files to a git tag. The workflow
(`.github/workflows/release.yml`) builds the `.AppImage`, `.deb` and `.rpm` on
Ubuntu and attaches them to the release for you — you never download from
Actions and re-upload by hand.

## Step by step

### 1. Bump the version

The version is the release date, `YY.M.D` (no zero padding). One command sets
it everywhere it is stored:

```sh
nix run .#update -- tag             # today's date
nix run .#update -- tag 26.10.17    # a specific, later date
nix run .#update -- tag -n          # dry run: show the version, change nothing
```

It runs `scripts/bump-version.sh` (Cargo.toml, Cargo.lock, package.json,
package-lock.json, tauri.conf.json, flake.nix) and `scripts/check-version.sh`.
It refuses when you are not on a clean `main`, when the version is not later
than the current one and the highest `v*` tag, or when the tag already exists
locally or on origin. It never commits, tags or pushes.

The dev-shell `bump` command does the same edit without the safety checks.
Then run the checks and commit:

```sh
nix-shell --run gates
git commit -am "release: 26.10.17"
```

The tag and the version must agree: `check-version.sh` enforces `v<version>`,
and the Release workflow stops if they differ.

### 2. Push and tag

```sh
git push origin main
git tag v26.10.10
git push origin v26.10.10
```

Pushing the `v*` tag is what starts the Release workflow.

### 3. Watch CI

Go to **github.com/`<you>`/nueon → Actions → Release**. It builds on Ubuntu
(where the AppImage can be built — NixOS can't, see below) and, on success,
creates a **draft** release named `nueon v26.10.10` with the three packages
attached.

### 4. Publish the draft

> **Do not create the release by hand.** The workflow already creates a draft
> release for the tag and uploads the packages to it. Creating your own release
> for the same tag leaves a published-but-empty release while the real assets
> sit in the hidden draft. Just publish the draft.

In the browser: **Releases → the draft → Edit → Publish release**.

Or with the `gh` CLI:

```sh
gh release edit v26.10.10 --draft=false
```

The assets then appear on the public **Releases** page, which is where the
README points users.

### 5. Refresh the Nix hash (after publishing)

`nueon-bin` fetches the published `.deb`. Its version, URL and hash live in
`nix/release.nix`, and one command rewrites that file from the real release.
Run it **after** you publish the draft (a draft has no public download URL):

```sh
nix run .#update -- hash --help    # flags go after the `--`
nix run .#update -- hash           # latest published release
nix run .#update -- hash 26.10.17  # a specific release
nix run .#update -- hash -n        # dry run
```

It downloads the `.deb`, computes the SRI hash and writes `nix/release.nix`. It
edits that one file only: no commit, no push, no pull request. Review the diff,
then commit and push so remote users of the flake get the matching hash:

```sh
git diff nix/release.nix
git commit -am "packaging: nueon-bin hash for v26.10.17"
git push origin main
```

Then verify: `nix build .#nueon-bin`. Until you push, a remote
`nix build github:y-jar/nueon#nueon-bin` still points at the previous release
(never at a hash that does not match), so the order is: publish, update, push.

`npmDepsHash` (frontend, in `flake.nix`) is separate. It only changes when
`package-lock.json` does: take the SRI hash (`sha256-...=`) from the failing
`nix build` log. A release that only bumps versions usually skips it.

## Building locally (optional, for a preview)

`bundle` (alias for `scripts/bundle.sh`) builds `.deb` and `.rpm` locally into
`~/downloads/nueon-<version>/` with a `SHA256SUMS`. The `.AppImage` is attempted
but skipped on NixOS — `linuxdeploy`'s gstreamer plugin needs `/bin/bash`, which
NixOS doesn't provide. That's fine: CI builds the AppImage on Ubuntu, so the tag
push is the complete path.

## Notes

- `releaseDraft: true` means nothing is public until you publish — safe to run
  the tag and inspect the assets first.
- The Release workflow runs on `ubuntu-22.04` for the widest glibc baseline.
- If a release already exists for the tag, the workflow updates that release's
  assets instead of creating a new one.
