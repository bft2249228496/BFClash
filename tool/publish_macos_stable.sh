#!/usr/bin/env bash
set -euo pipefail

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[1-9][0-9]*$ ]]
tag="v${VERSION%%+*}"
base="BfClash-${VERSION%%+*}-macos-arm64"
archive="release/$base.zip"
feed_path=updates/macos/stable.xml

case "${1:-}" in
  sign)
    (cd release && shasum -a 256 -c SHA256SUMS.txt)
    umask 077
    scratch="$(mktemp -d)"
    trap 'rm -rf "$scratch"' EXIT
    printf '%s\n' "$SPARKLE_PRIVATE_KEY" > "$scratch/key.pem"
    unset SPARKLE_PRIVATE_KEY
    openssl pkey -in "$scratch/key.pem" -pubout -outform DER -out "$scratch/public.der"
    public_key="$(tail -c 32 "$scratch/public.der" | openssl base64 -A)"
    python3 - "$archive" "$public_key" <<'PY'
import plistlib
import sys
from zipfile import ZipFile

archive, key = sys.argv[1:]
with ZipFile(archive) as update:
    metadata = plistlib.loads(update.read("BfClash.app/Contents/Info.plist"))
if metadata.get("SUPublicEDKey") != key:
    raise SystemExit("The Stable signing key does not match the key embedded in the app")
PY
    openssl pkeyutl -sign -rawin -inkey "$scratch/key.pem" -in "$archive" -out "$scratch/signature"
    openssl pkeyutl -verify -rawin -pubin -inkey "$scratch/public.der" -keyform DER \
      -in "$archive" -sigfile "$scratch/signature"
    signature="$(openssl base64 -A -in "$scratch/signature")"
    python3 tool/macos_appcast.py "$VERSION" "$archive" "$signature" > "$RUNNER_TEMP/stable.xml"
    ;;

  publish)
    test "$GITHUB_REF" = refs/heads/main
    git fetch --no-tags origin "refs/tags/$tag"
    test "$(git rev-parse 'FETCH_HEAD^{commit}')" = "$STABLE_SOURCE"
    test "$(gh api "repos/$GITHUB_REPOSITORY/releases/latest" --jq .tag_name)" = "$tag"
    test -s "$RUNNER_TEMP/stable.xml"
    (cd release && shasum -a 256 -c SHA256SUMS.txt)
    (cd release && shasum -a 256 "$base.dmg" "$base.zip" > SHA256SUMS-macos.txt)

    assets="$(gh api "repos/$GITHUB_REPOSITORY/releases/tags/$tag" --jq '.assets')"
    for file in "release/$base.dmg" "$archive" release/SHA256SUMS-macos.txt; do
      name="${file##*/}"
      digest="sha256:$(shasum -a 256 "$file" | cut -d ' ' -f 1)"
      existing="$(jq -c --arg name "$name" '.[] | select(.name == $name)' <<< "$assets")"
      if [[ -z "$existing" ]]; then
        gh release upload "$tag" "$file" --repo "$GITHUB_REPOSITORY"
      else
        test "$(jq -r '.digest' <<< "$existing")" = "$digest"
      fi
      actual="$(gh api "repos/$GITHUB_REPOSITORY/releases/tags/$tag" --jq \
        ".assets[] | select(.name == \"$name\" and .state == \"uploaded\") | .digest")"
      test "$actual" = "$digest"
    done

    test "$(gh api "repos/$GITHUB_REPOSITORY/releases/latest" --jq .tag_name)" = "$tag"
    endpoint="repos/$GITHUB_REPOSITORY/contents/$feed_path"
    previous="$(gh api "$endpoint?ref=main" --jq .sha)"
    expected="$(git hash-object "$RUNNER_TEMP/stable.xml")"
    if [[ "$previous" != "$expected" ]]; then
      test "$previous" = "$(git rev-parse "$STABLE_SOURCE:$feed_path")"
      gh api -X PUT "$endpoint" -f branch=main -f sha="$previous" \
        -f message="chore(release): update macOS feed for $tag [skip ci]" \
        -f content="$(openssl base64 -A -in "$RUNNER_TEMP/stable.xml")" --jq .commit.sha
    fi
    test "$(gh api "$endpoint?ref=main" --jq .sha)" = "$expected"
    ;;

  *)
    echo "Usage: $0 {sign|publish}" >&2
    exit 2
    ;;
esac
