#!/bin/zsh
set -eu
cd "${0:A:h:h}"
plutil -lint Info.plist
./build.sh
app=$(cat build/staged)
for notice in LICENSE THIRD_PARTY_NOTICES.md; do
    cmp "$notice" "$app/Contents/Resources/$notice"
done
swiftc -module-cache-path build/cache Sources/Route.swift Tests/main.swift -o build/test
build/test
swiftc -D UPDATE_TESTS -module-cache-path build/cache Sources/Updates.swift Sources/Language.swift Tests/UpdateTests.swift -o build/update-test
build/update-test
./Tests/power.sh
./Tests/status.sh
