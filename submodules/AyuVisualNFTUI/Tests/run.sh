#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
"${SWIFTC:-swiftc}" -warnings-as-errors "$root/Sources/VisualNFTStore.swift" "$root/Tests/main.swift" -o "$temp/visual-nft-tests"
"$temp/visual-nft-tests"
