#!/usr/bin/env bash
# Prepares a release: sets the SDK version constant, commits and tags.
# Usage: scripts/release.sh 1.0.1
# Pushing the tag is left to you: git push origin main --tags
set -euo pipefail

version="${1:-}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Usage: $0 <major.minor.patch>" >&2
  exit 1
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "The working tree has uncommitted changes. Commit or stash them first." >&2
  exit 1
fi
if git rev-parse -q --verify "refs/tags/$version" >/dev/null; then
  echo "Tag $version already exists." >&2
  exit 1
fi

file="Sources/EgoiPushCore/Support/SDKVersion.swift"
sed -i '' -E "s/(static let current = \")[^\"]+(\")/\1$version\2/" "$file"
grep -q "\"$version\"" "$file" || { echo "Could not update $file" >&2; exit 1; }

echo "Running tests…"
xcodebuild test -scheme EgoiPushKit-Package \
  -destination 'platform=iOS Simulator,name=iPhone 17' -quiet

git add "$file"
git commit -m "Release $version"
git tag -a "$version" -m "EgoiPushKit $version"
echo "Tagged $version. Update CHANGELOG.md if needed, then: git push origin main --tags"
