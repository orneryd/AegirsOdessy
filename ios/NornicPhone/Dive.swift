import SwiftUI

struct Reef: Decodable {
    struct Life: Decodable {
        let Name, Kind, Rank: String
        let CM: Int
        let Scanned: Bool
        var measure: String { CM < 100 ? "\(CM) cm" : String(format: "%.2f m", Double(CM)/100) }
        var color: Color { Rank == "Legendary" ? .yellow : Rank == "Rare" ? .pink : .mint }
    }
    struct Point: Decodable {
        let X,Y,Z,Shoal: Int
        let Site,Species: String
        let Planned: Bool
        let Life: [Life]?
    }
    let Points: [Point]
    let Neighbors: [Int]
    let At, Seen, Remaining: Int
    var here: Point { Points[At] }
    var recorded: [Life] { Points.flatMap { $0.Life ?? [] }.filter(\.Scanned) }
    var count: Int { Set(recorded.map(\.Name)).count }
    func bearing(_ n: Int) -> String {
        let p = Points[n]
        if p.X != here.X { return p.X > here.X ? "East" : "West" }
        return p.Z > here.Z ? "South" : "North"
    }
}

private struct DiveReply: Decodable {
    let Name, ID, Error: String
    let Frame: Reef?
}

private func command(_ key: String, _ op: String, _ slot: Int, _ index: Int) throws -> DiveReply {
    let defaults = UserDefaults.standard
    let pair = defaults.stringArray(forKey:key) ?? ["",""]
    guard pair.count == 2, (op == "create") == pair[0].isEmpty else { throw CocoaError(.fileReadUnknown) }
    let args = ([op]+pair).map { $0.withCString { strdup($0) } }
    defer { args.forEach { free($0) } }
    guard let ptr = NornicDive(args[0],args[1],args[2],Int32(slot),Int32(index)) else { throw CocoaError(.fileReadUnknown) }
    defer { NornicFreeString(ptr) }
    let response = try JSONDecoder().decode(DiveReply.self, from: Data(String(cString:ptr).utf8))
    if op == "create", !response.ID.isEmpty { defaults.set([response.Name,response.ID],forKey:key) }
    if op == "delete", response.Error.isEmpty { defaults.removeObject(forKey:key) }
    return response
}

struct DiveView: View {
    @State private var reef: Reef?
    @State private var busy = false
    @State private var planning = false
    @State private var saved = false
    @State private var guide = false
    @State private var confirm = ""
    @State private var status = ""
    @State private var selected: Int?
    @State private var origin: Int?
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let key = "dive." + (UserDefaults.standard.string(forKey:"store-suite") ?? "")

