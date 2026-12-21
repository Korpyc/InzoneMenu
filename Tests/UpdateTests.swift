import Foundation

@main struct UpdateTests {
    @MainActor static func main() async throws {
        let image = try CommandLine.arguments.dropFirst().first.map { try Data(contentsOf:URL(fileURLWithPath:$0)) } ?? Data("test".utf8)
        let signature = try Release.testKey.signature(for:image).base64EncodedString()
        let metadata = Data("""
        {"tag_name":"v1.3","draft":false,"prerelease":false,"assets":[{"name":"InzoneMenu-1.3-universal.dmg","size":\(image.count)}],"body":"<!-- InzoneMenu-Ed25519: \(signature) -->"}
        """.utf8)
        let r = try JSONDecoder().decode(Release.self,from:metadata)
        let results = try ["1.2.99","1.3","1.3.0","1.10"].map { try r.available(after:$0) }
        precondition(results == [true,false,false,false])
        for value in ["1.2-rc","../2","1.02","1.3.0.0","1.-2"] {
            precondition((try? Release.parts(value)) == nil)
        }
        try r.verify(image)
        var modified = image
        modified[0] ^= 1
        precondition((try? r.verify(modified)) == nil)

        let u = Updates()
        var events = [String]()
        u.getMetadata = { metadata }
        u.getImage = { _ in events.append("download"); return image }
        u.installImage = { release, data in
            try release.verify(data)
            events.append("install")
        }
        u.finishUpdate = { events.append("restart") }
        u.action()()
        while u.busy { await Task.yield() }
        precondition(events.isEmpty && u.title(.uk) == "Оновити до 1.3 й перезапустити")
        precondition(u.title(.en) == "Update to 1.3 and Restart")
        let update = u.action()
        update()
        update()
        while u.busy { await Task.yield() }
        update()
        precondition(events == ["download","install","restart"])

        events.removeAll()
        u.getImage = { _ in throw Release.Failure.invalid }
        u.action()()
        while u.busy { await Task.yield() }
        u.action()()
        while u.busy { await Task.yield() }
        guard case .downloadFailed = u.state, events.isEmpty else { fatalError() }
        u.getImage = { _ in image }
        u.installImage = { _,_ in throw Release.Failure.install }
        u.action()()
        while u.busy { await Task.yield() }
        u.action()()
        while u.busy { await Task.yield() }
        guard case .installFailed = u.state, events.isEmpty else { fatalError() }
        print("Version checks, tamper rejection, one-click update, duplicate clicks and failures passed")
        if CommandLine.arguments.count > 1 {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at:dir,withIntermediateDirectories:false)
            defer { try? fm.removeItem(at:dir) }
            let staged = try r.stage(image,in:dir)
            let target = dir.appendingPathComponent("old.app")
            try fm.createDirectory(at:target,withIntermediateDirectories:false)
            try Release.swap(staged,target)
            precondition(fm.isExecutableFile(atPath:target.appendingPathComponent("Contents/MacOS/InzoneMenu").path))
            print("Verified DMG, app identity, code signature and atomic replacement in temporary directory")
        }
    }
}
