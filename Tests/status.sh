#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build/iconcheck
sed '/^if CommandLine.arguments/,$d' Sources/main.swift > build/iconcheck/main.swift
cat >> build/iconcheck/main.swift <<'SWIFT'
let app = NSApplication.shared
let menu = MenuApp()
let button = menu.status.button!
for (battery, charging) in [(nil,false),(70,false),(70,true),(10,true),(10,false),(11,false),(0,false),(nil,false)] as [(Int?,Bool)] {
    menu.info.battery = battery
    menu.info.charging = charging
    menu.render()
    menu.menuNeedsUpdate(menu.menu)
    let actions = menu.menu.items.filter { $0.submenu == nil }.compactMap { $0.action }.map(NSStringFromSelector)
    precondition(Set(actions) == Set(["toggle", "refresh", "quit"]), String(describing:actions))
    let timers = menu.menu.items.compactMap { $0.submenu }.flatMap { $0.items }
    precondition(timers.map { $0.tag } == (battery == nil ? [] : [0,1,2,5,15,30,60,180]))
    let title = button.attributedTitle
    precondition(button.image != nil && button.isEnabled)
    precondition(abs(button.alphaValue - (battery == nil ? 0.45 : 1)) < 0.001)
    precondition(title.containsAttachments == charging)
    if let battery {
        precondition(title.string.hasPrefix(" \(battery)%"))
        let color = title.attribute(.foregroundColor,at:1,effectiveRange:nil) as? NSColor
        precondition((color == .systemRed) == (battery <= 10))
    } else { precondition(title.length == 0) }
    print(title.string,button.alphaValue,charging)
}
SWIFT
swiftc -module-cache-path build/cache -import-objc-header Sources/Receiver.h Sources/Audio.swift Sources/Route.swift Sources/USBWatcher.swift build/iconcheck/main.swift build/receiver.o -framework IOKit -o build/iconcheck/test
build/iconcheck/test
