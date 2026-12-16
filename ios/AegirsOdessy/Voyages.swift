import Foundation

struct Voyage: Codable, Identifiable {
    let id: UUID
    var name: String
    let seed: UInt64
    var played: Date

    static var root: URL {
        #if targetEnvironment(simulator)
        if let value=ProcessInfo.processInfo.environment["AEGIRS_ODESSY_UI_TEST"],
           let id=UUID(uuidString:value) {
            return URL.temporaryDirectory.appending(path:id.uuidString,directoryHint:.isDirectory)
        }
        #endif
        return URL.applicationSupportDirectory.appending(path: "Voyages",directoryHint:.isDirectory)
    }
    var folder: URL { Self.root.appending(path:id.uuidString,directoryHint:.isDirectory) }
    var manifest: URL { folder.appending(path:"voyage.json") }

    static func list() throws -> [Voyage] {
        let fm=FileManager.default
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let urls=try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        return urls.compactMap { url -> Voyage? in
            guard let id=UUID(uuidString:url.lastPathComponent) else { return nil }
            let file=url.appending(path:"voyage.json")
            guard fm.fileExists(atPath:file.path) else { return nil }
            // An unreadable manifest must not hide the other voyages.
            guard let voyage=try? JSONDecoder().decode(Self.self,from:Data(contentsOf:file)),
                  voyage.id==id else { return nil }
            return voyage
        }.sorted { $0.played > $1.played }
    }

    func write() throws {
        try JSONEncoder().encode(self).write(to:manifest,options:.atomic)
    }

    func remove() throws {
        // Only a save with its own matching manifest may be deleted.
        let current=try JSONDecoder().decode(Self.self,from:Data(contentsOf:manifest))
        guard id==current.id else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.removeItem(at:folder)
    }
}

actor OceanStore {
    let voyage: Voyage
    init(_ voyage: Voyage) { self.voyage=voyage }

    func send(_ op:String,_ pos:SIMD2<Int> = .zero,_ index:Int = 0,_ pilot:Helm = Helm()) async throws -> OceanReply {
        var request=OceanRequest(Op:op,Directory:voyage.folder.path,Seed:voyage.seed,X:pos.x,Z:pos.y,Index:index,Pilot:pilot)
        if op=="reply" {
            request.Op="prompt"
            let context=try call(request)
            request.Op="reply"
            request.Page=context.Log?.Page
            request.Text=try await Narrator.respond(to:context.Prompt)
        }
        return try call(request)
    }

    private func call(_ request:OceanRequest) throws -> OceanReply {
        let data=try JSONEncoder().encode(request)
        let arg=strdup(String(decoding:data,as:UTF8.self))
        defer { free(arg) }
        guard let ptr=NornicOcean(arg) else { throw CocoaError(.fileReadUnknown) }
        defer { NornicFreeString(ptr) }
        let r=try JSONDecoder().decode(OceanReply.self,from:Data(String(cString:ptr).utf8))
        guard r.Error.isEmpty else {throw OceanFailure(errorDescription:r.Error)}
        return r
    }
}
