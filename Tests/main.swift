let all = [msi,mac,game]
var r = Router()
func step(_ live: Bool, _ current: String, _ available: [String] = all, _ enabled: Bool = true) -> String? {
    r.update(live,current:current,available:available,enabled:enabled)
}
assert(step(true,msi) == game)
assert(r.pollInterval == 0.55)
assert(step(false,game) == nil)
assert(step(true,game) == nil)
assert(step(false,game) == nil)
assert(step(false,game) == msi)
assert(r.pollInterval == 1.5)
assert(step(false,game) == nil)
assert(step(true,mac) == game)
assert(step(false,game) == nil)
assert(step(false,game,[mac,game]) == mac)
for other in ["WH-1000XM6","INZONE H9 / INZONE H7 - Chat"] {
    assert(step(true,other) == nil)
    assert(step(true,msi) == nil)
    for _ in 1...5 { assert(step(false,other) == nil) }
}
assert(step(true,msi,all,false) == nil)
assert(step(true,mac) == nil)
print("Routing checks passed")
