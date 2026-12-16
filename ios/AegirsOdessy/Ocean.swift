import SwiftUI
import SceneKit

struct SeaLife: Codable {
    let Name,Kind,Rank:String
    let CM,Variant:Int
    let Hue,X,Z,Depth:Double
    var Scanned:Bool
    var size:String { CM<100 ? "\(CM) cm" : String(format:"%.1f m",Double(CM)/100) }
}
struct SignalLog:Codable,Identifiable {
    let SourceX,SourceZ,X,Z,Page:Int
    let Habitat,Species,Text:String
    let Options,History:[String]?
    let Solved,Recovered:Bool
    var id:String { "\(SourceX)/\(SourceZ)" }
}
struct Patch:Codable {
    let X,Z,Seed:Int
    let Habitat:String
    let Floor:[Double]
    var Life:[SeaLife]
    let Drive:SignalLog?
    var key:SIMD2<Int> { .init(X,Z) }
    func bottom(_ x:Double,_ z:Double)->Double {
        let u=min(7.999999,max(0,(x-Double(X)*64)/8+4))
        let v=min(7.999999,max(0,(z-Double(Z)*64)/8+4))
        let i=Int(v)*9+Int(u), a=u-Double(Int(u)), b=v-Double(Int(v))
        if a+b<=1 { return Floor[i]*(1-a-b)+Floor[i+1]*a+Floor[i+9]*b }
        return Floor[i+10]*(a+b-1)+Floor[i+1]*(1-b)+Floor[i+9]*(1-a)
    }
}
struct Helm:Codable,Equatable {
    var X=0.0,Z=0.0,Depth=0.0,Yaw=0.0
    var Tracking=false,Completed=false
    var SourceX=0,SourceZ=0
    var key:SIMD2<Int> { .init(Int(floor(X/64+0.5)),Int(floor(Z/64+0.5))) }
}
struct OceanReply:Decodable {
    let Error,Prompt:String
    let Tiles:[Patch]?
    let Pilot:Helm?
    let Log:SignalLog?
}
struct OceanRequest:Encodable {
    var Op:String
    var Directory:String
    var Seed:UInt64
    var Text=""
    var Page:Int?
    var X=0,Z=0,Index=0
    var Pilot=Helm()
}
struct OceanFailure:LocalizedError {
    let errorDescription:String?
}

struct OceanView:View {
    @ObservedObject var sea:OceanScene
    let exit:()->Void
    @Environment(\.scenePhase) private var phase
    @State private var showing=false
    @State private var external=false
    @State private var sonar=false
    var body:some View {
        ZStack {
            Color(red:0.008,green:0.045,blue:0.1).ignoresSafeArea()
            if sea.ready {
                OceanViewport(sea:sea).ignoresSafeArea()
                if let report=sea.report {
                    SurveyConsole(root:report,sea:sea)
                } else {
                    VStack {
                        instruments
                        Spacer()
                        if !sea.bearing.isEmpty {
                            Button {sea.resumeSurvey(tracking:nil)} label:{
                                Text(sea.bearing+"  ×").font(.caption.monospaced()).padding(10)
                            }.foregroundStyle(.mint).background(.black.opacity(0.8),in:Capsule())
                        }
                        if !sea.scanStatus.isEmpty {
                            HStack {
                                Text(sea.scanStatus).monospacedDigit()
                                Button("Cancel"){sea.cancelScan()}.buttonStyle(.bordered)
                            }.padding(.horizontal).background(.black.opacity(0.8),in:Capsule())
                        }
                        if !sea.message.isEmpty {
                            Text(sea.message).font(.subheadline.bold()).padding(10)
                                .background(.black.opacity(0.68),in:RoundedRectangle(cornerRadius:14))
                                .onTapGesture { sea.message="" }
                        }
                        controls
                    }.padding(.horizontal,12)
                }
            }
        }.preferredColorScheme(.dark)
            .onChange(of:phase) { _,v in sea.pause(v != .active || showing || sonar) }
            .sheet(isPresented:$showing,onDismiss:{sea.pause(false)}) { recorder }
            .sheet(isPresented:$sonar,onDismiss:{sea.pause(false)}) { survey }
    }

    private var instruments:some View {
        VStack(spacing:6) {
            HStack {
                Button(action:exit){Image(systemName:"chevron.left").frame(width:44,height:44)}.accessibilityLabel("Save and exit")
                Spacer()
                VStack {
                    Text(sea.zone).font(.headline)
                    Text(sea.telemetry).font(.caption.monospacedDigit())
                }
                Spacer()
                Menu {
                    Button("Nearby life",systemImage:"scope"){sea.pause(true);sonar=true}
                    Button("Level pitch",systemImage:"horizon"){sea.levelPitch()}
                    Button("Reset zoom",systemImage:"viewfinder"){sea.resetZoom()}
                    Button("Save and exit",systemImage:"tray.and.arrow.down",action:exit)
                } label:{Image(systemName:"ellipsis.circle").frame(width:42,height:44)}
            }.background(.black.opacity(0.55),in:Capsule())
            if !sea.direction.isEmpty {
                Button { if sea.log != nil { sea.pause(true);showing=true } else { sea.recover() } } label:{
                    Text(sea.direction).font(.footnote.bold()).padding(9).foregroundStyle(.yellow)
                        .background(.black.opacity(0.66),in:Capsule())
                }
            }
        }.tint(.white)
    }

