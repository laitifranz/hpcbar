#!/bin/bash
# Releases a version: checks that main is ready, then creates and pushes the tag. The release
# workflow does the rest (build check, GitHub release with notes).
#
#   ./Scripts/release.sh 0.3.0
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {
    echo "release: $1" >&2
    exit 1
}

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "give a version such as 0.3.0"
TAG="v$VERSION"

[ "$(git branch --show-current)" = "main" ] || fail "switch to main first"
[ -z "$(git status --porcelain --untracked-files=no)" ] || fail "commit or stash your changes first"
git remote get-url origin >/dev/null 2>&1 || fail "there is no remote called origin"

git fetch --quiet --tags origin
git rev-parse --quiet --verify "refs/tags/$TAG" >/dev/null && fail "$TAG already exists"
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "main and origin/main differ: push or pull first"

LATEST="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
if [ -n "$LATEST" ]; then
    NEWEST="$(printf '%s\n%s\n' "${LATEST#v}" "$VERSION" | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)"
    [ "$NEWEST" = "$VERSION" ] || fail "$VERSION is not newer than $LATEST"
fi

swift format lint --strict --recursive Sources Tests Scripts Package.swift
swift test

git tag --annotate "$TAG" --message "HPCBar $VERSION"
git push origin "$TAG"
echo "Pushed $TAG. The release workflow publishes it."
