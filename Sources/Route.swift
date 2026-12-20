let msi = "MAG 341C OLED"
let game = "INZONE H9 / INZONE H7 - Game"
let mac = "MacBook Pro Speakers"
struct Router {
    var linked: Bool?
    var misses = 0
    var pollInterval: Double { linked == false ? 1.5 : 0.55 }
    mutating func update(_ live: Bool, current: String, available: [String], enabled: Bool) -> String? {
        misses = live ? 0 : min(2, misses+1)
        guard live || misses == 2, linked != live, !current.isEmpty else { return nil }
        if live && !available.contains(game) { return nil }
        linked = live
        guard enabled else { return nil }
        if live && [msi,mac].contains(current) { return game }
        if !live && current == game { return [msi,mac].first(where: available.contains) }
        return nil
    }
}
