#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build/power
sed '/^if CommandLine.arguments/,$d' Sources/main.swift > build/power/main.swift
cat >> build/power/main.swift <<'SWIFT'
let app = NSApplication.shared
let menu = MenuApp()
let suite = "InzoneMenu.power." + UUID().uuidString
menu.defaults = UserDefaults(suiteName:suite)!
defer { menu.defaults.removePersistentDomain(forName:suite) }
menu.enabled = false
menu.switchMicrophone = false
let center = NSWorkspace.shared.notificationCenter
var attached = false
var checks = 0
var reads = 0
func waitFor(_ seconds: Double) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    menu.worker.sync {}
}
func waitForPollCompletion() {
    let deadline = Date().addingTimeInterval(2)
    while menu.request != nil && Date() < deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.01))
    }
    precondition(menu.request == nil)
}
func idle() {
    precondition(menu.pollTimer == nil && menu.request == nil)
}
menu.detectReceiver = { checks += 1; return attached ? 1 : -1 }
menu.readHeadset = { _,_,_,_,_ in
    reads += 1
    Thread.sleep(forTimeInterval:0.04)
    return Headset(issue:.usb, present:true)
}
menu.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
precondition(menu.watcher != nil)
waitFor(1.7)
idle()
precondition(reads == 0)
print("IOKit registered, real Sony port status:",sonyPresent(), "simulated absent reads:",reads)
attached = true
menu.checkReceiver()
waitForPollCompletion()
precondition(reads == 1 && menu.pollTimer?.isValid == true)
center.post(name:NSWorkspace.willSleepNotification,object:nil)
let before = checks
menu.checkReceiver()
menu.refresh()
waitFor(1.7)
idle()
precondition(reads == 1 && checks == before)
print("No reads or discovery during simulated sleep")
center.post(name:NSWorkspace.didWakeNotification,object:nil)
waitForPollCompletion()
precondition(reads == 2 && menu.pollTimer?.isValid == true)
menu.poll()
let stale = menu.request!
attached = false
menu.checkReceiver()
waitFor(0.2)
idle()
precondition(stale.isCancelled && menu.info.issue == nil)
attached = true
menu.checkReceiver()
let pending = menu.request!
center.post(name:NSWorkspace.willSleepNotification,object:nil)
waitFor(0.2)
idle()
precondition(pending.isCancelled && menu.info.issue == nil)
attached = false
center.post(name:NSWorkspace.didWakeNotification,object:nil)
idle()
print("Wake, removal, reconnection, stale results and wake without receiver passed")
let live = Headset(battery:70,volume:12,present:true)
let off = Headset(present:true)
menu.apply(live)
let button = menu.status.button!
button.toolTip = "idle"
for _ in 0..<100 { menu.apply(live) }
precondition(button.toolTip == "idle" && menu.router.pollInterval == 0.55)
menu.apply(off)
menu.apply(live)
menu.apply(off)
precondition(menu.info.battery == 70 && menu.inputRouter.linked == true)
menu.apply(off)
precondition(menu.info.battery == nil && menu.inputRouter.linked == false && button.toolTip != "idle")
button.toolTip = "idle"
for _ in 0..<100 { menu.apply(off) }
precondition(button.toolTip == "idle" && menu.router.pollInterval == 1.5)
print("Unchanged idle status skips redraws, polling intervals and disconnect debounce passed")
SWIFT
swiftc -module-cache-path build/cache -import-objc-header Sources/Receiver.h Sources/Audio.swift Sources/Route.swift Sources/USBWatcher.swift Sources/Language.swift Sources/Settings.swift Sources/StatusView.swift Sources/BalanceView.swift Sources/VolumeView.swift Sources/VolumeKeys.swift Sources/HeadsetFeatures.swift Sources/HeadsetPane.swift Sources/Updates.swift build/power/main.swift build/receiver.o -framework IOKit -o build/power/test
build/power/test
