#!/usr/bin/env bash
# Release helper. Nothing here commits to main: main only changes through pull requests.
#
#   scripts/release.sh bump 1.0.1    Sets the SDK version constant and the CHANGELOG.md heading
#                                    (with today's date, or $RELEASE_DATE). Run it on a branch,
#                                    then review, commit and open a pull request.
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

# Matches the CHANGELOG heading of a version: "## [1.0.1] - date", "## 1.0.1", "### 1.0.1 (date)".
# The dots of the version are escaped.
heading_pattern() {
  echo "^#+ \[?${version//./\\.}\]?( |\$)"
}

bump_version() {
  if [[ "$(current_version)" == "$version" ]]; then
    echo "$file is already at $version."
    return
  fi
  sed -i '' -E "s/(static let current = \")[^\"]+(\")/\1$version\2/" "$file"
  [[ "$(current_version)" == "$version" ]] || { echo "Could not update $file" >&2; exit 1; }
  echo "Set the SDK version to $version in $file."
}

# Gives the release its '## [X.Y.Z] - date' heading. The date is today's, or $RELEASE_DATE.
#   - a heading for the version marked as planned is renamed in place;
#   - without a heading, one is added under '## [Unreleased]', so the entries waiting there
#     become the release's and Unreleased is left empty;
#   - a heading that is already final is left alone.
bump_changelog() {
  local pattern existing date tmp
  pattern="$(heading_pattern)"
  date="${RELEASE_DATE:-$(date +%Y-%m-%d)}"
  existing="$(grep -E "$pattern" "$changelog" | head -n 1 || true)"

  if [[ -n "$existing" && ! "$existing" =~ [Pp]lanned ]]; then
    echo "$changelog already has a heading for $version. Left as it is."
    return
  fi
  if [[ -z "$existing" ]] && ! grep -q '^## \[Unreleased\]' "$changelog"; then
    echo "$changelog has no '## [Unreleased]' heading to put $version under." >&2
    exit 1
  fi

  tmp="$(mktemp)"
  RE="$pattern" NEW="## [$version] - $date" EXISTING="$existing" awk '
    BEGIN { re = ENVIRON["RE"]; new = ENVIRON["NEW"]; replace = (ENVIRON["EXISTING"] != "") }
    replace && !done && $0 ~ re { print new; done = 1; next }
    { print }
    !replace && !done && /^## \[Unreleased\]/ { print ""; print new; done = 1 }
  ' "$changelog" >"$tmp"
  cat "$tmp" >"$changelog"
  rm -f "$tmp"
  echo "Set the $changelog heading to '## [$version] - $date'."
}

bump() {
  if [[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]]; then
    echo "Do not bump on main: it only changes through pull requests. Create a branch first." >&2
    exit 1
  fi
  # The CHANGELOG first: it is the step that can fail, and then nothing has been changed.
  bump_changelog
  bump_version
  echo "Next: review the changes ('git diff'), commit, and open a pull request."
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

  local heading
  heading="$(grep -E "$(heading_pattern)" "$changelog" | head -n 1 || true)"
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
