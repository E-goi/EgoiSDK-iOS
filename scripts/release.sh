#!/usr/bin/env bash
# Release helper. Nothing here commits to main: main only changes through pull requests.
#
#   scripts/release.sh bump 1.0.1    Sets the SDK version constant. Run it on a branch,
#                                    then update CHANGELOG.md, commit and open a pull request.
#   scripts/release.sh verify 1.0.1  Checks that the version constant and CHANGELOG.md are
#                                    ready for the release. Also run by the Release workflow.
#   scripts/release.sh tag 1.0.1     After that pull request is merged: checks main and
#                                    creates the annotated tag. Pushing it is left to you;
#                                    the push starts .github/workflows/release.yml.
#
# The version constant is edited with the BSD form of `sed -i ''`, so `bump` is macOS only.
set -euo pipefail

usage() {
  echo "Usage: $0 bump   <major.minor.patch>" >&2
  echo "       $0 verify <major.minor.patch>" >&2
  echo "       $0 tag    <major.minor.patch>" >&2
  exit 1
}

action="${1:-}"
version="${2:-}"
[[ "$action" == "bump" || "$action" == "verify" || "$action" == "tag" ]] || usage
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

file="Sources/Push/Core/Support/SDKVersion.swift"
changelog="CHANGELOG.md"

current_version() {
  sed -n -E 's/.*static let current = "([^"]+)".*/\1/p' "$file"
}

if [[ -n "$(git status --porcelain)" ]]; then
  echo "The working tree has uncommitted changes. Commit or stash them first." >&2
  exit 1
fi

bump() {
  if [[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]]; then
    echo "Do not bump on main: it only changes through pull requests. Create a branch first." >&2
    exit 1
  fi
  if [[ "$(current_version)" == "$version" ]]; then
    echo "$file is already at $version. Nothing to bump."
    return
  fi
  sed -i '' -E "s/(static let current = \")[^\"]+(\")/\1$version\2/" "$file"
  [[ "$(current_version)" == "$version" ]] || { echo "Could not update $file" >&2; exit 1; }
  echo "Set the SDK version to $version in $file."
  echo "Next: give $changelog a '## [$version] - <date>' heading, commit, and open a pull request."
  echo "After it is merged, on main:"
  echo "  $0 tag $version"
}

# The checks shared by `tag` (on a developer's machine) and the Release workflow.
verify() {
  local failed=0

  if [[ "$(current_version)" != "$version" ]]; then
    echo "$file says '$(current_version)', not $version." >&2
    echo "Run '$0 bump $version' on a branch and merge it first." >&2
    failed=1
  fi

  # Accepts "## [1.0.1] - 2026-01-01", "## 1.0.1" and "### 1.0.1 (date)"; the dots are escaped.
  local heading
  heading="$(grep -E "^#+ \[?${version//./\\.}\]?( |$)" "$changelog" | head -n 1 || true)"
  if [[ -z "$heading" ]]; then
    echo "$changelog has no heading for $version (expected '## [$version] - <date>')." >&2
    failed=1
  elif [[ "$heading" =~ [Pp]lanned ]]; then
    echo "$changelog heading for $version is still marked as planned: $heading" >&2
    failed=1
  fi

  [[ "$failed" == 0 ]] || exit 1
  echo "$version is ready to release."
}

tag() {
  git fetch --quiet origin main --tags

  if [[ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]]; then
    echo "HEAD is not origin/main. Check out main and pull the merged release pull request." >&2
    exit 1
  fi
  if git rev-parse -q --verify "refs/tags/$version" >/dev/null; then
    echo "Tag $version already exists." >&2
    exit 1
  fi
  verify

  # Tests are not checked here: the Release workflow runs them on the tagged commit
  # and does not publish the GitHub Release if they fail.
  git tag -a "$version" -m "EgoiSDK $version"
  echo "Tagged $version. Push it to start the release: git push origin $version"
}

"$action"
