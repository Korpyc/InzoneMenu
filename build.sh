#!/bin/zsh
set -eu
cd "${0:A:h}"
export MACOSX_DEPLOYMENT_TARGET=14.0
mkdir -p build
stage=$(mktemp -d)
app="$stage/InzoneMenu.app"
mkdir -p "$app/Contents/MacOS"
clang -O2 -c Sources/Receiver.c -o build/receiver.o
swiftc -module-cache-path build/cache -O -import-objc-header Sources/Receiver.h Sources/*.swift build/receiver.o -framework IOKit -o "$app/Contents/MacOS/InzoneMenu"
cp Info.plist "$app/Contents/"
xattr -cr "$app"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app" > build/staged
echo "Built $app"
