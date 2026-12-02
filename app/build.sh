#!/usr/bin/env bash
#
# Builds app/build/Orcatree.app: the app, a copy of the library it runs, and its icon. It needs
# the Swift toolchain that comes with Xcode or its command line tools.
#
#   app/build.sh             build the app
#   app/build.sh --open      build it, then open it

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
root=$(dirname "$here")
app=$here/build/Orcatree.app
resources=$app/Contents/Resources

# The app has the library's version, because the library is what it runs.
version=$(sed -n 's/^readonly ORCATREE_VERSION=//p' "$root/lib/orcatree.sh")
[ -n "$version" ] || {
  echo "build.sh: couldn't read ORCATREE_VERSION from lib/orcatree.sh" >&2
  exit 1
}

swift build --package-path "$here" -c release --product Orcatree
binary=$(swift build --package-path "$here" -c release --show-bin-path)/Orcatree

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$resources/orcatree/lib" "$resources/orcatree/libexec"
cp "$binary" "$app/Contents/MacOS/Orcatree"
sed "s/@VERSION@/$version/g" "$here/Support/Info.plist" >"$app/Contents/Info.plist"

# The bridge finds the library in ../lib, so the two keep the layout they have in the repo.
cp "$root/lib/orcatree.sh" "$resources/orcatree/lib/"
cp "$root/libexec/orcatree-bridge" "$resources/orcatree/libexec/"

swift "$here/Scripts/make-icon.swift" "$resources/AppIcon.icns"

# An ad hoc signature, which is what lets the app run on the Mac that built it.
codesign --force --sign - "$app" 2>/dev/null

echo "Built $app"
if [ "${1:-}" = --open ]; then
  open "$app"
fi
