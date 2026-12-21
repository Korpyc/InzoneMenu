import AppKit
import CryptoKit

struct Release: Decodable {
    struct Asset: Decodable { let name: String, size: Int }
    let tag_name: String, draft: Bool, prerelease: Bool, assets: [Asset]
    let body: String?
    var version: String { String(tag_name.dropFirst()) }
    var filename: String { "InzoneMenu-\(version)-universal.dmg" }
    static let endpoint = URL(string:"https://api.github.com/repos/Korpyc/InzoneMenu/releases/latest")!
    #if UPDATE_TESTS
    static let testKey = Curve25519.Signing.PrivateKey()
    static let publicKey = testKey.publicKey.rawRepresentation.base64EncodedString()
    #else
    static let publicKey = "EVkw54s3HQJAa44PoX2mt9pXpJvntYA/gwg1uq9btwY="
    #endif
    enum Failure: Error { case invalid, network, install }

    static func parts(_ version: String) throws -> [Int] {
        let fields = version.components(separatedBy:".")
        guard (2...3).contains(fields.count) else { throw Failure.invalid }
        let numbers = try fields.map { field -> Int in
            guard let n = Int(field), n >= 0, String(n) == field else { throw Failure.invalid }
            return n
        }
        return numbers.count == 2 ? numbers + [0] : numbers
    }

    func available(after current: String) throws -> Bool {
        guard !draft, !prerelease, tag_name.first == "v" else { return false }
        guard try Self.parts(current).lexicographicallyPrecedes(Self.parts(version)) else { return false }
        guard size != nil, signature != nil else { throw Failure.invalid }
        return true
    }

    var size: Int? { assets.first { $0.name == filename && (1...32_000_000).contains($0.size) }?.size }
    var signature: Data? {
        let prefix = "<!-- InzoneMenu-Ed25519: "
        for line in (body ?? "").components(separatedBy:.newlines) where line.hasPrefix(prefix) && line.hasSuffix(" -->") {
            if let bytes = Data(base64Encoded:String(line.dropFirst(prefix.count).dropLast(4))), bytes.count == 64 { return bytes }
        }
        return nil
    }

    func verify(_ image: Data) throws {
        guard image.count == size, let signature, let raw = Data(base64Encoded:Self.publicKey),
              try Curve25519.Signing.PublicKey(rawRepresentation:raw).isValidSignature(signature,for:image)
        else { throw Failure.invalid }
    }

    static func fetch(_ url: URL, limit: Int) async throws -> Data {
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(from:url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https",
              response.expectedContentLength <= limit else { throw Failure.network }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw Failure.invalid }
            data.append(byte)
        }
        return data
    }

    func download() async throws -> Data {
        _ = try Self.parts(version)
        guard let size, let url = URL(string:"https://github.com/Korpyc/InzoneMenu/releases/download/v\(version)/\(filename)") else { throw Failure.invalid }
        let image = try await Self.fetch(url,limit:size)
        try verify(image)
        return image
    }

    private func run(_ path: String, _ arguments: [String]) throws {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath:path)
        tool.arguments = arguments
        tool.standardOutput = FileHandle.nullDevice
        tool.standardInput = FileHandle.nullDevice
        try tool.run()
        tool.waitUntilExit()
        guard tool.terminationStatus == 0 else { throw Failure.install }
    }

    // Prepare on the destination volume. The running app stays intact until the atomic swap.
    func stage(_ image: Data, in directory: URL) throws -> URL {
        try verify(image)
        let fm = FileManager.default
        let dmg = directory.appendingPathComponent(filename)
        let mount = directory.appendingPathComponent("volume")
        try image.write(to:dmg,options:.withoutOverwriting)
        try fm.createDirectory(at:mount,withIntermediateDirectories:false)
        try run("/usr/bin/hdiutil",["attach","-readonly","-nobrowse","-noautoopen","-mountpoint",mount.path,dmg.path])
        defer { try? run("/usr/bin/hdiutil",["detach",mount.path]) }
        let app = directory.appendingPathComponent("InzoneMenu.app")
        let source = mount.appendingPathComponent("InzoneMenu.app")
        guard try source.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == false else { throw Failure.invalid }
        try fm.copyItem(at:source,to:app)
        try run("/usr/bin/codesign",["--verify","--strict","--all-architectures",app.path])
        let plist = try Data(contentsOf:app.appendingPathComponent("Contents/Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from:plist,format:nil) as? [String:Any],
              info["CFBundleIdentifier"] as? String == "local.inzone.menu",
              info["CFBundleExecutable"] as? String == "InzoneMenu",
              info["CFBundleShortVersionString"] as? String == version else { throw Failure.invalid }
        return app
    }

    static func swap(_ app: URL, _ target: URL) throws {
        guard renamex_np(app.path,target.path,UInt32(RENAME_SWAP)) == 0 else { throw Failure.install }
    }

    func install(_ image: Data, target: URL) throws {
        let fm = FileManager.default
        let dir = try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:target,create:true)
        defer { try? fm.removeItem(at:dir) }
        let app = try stage(image,in:dir)
        try Self.swap(app,target)
        // Wait for the old menu process to exit before asking Launch Services to reopen it.
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath:"/bin/sh")
        helper.arguments = ["-c", """
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            exec /usr/bin/open "$2"
            ""","reopen",String(getpid()),target.path]
        do { try helper.run() }
        catch { try Self.swap(app,target); throw error }
    }
}

