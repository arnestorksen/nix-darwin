#!/usr/bin/env bash
# Refresh hash + version in epic-games-launcher.nix from Epic's unversioned URL.
# Called by nix-rebuild; no-op when nothing changed.
set -euo pipefail
nixfile="$(dirname "$(readlink -f "$0")")/epic-games-launcher.nix"
url=$(sed -n 's/.*url = "\(.*\)";/\1/p' "$nixfile")
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/e.deb" "$url"
hash=$(nix hash file --type sha256 --sri "$tmp/e.deb")
grep -q "$hash" "$nixfile" && exit 0
version=$(nix run nixpkgs#dpkg -- -f "$tmp/e.deb" Version | sed 's/[+~].*//')
sed -i -E "s|hash = \"sha256-[^\"]*\"|hash = \"$hash\"|; s|version = \"[^\"]*\"|version = \"$version\"|" "$nixfile"
echo "Epic Games Launcher -> $version"
