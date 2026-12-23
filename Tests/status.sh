#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build/iconcheck
sed '/^if CommandLine.arguments/,$d' Sources/main.swift > build/iconcheck/main.swift
cat >> build/iconcheck/main.swift <<'SWIFT'
let app = NSApplication.shared
let menu = MenuApp()
let button = menu.status.button!
let suite = "InzoneMenu.tests." + UUID().uuidString
menu.defaults = UserDefaults(suiteName:suite)!
defer { menu.defaults.removePersistentDomain(forName:suite) }
precondition(Language.system.resolved(["uk-UA","en-US"]) == .uk)
precondition(Language.system.resolved(["de-DE","en-US"]) == .en)
precondition(Language.system.resolved(["fr"]) == .en)
final class TestLogin: LoginControl {
    var enabled = true
    var needsApproval = false
    func setEnabled(_ flag: Bool) throws { enabled = flag }
}
var outputs = [AudioDevice(uid:"first",name:"Test screen"),
               AudioDevice(uid:"second",name:"Test screen"),
               AudioDevice(uid:"sony",name:game),AudioDevice(uid:"voice",name:chat)]
menu.outputList = { outputs }
menu.inputList = { [] }
let loginControl = TestLogin()
menu.settings = SettingsPanel(menu,login:loginControl)
menu.settings.update()
func descendants(_ view:NSView) -> [NSView] {
    [view] + view.subviews.flatMap(descendants)
}
let panel = app.windows.first { $0.title.hasPrefix("InzoneMenu —") }!
let views = descendants(panel.contentView!)
let pickers = views.compactMap { $0 as? NSPopUpButton }
let picker = pickers.first { $0.identifier == nil }!
let inputPicker = pickers.first { $0.identifier?.rawValue == "returnInput" }!
let outputPicker = pickers.first { $0.identifier?.rawValue == "returnOutput" }!
precondition(menu.returnMode == .auto)
precondition(outputPicker.itemArray.filter { !$0.isSeparatorItem }.count == 4)
func chooseOutput(_ title: String) {
    outputPicker.selectItem(withTitle:title)
    precondition(outputPicker.sendAction(outputPicker.action,to:outputPicker.target))
}
chooseOutput("Test screen (2)")
let pinned = ReturnMode.device(uid:"second",name:"Test screen")
precondition(menu.returnMode == pinned)
outputs.removeAll()
menu.settings.updateOutputs()
precondition(outputPicker.title.contains("Test screen") && menu.returnMode == pinned)
outputs = [AudioDevice(uid:"second",name:"Renamed display")]
menu.settings.updateOutputs()
precondition(outputPicker.title == "Renamed display")
outputPicker.selectItem(at:1)
precondition(outputPicker.sendAction(outputPicker.action,to:outputPicker.target))
precondition(menu.returnMode == .system)
outputPicker.selectItem(at:0)
precondition(outputPicker.sendAction(outputPicker.action,to:outputPicker.target))
precondition(menu.returnMode == .auto)
print("Output picker: duplicate names, reconnect, missing device, manual mode and Auto passed")
let checks = views.compactMap { $0 as? NSButton }.filter { !($0 is NSPopUpButton) }
var scans = 0
menu.detectReceiver = { scans += 1; return -1 }
for (choice, expected, label, login) in [(2,"Налаштування…","Помилка USB","Запускати при вході в систему"), (1,"Settings…","USB error","Open at login")] {
    menu.info.issue = .usb
    picker.selectItem(at:choice)
    precondition(picker.sendAction(picker.action,to:picker.target))
    panel.contentView!.layoutSubtreeIfNeeded()
    menu.menuNeedsUpdate(menu.menu)
    precondition(menu.menu.item(withTitle:expected) != nil)
    precondition(views.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains(label) })
    precondition(menu.menu.item(withTitle:label) == nil)
    precondition(checks.contains { $0.title == login })
    let licenseTitle = choice == 2 ? "Ліцензія…" : "License…"
    let legalButton = checks.first { $0.title == licenseTitle }!
    precondition(panel.contentView!.bounds.contains(legalButton.convert(legalButton.bounds,to:panel.contentView!)))
    let refreshTitle = choice == 2 ? "Оновити" : "Refresh"
    precondition(menu.menu.item(withTitle:refreshTitle) == nil)
    let refresh = checks.first { $0.title == refreshTitle }!
    let content = panel.contentView!
    precondition(content.bounds.contains(refresh.convert(refresh.bounds, to:content)))
    let caption = views.compactMap { $0 as? NSTextField }.first {
        $0.stringValue.contains(choice == 2 ? "заряд навушників" : "battery status")
    }!
    let frame = caption.convert(caption.bounds, to:content)
    precondition(!caption.isHiddenOrHasHiddenAncestor && !frame.isEmpty && content.bounds.contains(frame))
    precondition(!frame.intersects(refresh.convert(refresh.bounds, to:content)))
    let required = caption.cell!.cellSize(forBounds:NSRect(x:0,y:0,width:frame.width,height:1000))
    precondition(frame.height >= required.height)
    print(caption.stringValue, frame, required)
    let previous = scans
    refresh.performClick(nil)
    precondition(scans == previous + 1 && menu.info.issue == nil && menu.pollTimer == nil)
    precondition(UserDefaults(suiteName:suite)!.string(forKey:"language") == Language.allCases[choice].rawValue)
    print(panel.title, picker.title, checks.map { $0.title })
}
menu.info = Headset(battery:70,firmware:"1.2.80",present:true)
menu.settings.updateDetails()
precondition(views.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("Firmware 1.2.80") })
let startup = checks.first { $0.title == "Open at login" }!
precondition(startup.state == .on)
startup.performClick(nil)
precondition(!loginControl.enabled && startup.state == .off)
startup.performClick(nil)
precondition(loginControl.enabled && startup.state == .on)
precondition(menu.enabled)
print("Login checkbox, language persistence and localized errors passed")
let routing = checks.first { $0.title.hasPrefix("Automatically switch audio") }!
let micRouting = checks.first { $0.title.hasPrefix("Automatically switch microphone") }!
precondition(micRouting.state == .on)
let localMic = AudioDevice(uid:"local-mic",name:"Built-in microphone",builtIn:true)
let usbMic = AudioDevice(uid:"usb-mic",name:"USB Microphone")
let chatMic = AudioDevice(uid:"sony-input",name:chat)
var selectedMic = usbMic
var inputs = [localMic,usbMic,chatMic]
var inputWrites = 0
menu.selectedInput = { selectedMic }
menu.inputList = { inputs }
menu.switchInput = { from,to in
    precondition(from == selectedMic && inputs.contains(to))
    inputWrites += 1
    selectedMic = to
    return true
}
routing.performClick(nil)
precondition(!menu.enabled && !outputPicker.isEnabled && menu.switchMicrophone)
menu.routeInput(true)
precondition(selectedMic == chatMic && menu.defaults.string(forKey:"previousInputUID") == usbMic.uid)
menu.routeInput(false)
precondition(selectedMic == chatMic)
menu.routeInput(false)
precondition(selectedMic == usbMic && menu.defaults.string(forKey:"previousInputUID") == nil)
menu.routeInput(true)
inputs = [localMic,chatMic]
menu.routeInput(false)
menu.routeInput(false)
precondition(selectedMic == localMic)
inputs = [localMic,usbMic,chatMic]
menu.routeInput(true)
selectedMic = usbMic
menu.inputRouter = Router(headsetName:chat)
menu.routeInput(true)
menu.routeInput(false)
menu.routeInput(false)
precondition(selectedMic == usbMic && inputWrites == 5)
inputs = [usbMic,localMic]
menu.routeInput(true)
inputs.append(chatMic)
menu.routeInput(true)
precondition(selectedMic == chatMic)
menu.inputRouter = Router(headsetName:chat)
menu.routeInput(false)
menu.routeInput(false)
precondition(selectedMic == usbMic && inputWrites == 7)
precondition(menu.inputReturnMode == .auto && inputPicker.isEnabled)
func chooseMic(_ title: String) {
    menu.settings.updateOutputs()
    precondition(inputPicker.itemTitles.contains(title) && !inputPicker.itemTitles.contains(chat))
    inputPicker.selectItem(withTitle:title)
    precondition(inputPicker.sendAction(inputPicker.action,to:inputPicker.target))
    precondition(menu.returnMode == .auto && !outputPicker.isEnabled)
}
inputs.append(AudioDevice(uid:"aaa",name:usbMic.name))
chooseMic("USB Microphone (2)")
let fixedMic = ReturnMode.device(uid:usbMic.uid,name:usbMic.name)
precondition(menu.inputReturnMode == fixedMic)
inputs = [localMic,chatMic,AudioDevice(uid:usbMic.uid,name:"Studio")]
menu.settings.updateOutputs()
precondition(inputPicker.title == "Studio")
selectedMic = localMic
menu.routeInput(true)
menu.inputRouter = Router(headsetName:chat)
menu.routeInput(false)
menu.routeInput(false)
precondition(selectedMic.name == "Studio")
selectedMic = localMic
menu.routeInput(true)
inputs = [localMic,chatMic]
menu.settings.updateOutputs()
precondition(inputPicker.title.contains("unavailable") && menu.inputReturnMode == fixedMic)
menu.routeInput(false)
menu.routeInput(false)
precondition(selectedMic == localMic)
inputs.append(usbMic)
menu.routeInput(true)
selectedMic = localMic
menu.routeInput(false)
menu.routeInput(false)
precondition(selectedMic == localMic && menu.inputReturnMode == fixedMic)
chooseMic("System default")
menu.routeInput(true)
menu.routeInput(false)
menu.routeInput(false)
precondition(selectedMic == chatMic && menu.inputReturnMode == .system)
chooseMic("Auto · Previous device")
precondition(menu.inputReturnMode == .auto)
selectedMic = usbMic
let previousWrites = inputWrites
micRouting.performClick(nil)
precondition(!menu.switchMicrophone && !inputPicker.isEnabled)
menu.routeInput(true)
precondition(selectedMic == usbMic && inputWrites == previousWrites)
print("Fallback microphone picker, duplicate names, rename, unavailable, manual and system passed")
print("Independent microphone routing, manual override, delayed input, fallback and restart passed")
routing.performClick(nil)
precondition(menu.enabled)
menu.info.issue = nil
precondition(LoginItem.action(enabled:true,status:.enabled) == nil)
precondition(LoginItem.action(enabled:false,status:.enabled) == .unregister)
precondition(LoginItem.action(enabled:true,status:.requiresApproval) == .openSettings)
precondition(LoginItem.action(enabled:false,status:.requiresApproval) == nil)
precondition(LoginItem.action(enabled:true,status:.notRegistered) == .register)
precondition(LoginItem.action(enabled:true,status:.notFound) == .register)
precondition(LoginItem.action(enabled:false,status:.notRegistered) == nil)
precondition(LoginItem.action(enabled:false,status:.notFound) == nil)
print("Native login registration, approval, unregister and unchanged state passed")
for (battery, charging) in [(nil,false),(70,false),(70,true),(10,true),(10,false),(11,false),(0,false),(nil,false)] as [(Int?,Bool)] {
    menu.info.battery = battery
    menu.info.charging = charging
    menu.render()
    menu.menuNeedsUpdate(menu.menu)
    let volumes = menu.menu.items.filter { !$0.isHidden }.compactMap { $0.view as? VolumeView }
    precondition(volumes.count == (battery == nil ? 0 : 1))
    let mixes = menu.menu.items.filter { !$0.isHidden }.compactMap { $0.view as? BalanceView }
    precondition(mixes.count == (battery == nil ? 0 : 1))
    let header = menu.menu.items.first!.view as! StatusView
    let fields = descendants(header).compactMap { $0 as? NSTextField }
    precondition(fields.contains { $0.stringValue == (battery == nil ? "Disconnected" : "Connected") })
    precondition(fields.contains { $0.stringValue == "Current audio output" })
    let images = descendants(header).compactMap { $0 as? NSImageView }
    precondition(images.allSatisfy { $0.isHidden || $0.image != nil })
    header.update(menu.info,output:game,language:.uk)
    precondition(fields.contains { $0.stringValue == "INZONE Game" })
    precondition(fields.contains { $0.stringValue == (battery == nil ? "Не підключено" : "Підключено") })
    let actions = menu.menu.items.filter { $0.submenu == nil }.compactMap { $0.action }.map(NSStringFromSelector)
    precondition(Set(actions) == Set(["showSettings", "quit"]), String(describing:actions))
    let timers = menu.menu.items.filter { !$0.isHidden }.compactMap { $0.submenu }.flatMap { $0.items }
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
menu.enabled = false
// Open disconnected. No second menuNeedsUpdate call is allowed in this test.
menu.info = Headset()
menu.menuNeedsUpdate(menu.menu)
menu.menuWillOpen(menu.menu)
let liveHeader = menu.statusView!
let liveVolume = menu.volumeView!
let liveBalance = menu.balanceView!
let liveFields = descendants(liveHeader).compactMap { $0 as? NSTextField }
let liveTimer = menu.menu.items.first { $0.submenu != nil }!
func checkLive(_ connected: Bool) {
    precondition(menu.menuOpen && menu.statusView === liveHeader)
    precondition(liveFields.contains { $0.stringValue == (connected ? "Connected" : "Disconnected") })
    precondition(liveVolume.enclosingMenuItem?.isHidden == !connected)
    precondition(liveBalance.enclosingMenuItem?.isHidden == !connected)
    precondition(liveTimer.isHidden == !connected)
}
checkLive(false)
menu.apply(Headset(battery:70,minutes:15,balance:40,volume:11,present:true))
checkLive(true)
precondition(liveTimer.submenu?.items.first(where: { $0.state == .on })?.tag == 15)
precondition(liveVolume.slider.integerValue == 11 && liveBalance.slider.integerValue == 40)
menu.apply(Headset(present:true))
checkLive(true)
menu.apply(Headset(present:true))
checkLive(false)
menu.apply(Headset(battery:60,minutes:30,balance:60,volume:12,present:true))
checkLive(true)
precondition(liveFields.contains { $0.stringValue == "60%" })
precondition(liveTimer.submenu?.items.first(where: { $0.state == .on })?.tag == 30)
precondition(liveVolume.slider.integerValue == 12 && liveBalance.slider.integerValue == 60)
menu.menuDidClose(menu.menu)
print("Open menu: connect, missed poll, disconnect and reconnect passed")
menu.receiverPresent = true
menu.info = Headset(battery:70,present:true)
var level = 27
var writes = [Int]()
var position = 40
var ops = [BalanceRequest]()
menu.readHeadset = { _,_,_,mix,volume in
    ops.append(mix)
    if let volume { level = volume.target(level:level,muted:false).level; writes.append(level) }
    if case let .set(n) = mix { position = n }
    return Headset(battery:70,balance:mix == .skip ? nil : position,volume:mix == .skip && volume == nil ? nil : level,present:true)
}
func settle() {
    menu.worker.sync {}
    RunLoop.main.run(until:Date().addingTimeInterval(0.05))
}
menu.menuNeedsUpdate(menu.menu)
menu.menuWillOpen(menu.menu)
settle()
let volumeView = menu.volumeView!
let volumeSlider = volumeView.slider
precondition(volumeSlider.integerValue == 27 && writes.isEmpty)
precondition(descendants(volumeView).compactMap { $0 as? NSTextField }.contains { $0.stringValue == "90%" })
level = 26
let view = menu.balanceView!
let slider = view.slider
precondition(ops == [.read] && slider.isEnabled && slider.integerValue == 40)
position = 60
menu.poll()
settle()
precondition(volumeSlider.integerValue == 26 && writes.isEmpty)
precondition(slider.integerValue == 60 && ops == [.read,.read])
slider.integerValue = 30
precondition(slider.sendAction(slider.action,to:slider.target))
settle()
precondition(position == 30 && ops.last == .set(30))
let double = NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,eventNumber:1,clickCount:2,pressure:1)!
slider.mouseDown(with:double)
settle()
precondition(position == 50 && ops.last == .set(50))
precondition(descendants(view).compactMap { $0 as? NSTextField }.contains { $0.stringValue == "Center" })
view.update(nil)
slider.mouseDown(with:double)
precondition(!slider.isEnabled && ops.count == 4)
menu.changeVolume(-1)
menu.changeVolume(31)
precondition(menu.request == nil && writes.isEmpty)
volumeSlider.doubleValue = 15.2
precondition(volumeSlider.sendAction(volumeSlider.action,to:volumeSlider.target))
settle()
precondition(writes == [15] && position == 50 && volumeSlider.integerValue == 15)
volumeView.update(nil)
precondition(!volumeSlider.isEnabled)
volumeView.update(31)
precondition(!volumeSlider.isEnabled)
volumeView.update(0)
precondition(volumeSlider.isEnabled && volumeSlider.integerValue == 0)
volumeView.update(30)
precondition(volumeSlider.integerValue == 30 && writes == [15])
print("Volume visibility, read-only refresh, step rounding, bounds and independent balance passed")
menu.menuDidClose(menu.menu)
menu.poll()
settle()
precondition(ops == [.read,.read,.set(30),.set(50),.skip,.skip])
menu.menuNeedsUpdate(menu.menu)
precondition(menu.volumeView?.slider.integerValue == 15 && menu.balanceView?.slider.integerValue == 50)
precondition(!menu.handleVolumeKey(1,down:true,output:"Monitor"))
precondition(!menu.handleVolumeKey(16,down:true,output:game))
precondition(menu.handleVolumeKey(1,down:false,output:game))
precondition(writes == [15])
let nativeLevel = VolumeIndicator(13,muted:false)
precondition(nativeLevel.level == 13 && nativeLevel.icon == 3)
precondition(VolumeIndicator(13,muted:true) == VolumeIndicator(0,muted:false))
precondition(VolumeIndicator(30,muted:false).level == 30)
print("System volume indicator level, mute and range passed")
var press = VolumePress()
precondition(press.accept(key:1,down:true,repeating:false,time:0))
precondition(!press.accept(key:1,down:true,repeating:true,time:0.1))
precondition(press.accept(key:1,down:true,repeating:true,time:0.3))
precondition(!press.accept(key:1,down:true,repeating:true,time:0.31))
precondition(press.accept(key:7,down:true,repeating:false,time:0))
precondition(!press.accept(key:7,down:true,repeating:true,time:0.5))
precondition(!press.accept(key:1,down:false,repeating:false,time:6))
precondition(press.accept(key:1,down:true,repeating:false,time:6.1))
precondition(!press.accept(key:1,down:true,repeating:false,time:6.11))
level = 10
precondition(menu.handleVolumeKey(1,down:true,output:game))
settle()
precondition(level == 9)
precondition(menu.handleVolumeKey(0,down:true,output:chat))
settle()
precondition(level == 10)
precondition(VolumeRequest.keys(delta:0,toggle:true).target(level:12,muted:false).muted)
menu.poll()
let interrupted = menu.request!
let baseline = writes.count
for _ in 0..<6 { precondition(menu.handleVolumeKey(1,down:true,output:game)) }
precondition(interrupted.isCancelled)
settle()
settle()
precondition(level == 4 && writes.count == baseline + 2)
precondition(menu.info.battery == 70 && menu.info.balance == 50)
var ack = Headset()
ack.receiveVolume([0,11,255])
precondition(ack.volume == 11 && ack.volumeByte == 255)
ack.receiveVolume([0,31,255])
precondition(ack.volume == 11)
print("Repeat timing, interrupted background polling, six steps in two writes and volume ACK passed")
menu.keysEnabled = false
precondition(!menu.handleVolumeKey(1,down:true,output:game))
menu.stopPolling()
print("Cached controls, volume key routing and relative hardware steps passed")
print("Game/Chat menu visibility, read-only sync, slider, double click, missing values and closed-menu idle passed")

