import Foundation

let game = "INZONE H9 / INZONE H7 - Game"
let chat = "INZONE H9 / INZONE H7 - Chat"

struct AudioDevice: Equatable {
    let uid: String
    let name: String
    var builtIn = false
    var canReturn: Bool { !uid.isEmpty && name != game && name != chat }
}

enum ReturnMode: Equatable, Codable {
    case auto
    case system
    case device(uid: String, name: String)

    func destination(previous: String?, outputs: [AudioDevice]) -> AudioDevice? {
        guard self != .system else { return nil }
        let choices = outputs.filter(\.canReturn)
        if case let .device(uid, _) = self, let selected = choices.first(where: { $0.uid == uid }) {
            return selected
        }
        return choices.first { $0.uid == previous } ?? choices.first { $0.builtIn }
    }
}

struct Router {
    private let headsetName: String
    init(headsetName: String = game) { self.headsetName = headsetName }
    var linked: Bool?
    var misses = 0
    var previous: String?
    private var pendingSource: String?
    private var attempts = 0
    var settled: Bool { attempts == 0 }
    var pollInterval: Double { linked == false ? 1.5 : 0.55 }

    // A good packet after a single miss must clear the disconnect counter.
    func needsUpdate(_ live: Bool) -> Bool {
        linked != live || !settled || misses == 1
    }

    // Only a link transition can initiate routing. Retry a transient device
    // change briefly, and never follow a user to a different source on retry.
    mutating func update(_ live: Bool, enabled: Bool, mode: ReturnMode,
                         current: () -> AudioDevice?, available: () -> [AudioDevice],
                         change: (AudioDevice, AudioDevice) -> Bool) {
        misses = live ? 0 : min(2, misses + 1)
        guard live || misses == 2 else { return }
        if live != linked {
            linked = live
            attempts = 4
            pendingSource = nil
        }
        guard attempts > 0 else { return }
        guard enabled, live || mode != .system else { finish(); return }
        attempts -= 1
        guard let source = current() else { return }
        if let pendingSource, pendingSource != source.uid { finish(); return }
        pendingSource = source.uid
        if live {
            guard source.canReturn else { finish(); return }
            guard let headset = available().first(where: { $0.name == headsetName }) else { return }
            if change(source, headset) {
                previous = source.uid
                finish()
            }
        } else {
            guard source.name == headsetName else { finish(); return }
            guard let target = mode.destination(previous: previous, outputs: available()) else { return }
            if change(source, target) { finish() }
        }
    }

    private mutating func finish() {
        attempts = 0
        pendingSource = nil
    }
}
