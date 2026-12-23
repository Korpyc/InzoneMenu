#!/bin/zsh
set -eu
cd "${0:A:h}"
export MACOSX_DEPLOYMENT_TARGET=14.0
profile="$HOME/Library/Application Support/InzoneMenu/signing.sha1"
universal=0
case "${1:-}" in
    --universal) universal=1 ;;
    '') ;;
    *) echo "Usage: ./build.sh [--universal]" >&2; exit 2 ;;
esac
identity=-
if [[ -e "$profile" ]]; then
    identity=$(cat "$profile")
    if [[ ! "$identity" =~ '^[0-9a-fA-F]{40}$' ]]; then
        echo "Invalid InzoneMenu certificate fingerprint in $profile" >&2
        exit 1
    fi
elif (( universal )); then
    echo "Universal release builds require the InzoneMenu signing profile." >&2
    exit 1
elif [[ -d /Applications/InzoneMenu.app ]] && codesign -dr- /Applications/InzoneMenu.app 2>&1 | grep -q 'certificate leaf = H'; then
    echo "Installed InzoneMenu uses a persistent certificate. Restore $profile before rebuilding." >&2
    exit 1
fi
mkdir -p build
stage=$(mktemp -d)
app="$stage/InzoneMenu.app"
bin="$app/Contents/MacOS/InzoneMenu"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
compile() {
    local obj="$1" out="$2"
    shift 2
    clang -O2 "$@" -c Sources/Receiver.c -o "$obj"
    swiftc -module-cache-path build/cache -O "$@" -import-objc-header Sources/Receiver.h Sources/*.swift "$obj" -framework IOKit -o "$out"
}
if (( universal )); then
    for arch in arm64 x86_64; do
        compile "$stage/$arch.o" "$stage/$arch" -target "$arch-apple-macosx14.0"
    done
    lipo -create "$stage/arm64" "$stage/x86_64" -output "$bin"
else
    compile build/receiver.o "$bin"
fi
cp Info.plist "$app/Contents/"
cp Resources/Arc.icns LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
xattr -cr "$app"
if [[ "$identity" == "-" ]]; then
    echo "No signing profile. Using ad hoc signing for development."
    codesign --force --sign - "$app"
else
    codesign --force --timestamp=none --keychain "$HOME/Library/Keychains/login.keychain-db" --sign "$identity" "$app"
    requirement="identifier \"local.inzone.menu\" and certificate leaf = H\"$identity\""
    codesign --verify --all-architectures --strict -R="$requirement" "$app"
fi
codesign --verify --all-architectures --strict "$app"
echo "$app" > build/staged
echo "Built $app"
