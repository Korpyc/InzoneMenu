#!/bin/zsh
set -eu
cd "${0:A:h:h}"
plutil -lint Info.plist local.inzone.menu.plist
./build.sh
swiftc -module-cache-path build/cache Sources/Route.swift Tests/main.swift -o build/test
build/test
./Tests/power.sh
./Tests/status.sh