    var body: some View {
        ZStack {
            Color(red:0.015,green:0.055,blue:0.105).ignoresSafeArea()
            if let r = reef {
                VStack(spacing:8) {
                    HStack {
                        VStack(alignment:.leading) {
                            Text(r.here.Site).font(.title2.bold())
                            Text("Sector \(r.At+1) · \(r.Seen)/25 charted").font(.caption)
                        }
                        Spacer()
                        Button { guide = true } label: {
                            Label("\(r.count) species", systemImage:"book")
                        }.buttonStyle(.bordered).tint(.mint)
                    }.padding(.horizontal)
                    DiveWindow(reef:r, origin:origin, reduce:reduce, selected:selected) { i in
                        run("scan",r.At,i)
                    }.id(r.At).disabled(busy)
                    if let i = selected, let contact = r.here.Life?[i] {
                        Text("\(contact.Name) · \(contact.Rank) · \(contact.measure)")
                            .foregroundStyle(contact.color).font(.subheadline.bold())
                    } else {
                        Text("Tap a highlighted fish or plant to scan").font(.subheadline)
                    }
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.yellow).padding(.horizontal) }
                    helm(r)
                }
            } else if busy { ProgressView() }
            else {
                VStack(spacing:20) {
                    Image(systemName:"water.waves").font(.system(size:65)).foregroundStyle(.mint)
                    Text("Reef expedition").font(.largeTitle.bold())
                    Text("Pilot a sub between 25 sites. Tap life to identify it and collect rare sightings. Your route and field guide stay in a separate database on this phone.")
                    if !status.isEmpty { Text(status).foregroundStyle(.yellow) }
                    Button(saved ? "Resume dive" : "Create reef…") {
                        if saved { run("resume") } else { confirm = "create" }
                    }.buttonStyle(.borderedProminent)
                }.multilineTextAlignment(.center).padding(28)
            }
        }
        .preferredColorScheme(.dark)
        .navigationTitle("Deep survey").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if saved {
                Menu {
                    Button("Delete reef…",systemImage:"trash",role:.destructive) { confirm = "delete" }
                } label: { Image(systemName:"ellipsis.circle") }.disabled(busy || planning)
            }
        }
        .onAppear {
            saved = UserDefaults.standard.stringArray(forKey:key) != nil
            if saved && reef == nil && !busy { run("resume") }
        }
        .sheet(isPresented:$guide) { if let reef { fieldGuide(reef) } }
        .alert(dialogTitle, isPresented:Binding(get:{ !confirm.isEmpty },set:{ if !$0 { confirm = "" } }),presenting:confirm) { op in
            Button(op == "delete" ? "Delete" : op == "create" ? "Create" : "Plan",role:op == "delete" ? .destructive : nil) { run(op) }
            Button("Cancel",role:.cancel) {}
        } message: { op in
            Text(op == "delete" ? "Permanently remove this reef and all its sightings." :
                    op == "create" ? "Create a persistent demo database on this iPhone? You can delete it from the ••• menu." :
                    "Send site, depth and wildlife history once to your configured chat model, which may be remote. Up to four new sites will use its choices.")
        }
    }

    private var dialogTitle: String {
        switch confirm {
        case "delete": "Delete this expedition?"
        case "create": "Create a reef?"
        default: "Ask Heimdall to plan?"
        }
    }

    private func helm(_ r: Reef) -> some View {
        VStack(spacing:8) {
            HStack {
                Label("Pilot to",systemImage:"location.north.fill").font(.headline)
                Spacer()
                if r.Seen == 25 { Text("Chart complete").foregroundStyle(.mint) }
                else if r.Remaining > 0 { Text("Heimdall · \(r.Remaining) queued").foregroundStyle(.mint) }
                else if planning { ProgressView("Planning…") }
                else {
                    Button("Plan next \(min(4,25-r.Seen))…",systemImage:"sparkles") { confirm = "plan" }
                        .disabled(busy)
                }
            }.font(.subheadline).tint(.mint)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
                ForEach(r.Neighbors,id:\.self) { n in
                    let p = r.Points[n]
                    Button { run("move",n) } label: {
                        VStack(alignment:.leading,spacing:3) {
                            HStack {
                                Text(r.bearing(n)).bold()
                                Spacer()
                                if p.Life != nil { Image(systemName:"checkmark").accessibilityLabel("Visited") }
                                Text("\(-p.Y)m")
                            }
                            Text(p.Site).foregroundStyle(.white)
                        }.font(.footnote).frame(minHeight:44)
                    }.buttonStyle(.bordered).tint(.mint).disabled(busy)
                }
            }
        }.padding(.horizontal).padding(.bottom,4)
    }

    private func fieldGuide(_ r: Reef) -> some View {
        NavigationStack {
            List {
                Section {
                    Text("\(r.count) distinct species · \(r.recorded.count) sightings")
                    Text("Find 3 rare populations and 1 legendary population. Checks mark visited sectors. Sonar shows the seabed under your east–west track.").font(.footnote)
                }
                ForEach(r.Points.indices,id:\.self) { i in
                    let p = r.Points[i]
                    if let life = p.Life {
                        Section("\(i+1) · \(p.Site) · \(-p.Y)m\(p.Planned ? " · Heimdall" : "")") {
                            ForEach(life.indices,id:\.self) { j in
                                let l = life[j]
                                if l.Scanned { Text("\(l.Name) · \(l.Rank) · \(l.measure)").foregroundStyle(l.color) }
                                else { Text("Unidentified · \(l.measure)").foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }.navigationTitle("Field guide").toolbar { Button("Done") { guide = false } }
        }
    }

    private func run(_ op:String,_ slot:Int = 0,_ index:Int = 0) {
        guard !busy, op != "plan" || !planning else { return }
        if op == "plan" { planning = true } else { busy = true }
        status = ""
        let owner = key
        Task {
            defer {
                if op == "plan" { planning = false } else { busy = false }
                saved = UserDefaults.standard.stringArray(forKey:owner) != nil
            }
            do {
                let result = try await Task.detached { try command(owner,op,slot,index) }.value
                guard result.Error.isEmpty else { status = result.Error; return }
                if op == "plan" {
                    if !busy { run("resume") }
                    return
                }
                if op == "move" { origin = reef?.At }
                if op == "scan", let life = result.Frame?.here.Life?[index] {
                    if !life.Scanned { return }
                    if reef?.recorded.contains(where: { $0.Name == life.Name }) == false {
                        status = "New species saved to field guide"
                    }
                    selected = index
                } else if op != "resume" { selected = nil }
                reef = result.Frame
            } catch { status = error.localizedDescription }
        }
    }
}