    private var controls:some View {
        HStack(alignment:.bottom) {
            hold("arrow.down","Reverse",.back)
            Spacer()
            Button {sea.pause(true);sonar=true} label:{
                VStack(spacing:3) {
                    Canvas { c,s in
                        for i in 0..<sea.profile.count {
                            let y=CGFloat(sea.profile[i])*s.height
                            let x=s.width*CGFloat(i)/CGFloat(sea.profile.count)
                            c.fill(Path(CGRect(x:x,y:y,width:3,height:s.height-y)),with:.color(.mint.opacity(0.8)))
                        }
                        c.fill(Path(ellipseIn:CGRect(x:s.width/2-3,y:s.height*0.36,width:6,height:6)),with:.color(.yellow))
                    }.frame(width:66,height:34)
                    Text("Sonar").font(.caption2)
                }.padding(7).background(.black.opacity(0.6),in:RoundedRectangle(cornerRadius:16))
            }
            Spacer()
            hold("arrow.up","Go",.ahead)
        }.tint(.white).padding(.bottom,4)
    }

    private func hold(_ icon:String,_ name:String,_ lever:Lever)->some View {
        VStack(spacing:2) {
            Image(systemName:icon).font(.title3.bold())
            Text(name).font(.caption2)
        }.frame(width:76,height:64)
            .background(.black.opacity(0.62),in:RoundedRectangle(cornerRadius:17))
            .overlay(RoundedRectangle(cornerRadius:17).stroke(.mint.opacity(0.6)))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged{ _ in sea.keys.insert(lever) }.onEnded{ _ in sea.keys.remove(lever) })
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { sea.pulse(lever) }
    }
    private var survey:some View {
        NavigationStack {
            List {
                Section("Contacts within 36 m") {
                    ForEach(sea.contacts,id:\.id) { hit in
                        Button { sea.identify(hit);sonar=false } label:{
                            HStack {
                                Text(hit.title)
                                Spacer()
                                Text("\(hit.size) · \(Int(hit.range)) m away").font(.footnote)
                            }
                        }
                    }
                }
                Section("Pilot tips") {
                    Text("Drag left or right to turn, up or down to pitch. Hold Go or Reverse to move. Release to hover. Choose Level pitch in the menu to fly straight. The view turns with the sub. Pinch to zoom. The yellow dot on sonar is the sub. Green shows the floor across your course.")
                    Text("Fast approaches scatter fish. Face a contact within 15 m and tap to scan. Keep it in view until the beam closes.")
                    Text("Approach a black box within 12 m. Tap its amber signal to recover it. Follow the bearing and scan the rare contact.")
                }
            }.navigationTitle("Sonar").toolbar { Button("Done"){sonar=false} }
        }
    }
    private var recorder:some View {
        NavigationStack {
            ScrollView {
                if let l=sea.log {
                    VStack(alignment:.leading,spacing:18) {
                        Text(l.Solved ? "Sighting verified" : "Signal locked").foregroundStyle(.mint).bold()
                        Text(l.Species).font(.title.bold())
                        Text("\(l.Habitat) · sector \(l.X), \(l.Z)").font(.callout.monospaced())
                        Text(l.Text).font(.title3)
                        if let h=l.History { DisclosureGroup("Earlier fragments") { ForEach(h.indices,id:\.self){Text(h[$0]).padding(.top,6)} } }
                        Toggle("Use the AI narrator",isOn:$external)
                        Text("Off uses local fragments. On sends the selected question, log and fictional sighting to your chosen narrator. One call per choice.").font(.footnote).foregroundStyle(.secondary)
                        if external { NarratorSettings() }
                        if sea.thinking { ProgressView() }
                        if !sea.message.isEmpty {Text(sea.message).foregroundStyle(.yellow)}
                        ForEach(Array((l.Options ?? []).enumerated()),id:\.offset) { i,title in
                            Button(title){sea.reply(i,external)}.buttonStyle(.bordered).disabled(sea.thinking)
                        }
                        if l.Solved { Button("Track the next recorder"){sea.finish();showing=false}.buttonStyle(.borderedProminent) }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding()
                }
            }.navigationTitle("Black box").toolbar{Button("Return"){showing=false}}
        }
    }
}

struct OceanViewport:UIViewRepresentable {
    let sea:OceanScene
    func makeUIView(context:Context)->SCNView { sea.viewport() }
    func updateUIView(_ view:SCNView,context:Context){}
    static func dismantleUIView(_ view:SCNView,coordinator:()) {view.isPlaying=false;view.scene=nil}
}
