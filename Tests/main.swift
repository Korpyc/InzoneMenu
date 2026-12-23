import Foundation

let monitor = AudioDevice(uid:"screen",name:"External display")
let twin = AudioDevice(uid:"other",name:monitor.name)
let builtIn = AudioDevice(uid:"local",name:"Haut-parleurs",builtIn:true)
let bluetooth = AudioDevice(uid:"bt",name:"WH-1000XM6")
let headset = AudioDevice(uid:"sony",name:game)
let voice = AudioDevice(uid:"chat",name:chat)
let all = [headset,voice,monitor,twin,builtIn,bluetooth]
var router = Router()
var mode = ReturnMode.auto
var writes = 0
func step(_ live:Bool, _ current:AudioDevice?, _ devices:[AudioDevice] = all,
          enabled:Bool = true, success:Bool = true) -> AudioDevice? {
    var target: AudioDevice?
    router.update(live,enabled:enabled,mode:mode,current:{current},available:{devices}) { from,to in
        precondition(from == current && devices.contains(to))
        writes += 1
        target = to
        return success
    }
    return target
}
func connect(_ from:AudioDevice = monitor) {
    router = Router()
    precondition(step(true,from) == headset)
    precondition(router.previous == from.uid && router.pollInterval == 0.55)
}
func disconnect(_ current:AudioDevice = headset, _ devices:[AudioDevice] = all) -> AudioDevice? {
    precondition(step(false,current,devices) == nil)
    let result = step(false,current,devices)
    precondition(router.pollInterval == 1.5)
    return result
}

for device in [monitor,twin,builtIn,bluetooth] {
    connect(device)
    assert(step(false,headset) == nil)
    assert(step(true,headset) == nil)
    assert(disconnect() == device)
    assert(step(false,headset) == nil)
}
connect()
assert(disconnect(bluetooth) == nil)
connect()
assert(disconnect(headset,[voice,headset,builtIn]) == builtIn)
connect()
assert(disconnect(headset,[]) == nil)
assert(step(false,nil,[]) == nil)
assert(step(false,headset,[headset,monitor]) == monitor)
connect()
assert(disconnect(headset,[headset,voice,bluetooth]) == nil)
mode = .device(uid:twin.uid,name:twin.name)
connect()
assert(disconnect() == twin)
connect()
assert(disconnect(headset,[headset,monitor,builtIn]) == monitor)
connect()
assert(disconnect(headset,[headset,builtIn]) == builtIn)
connect()
assert(step(false,headset) == nil)
assert(step(false,headset,success:false) == twin)
assert(step(false,headset,[headset,monitor]) == monitor)
connect()
assert(step(false,headset) == nil)
assert(step(false,headset,success:false) == twin)
assert(step(false,bluetooth) == nil)
assert(step(false,headset) == nil)
mode = .system
connect()
assert(disconnect() == nil)
router = Router()
assert(step(true,monitor,enabled:false) == nil)
assert(step(true,monitor) == nil)
router = Router()
assert(step(true,voice) == nil)
router = Router()
assert(step(true,monitor,[monitor]) == nil)
assert(step(true,monitor) == headset)
mode = .auto
router = Router()
router.previous = twin.uid
assert(step(true,headset) == nil)
assert(disconnect() == twin)
router = Router()
let before = writes
for _ in 0..<8 { _ = step(true,monitor,success:false) }
assert(writes-before == 4)
print("Routing passed: Auto, fixed UID, system, manual override, missing devices, retries, restart")