@MainActor final class Updates {
    enum State {
        case idle, checking, current, failed, offered(Release), downloadFailed, downloading, ready(Release,Data), installing, installFailed
    }
    private(set) var state = State.idle { didSet { changed?() } }
    var getMetadata: () async throws -> Data = { try await Release.fetch(Release.endpoint,limit:1_000_000) }
    var getImage: (Release) async throws -> Data = { try await $0.download() }
    var changed: (() -> Void)?
    private var timer: Timer?
    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.0"
    var automatic: Bool {
        get { !UserDefaults.standard.bool(forKey:"disableUpdateChecks") }
        set { UserDefaults.standard.set(!newValue,forKey:"disableUpdateChecks"); schedule() }
    }

    func schedule() {
        timer?.invalidate()
        guard automatic, Bundle.main.bundleIdentifier == "local.inzone.menu" else { return }
        let last = UserDefaults.standard.object(forKey:"lastUpdateCheck") as? Date ?? .distantPast
        let delay = min(86400,max(5,86400 + last.timeIntervalSinceNow))
        timer = Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        timer?.tolerance = min(600,delay/10)
    }

    private func check() {
        switch state {
        case .checking,.downloading,.ready,.installing,.installFailed: return
        default: break
        }
        state = .checking
        Task {
            do {
                let data = try await getMetadata()
                let release = try JSONDecoder().decode(Release.self,from:data)
                state = try release.available(after:version) ? .offered(release) : .current
            } catch { state = .failed }
            if Bundle.main.bundleIdentifier == "local.inzone.menu" {
                UserDefaults.standard.set(Date(),forKey:"lastUpdateCheck")
            }
            schedule()
        }
    }

    var showInMenu: Bool {
        switch state {
        case .offered,.downloading,.ready,.installing,.installFailed,.downloadFailed: return true
        default: return false
        }
    }
    var busy: Bool {
        switch state {
        case .checking,.downloading,.installing: return true
        default: return false
        }
    }

    func title(_ language: Language) -> String {
        let t = language.text
        switch state {
        case .checking: return t("Checking…","Перевірка…")
        case .offered(let release): return t("Download ","Завантажити ") + release.version
        case .downloadFailed: return t("Download failed · Check again","Збій завантаження · Перевірити знову")
        case .downloading: return t("Downloading…","Завантаження…")
        case .ready: return t("Install and Restart","Встановити й перезапустити")
        case .installing: return t("Installing…","Встановлення…")
        case .installFailed: return t("Open Releases…","Відкрити релізи…")
        default: return t("Check for Updates","Перевірити оновлення")
        }
    }

    func detail(_ language: Language) -> String {
        let t = language.text
        switch state {
        case .current: return t("Up to date","Актуальна версія")
        case .failed: return t("Couldn’t check for updates","Не вдалося перевірити оновлення")
        case .ready(let release,_): return release.version + t(" ready"," готова")
        case .installFailed: return t("Install manually","Встановіть вручну")
        default: return "InzoneMenu " + version
        }
    }

    // Bind each click to the action displayed when the menu opened.
    func action() -> () -> Void {
        switch state {
        case .offered(let release):
            return { [weak self] in
                guard let self, case .offered(let current) = state, current.version == release.version else { return }
                state = .downloading
                Task {
                    do { self.state = .ready(release,try await self.getImage(release)) }
                    catch { self.state = .downloadFailed }
                }
            }
        case .ready(let release,let image):
            return { [weak self] in
                guard let self, case .ready = state else { return }
                state = .installing
                let target = Bundle.main.bundleURL
                Task {
                    do {
                        try await Task.detached { try release.install(image,target:target) }.value
                        self.state = .idle
                        NSApp.terminate(nil)
                    } catch { self.state = .installFailed }
                }
            }
        case .installFailed:
            return { NSWorkspace.shared.open(URL(string:"https://github.com/Korpyc/InzoneMenu/releases/latest")!) }
        default: return { [weak self] in self?.check() }
        }
    }
}