let features = menu.features
precondition(features.next(menu:false,settings:false) == .model)
features.values = [.model:[0],.mic:[1,255,255],.ambient:[2,20,255,0],.sidetone:[5,255],.cycle:[1,1,1],.startup:[3],.led:[0]]
precondition(features.h9 && features.micMuted == true)
precondition(Feature.ambient.modified([2,20,255,0],index:1,value:7) == [2,7,255,0])
precondition(Feature.ambient.modified([0,20,255,0],index:3,value:1) == nil)
precondition(Feature.ambient.modified([2,20,255,0],index:2,value:1) == nil)
precondition(Feature.mic.modified([1,255,255],index:0,value:0) == nil)
precondition(Feature.sidetone.modified([5,255],index:0,value:4) == [4,255])
precondition(!Feature.sidetone.valid([11,0]) && !Feature.cycle.valid([0,1,0]))
for key in features.values.keys { features.lastRead[key] = .distantPast }
precondition(features.next(menu:false,settings:false) == .mic)
features.lastRead[.mic] = Date()
precondition(features.next(menu:false,settings:false) == nil)
button.imagePosition = .imageLeading
menu.render()
let dot = button.subviews.compactMap { $0 as? MicrophoneDot }.first!
precondition(dot.isHidden && button.toolTip!.contains("Microphone muted"))
let mutedTitle = button.attributedTitle.string
features.values[.mic] = [0,255,255]
menu.render()
RunLoop.main.run(until:Date().addingTimeInterval(0.1))
let badgeFrame = button.convert(dot.dotRect,from:dot)
print("Mic geometry",button.bounds,badgeFrame,button.cell!.titleRect(forBounds:button.bounds))
precondition(!dot.isHidden && button.toolTip!.contains("Microphone on"))
precondition(button.attributedTitle.string == mutedTitle && dot.hitTest(.zero) == nil)
precondition(dot.bounds.contains(dot.dotRect) && dot.dotRect.width == 6)
precondition(button.bounds.contains(badgeFrame) && abs(badgeFrame.midY - button.bounds.midY - (button.isFlipped ? 5 : -5)) < 1 && badgeFrame.maxX < button.cell!.titleRect(forBounds:button.bounds).minX)
let linkedInfo = menu.info
menu.info = Headset()
menu.render()
precondition(dot.isHidden)
menu.info = linkedInfo
features.values[.mic] = nil
menu.render()
precondition(dot.isHidden && !button.toolTip!.contains("Microphone"))
print("Menu bar microphone on, muted, unknown, disconnected and stable title passed")
menu.menuNeedsUpdate(menu.menu)
let noiseEntry = menu.menu.items.first { $0.submenu?.items.count == 3 }!
precondition(!noiseEntry.isHidden && noiseEntry.submenu!.items[2].state == .on)
precondition(noiseEntry.title.contains("Ambient"))
features.prioritizeNoise = true
features.lastRead[.mic] = .distantPast
precondition(features.next(menu:true,settings:false) == .ambient)
features.prioritizeNoise = false
menu.menuOpen = true
features.values[.ambient] = [1,20,255,0]
menu.render()
precondition(noiseEntry.title.contains("ANC") && noiseEntry.submenu!.items.map { $0.state } == [.off,.on,.off])
menu.menu(menu.menu,willHighlight:noiseEntry)
menu.poll()
settle()
precondition(ops.last == .skip && menu.request == nil)
menu.menuDidClose(menu.menu)
menu.stopPolling()
features.values = [.model:[0],.mic:[1,255,255],.ambient:[2,20,255,0],.sidetone:[5,255],.cycle:[1,1,1],.startup:[3],.led:[0]]
print("Noise priority, live status and focused submenu polling passed")
let tabs = views.compactMap { $0 as? NSSegmentedControl }.first { $0.segmentCount == 2 }!
let pane = views.compactMap { $0 as? HeadsetPane }.first!
tabs.selectedSegment = 1
precondition(tabs.sendAction(tabs.action,to:tabs.target))
panel.contentView!.layoutSubtreeIfNeeded()
precondition(!pane.isHidden && panel.contentView!.bounds.contains(pane.frame))
let modes = pane.subviews.compactMap { $0 as? NSSegmentedControl }.first!
precondition(modes.selectedSegment == 2 && modes.isEnabled)
let headsetPickers = pane.subviews.compactMap { $0 as? NSPopUpButton }
precondition(headsetPickers.count == 2)
for index in [0,1,2,3,0,2] {
    features.values[.cycle] = Feature.cycles[index]
    features.values[.startup] = [UInt8(index)]
    for pick in headsetPickers { pick.itemArray.forEach { $0.state = .on } }
    menu.settings.updateDetails()
    for pick in headsetPickers {
        precondition(pick.indexOfSelectedItem == index)
        precondition(pick.itemArray.filter { $0.state == .on } == [pick.itemArray[index]])
        pick.itemArray.forEach { $0.state = .on }
        NotificationCenter.default.post(name:NSPopUpButton.willPopUpNotification,object:pick)
        precondition(pick.itemArray.filter { $0.state == .on } == [pick.itemArray[index]])
    }
}
print("NC/AMB and startup each show exactly one checkmark after repeated selection and reopening")
let alertBox = checks.first { $0.title.hasPrefix("Low battery alerts") }!
let notificationSettings = checks.first { $0.title == "Notification Settings…" }!
menu.defaults.set(true,forKey:"batteryAlertsPending")
menu.settings.updateDetails()
menu.settings.updateDetails()
precondition(alertBox.state == .on && !notificationSettings.isHidden && pane.bounds.contains(notificationSettings.frame))
menu.defaults.set(false,forKey:"batteryAlertsPending")
menu.defaults.set(true,forKey:"batteryAlerts")
menu.settings.updateDetails()
precondition(alertBox.state == .on && notificationSettings.isHidden)
menu.defaults.set(false,forKey:"batteryAlerts")
menu.settings.updateDetails()
precondition(alertBox.state == .off && notificationSettings.isHidden)
print("Pending, authorized and disabled alert controls passed")
let now = Date()
features.lastRead[.ambient] = now
precondition(features.base(.ambient,now:now) == [2,20,255,0])
precondition(features.base(.ambient,now:now.addingTimeInterval(1)) == nil)
features.active = FeatureChange(feature:.ambient,index:1,value:12)
for n in 1...10 { features.enqueue(FeatureChange(feature:.ambient,index:1,value:n)) }
features.enqueue(FeatureChange(feature:.ambient,index:3,value:1))
menu.settings.updateDetails()
let liveSliders = pane.subviews.compactMap { $0 as? VolumeSlider }
precondition(liveSliders.count == 2 && liveSliders.allSatisfy { $0.isContinuous && $0.isEnabled })
precondition(modes.isEnabled && features.pending.count == 2)
precondition(features.display(.ambient) == [2,10,255,1])
features.complete(.ambient,result:FeatureResult(data:[2,12,255,0],sent:true),now:now)
precondition(features.token == nil && features.base(.ambient,now:now) == [2,12,255,0])
precondition(features.next(menu:true,settings:true,now:now) != .ambient)
features.active = features.pending.removeFirst()
features.complete(.ambient,result:FeatureResult(data:[2,10,255,0],sent:true),now:now)
features.active = features.pending.removeFirst()
features.complete(.ambient,result:FeatureResult(data:[2,10,255,1],sent:true),now:now)
precondition(features.next(menu:false,settings:false,now:now.addingTimeInterval(1)) == .ambient)
features.complete(.ambient,result:FeatureResult(data:[2,20,255,0]))
precondition(features.failed == .ambient && features.display(.ambient) == [2,20,255,0])
features.enqueue(FeatureChange(feature:.ambient,index:0,value:1))
features.active = features.pending.removeFirst()
features.complete(.ambient,result:FeatureResult(data:[1,20,255,0],sent:true))
precondition(features.failed == nil && features.checks.count == 1)
features.complete(.ambient,result:FeatureResult(data:[1,20,255,0]))
precondition(features.failed == nil && features.checks.isEmpty)
features.values[.ambient] = [2,20,255,0]
print("Live sliders, coalescing, nonblocking verification, stale cache and rollback passed")
let oldToken = Progress(totalUnitCount:1)
features.token = oldToken
features.pending.append(FeatureChange(feature:.ambient,index:0,value:1))
precondition(features.display(.ambient)?.first == 1 && features.values[.ambient]?.first == 2)
menu.stopPolling()
precondition(oldToken.isCancelled && features.pending.isEmpty && features.values.isEmpty)
features.values = [.model:[1],.mic:[0,255,255]]
menu.settings.updateDetails()
menu.menuNeedsUpdate(menu.menu)
precondition(modes.isHidden && !features.supports(.ambient) && features.supports(.sidetone))
precondition(menu.menu.items.first { $0.submenu?.items.count == 3 }!.isHidden)
var lastAlert = 0
for (percent,expected) in [(40,0),(20,20),(19,20),(10,10),(11,10),(4,5),(5,5),(70,0)] {
    lastAlert = BatteryThreshold.next(percent,charging:false,last:lastAlert)
    precondition(lastAlert == expected)
}
precondition(BatteryThreshold.next(5,charging:true,last:5) == 0)
print("Headset settings, H9/H7 menus, cancellation, reserved bytes and battery thresholds passed")

SWIFT
swiftc -module-cache-path build/cache -import-objc-header Sources/Receiver.h Sources/Audio.swift Sources/Route.swift Sources/USBWatcher.swift Sources/Language.swift Sources/Settings.swift Sources/StatusView.swift Sources/BalanceView.swift Sources/VolumeView.swift Sources/VolumeKeys.swift Sources/HeadsetFeatures.swift Sources/HeadsetPane.swift Sources/Updates.swift build/iconcheck/main.swift build/receiver.o -framework IOKit -o build/iconcheck/test
build/iconcheck/test
