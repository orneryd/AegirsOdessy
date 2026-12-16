import Foundation
import simd

struct SurveyLock {
    enum State { case locking, lost, complete }
    let id:String
    private(set) var progress:Float = 0
    private(set) var state = State.locking
    mutating func tick(_ dt:Float, range:Float, visible:Bool) -> State {
        guard state == .locking else { return state }
        guard range <= 15, visible else { state = .lost; return state }
        progress = min(1,progress + dt / 2)
        if progress == 1 { state = .complete }
        return state
    }
}

struct Startle {
    private(set) var offset = SIMD3<Float>.zero
    private var destination = SIMD3<Float>.zero
    private var remaining:Float = 0

    mutating func move(_ relative:SIMD3<Float>, velocity:SIMD3<Float>, dt:Float) {
        let away = relative + offset
        let distance = simd_length(away)
        if remaining <= 0, distance < 12, simd_length_squared(velocity)>16,
           simd_dot(away,velocity)>0 {
            destination = simd_normalize(away) * 11
            remaining = 1.4
        }
        remaining -= dt
        let escaping = remaining > 0
        offset += ((escaping ? destination : .zero) - offset) * (1-exp(-(escaping ? 3 : 0.8)*dt))
    }
}

struct SurveyRecord:Identifiable {
    let id:String
    let life:SeaLife
    let habitat:String
    let position:SIMD3<Double>
    let live:Bool

    // Field guide for the game's fictional variants. Location and measurements
    // come from the saved specimen or its current simulated position.
    var traits:(food:String,habit:String,note:String) {
        switch life.Name.split(separator:" ").last {
        case "wrasse": return ("Crustaceans","Schooling","Darts between crevices to pick prey from the reef.")
        case "tang": return ("Algae","Schooling","Grazes in short passes over sunlit rock.")
        case "lanternfish": return ("Plankton","Schooling","Light spots signal through the dark to nearby shoals.")
        case "shark" where life.Name.hasSuffix("reef shark"): return ("Fish","Patrol","Circles the edge of a shoal before closing in.")
        case "shark": return ("Fish","Patrol","Searches the dim slopes below the schools.")
        case "skate": return ("Crustaceans","Gliding","Sweeps low over sediment in search of hidden prey.")
        case "manta": return ("Plankton","Gliding","Funnels suspended food between its head fins.")
        case "turtle": return ("Algae","Gliding","Long paddle strokes carry it between grazing sites.")
        case "jelly": return ("Plankton","Drifting","Pulses its bell to carry food toward its arms.")
        case "siphonophore": return ("Fish","Drifting","A chain of connected bodies trails a curtain of tentacles.")
        case "squid": return ("Crustaceans","Jet propulsion","A translucent mantle hides its outline in open water.")
        case "oarfish": return ("Plankton","Gliding","A rippling dorsal fin propels its ribbon-like body.")
        case "whale": return ("Plankton","Gliding","Follows dense patches of food across the water column.")
        case "kelp": return ("Sunlight","Anchored","A holdfast anchors its blades in the current.")
        default: return ("Plankton","Anchored","Draws water through pores along its tubes.")
        }
    }
    var links:[String] {
        ["Habitat · "+habitat, "Energy · "+traits.food, "Behavior · "+traits.habit,
         "Group · "+life.Kind, "Rarity · "+life.Rank]
    }
    func nearby(_ records:[SurveyRecord],link:String?,query:String)->[SurveyRecord] {
        records.filter { other in
            other.id != id && (link.map{other.links.contains($0)} ?? other.matches(query))
        }
    }
    func distanceSquared(_ p:Helm)->Double {
        simd_distance_squared(position,SIMD3(p.X,-p.Depth,p.Z))
    }
    func matches(_ query:String) -> Bool {
        query.isEmpty || (links + [life.Name,traits.note]).contains { $0.localizedCaseInsensitiveContains(query) }
    }
    func hint(_ p:Helm) -> String {
        let x=position.x-p.X,z=position.z-p.Z
        let degrees=(Int((atan2(x,-z)*180 / Double.pi).rounded())+360)%360
        return "\(live ? "Live":"Near") \(degrees)° · \(Int(hypot(x,z))) m · ↓ \(Int(-position.y)) m"
    }
}

import SwiftUI
import SceneKit

final class SurveyBeam:SCNNode {
    private let cone=SCNNode(geometry:SCNCone(topRadius:0,bottomRadius:1,height:1))

    override init(){
        super.init()
        let spot=SCNLight()
        spot.type = .spot
        spot.color=UIColor.systemMint
        spot.intensity=1400
        spot.attenuationEndDistance=17
        light=spot
        let m=SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents=UIColor.systemMint.withAlphaComponent(0.09)
        m.blendMode = .add
        m.writesToDepthBuffer=false
        cone.geometry?.firstMaterial=m
        cone.eulerAngles.x = .pi/2
        addChildNode(cone)
    }
    required init?(coder:NSCoder){nil}

    func focus(from rig:SCNNode,to animal:SCNNode,range:Float,progress:Float){
        if parent==nil {rig.addChildNode(self)}
        let slope=0.24-0.20*progress
        let angle=CGFloat(atan(slope)*360 / Float.pi)
        light?.spotOuterAngle=angle
        light?.spotInnerAngle=angle*0.65
        cone.simdPosition.z = -range/2
        cone.simdScale=SIMD3(range*slope,range,range*slope)
        if range>0.001 { look(at:animal.worldPosition) }
    }
}

private struct SpecimenView:UIViewRepresentable {
    let life:SeaLife
    func makeUIView(context:Context)->SCNView {
        let v=SCNView()
        let scene=SCNScene()
        let model=AegirsOdessyAssets.animal(life)
        let bounds=model.boundingSphere
        model.position=SCNVector3(-bounds.center.x,-bounds.center.y,-bounds.center.z)
        scene.rootNode.addChildNode(model)
        let lens=SCNNode()
        lens.camera=SCNCamera()
        lens.camera?.zNear=0.01
        lens.camera?.fieldOfView=42
        let distance=max(0.5,bounds.radius)*3.2
        lens.position=SCNVector3(0,distance*0.2,distance)
        lens.look(at:SCNVector3Zero)
        scene.rootNode.addChildNode(lens)
        v.scene=scene
        v.backgroundColor = .clear
        v.pointOfView=lens
        v.autoenablesDefaultLighting=true
        v.allowsCameraControl=true
        v.defaultCameraController.target=SCNVector3Zero
        v.isPlaying=true
        return v
    }
    func updateUIView(_ view:SCNView,context:Context){}
}

struct SurveyConsole:View {
    let root:SurveyRecord
    let sea:OceanScene
    @State private var history=[SurveyRecord]()
    @State private var search=""
    @State private var link:String?
    @State private var lines=0
    @FocusState private var editing:Bool
    private var entry:SurveyRecord {history.last ?? root}

    var body:some View {
        GeometryReader { proxy in
            let wide=proxy.size.width>proxy.size.height && proxy.size.width>540
            let layout=wide ? AnyLayout(HStackLayout(spacing:0)):AnyLayout(VStackLayout(spacing:0))
            layout {
                ZStack(alignment:.bottom) {
                    RadialGradient(colors:[.teal.opacity(0.46),.black],center:.center,startRadius:0,endRadius:320)
                    SpecimenView(life:entry.life).id(entry.id)
                    Text("DRAG TO ROTATE").font(.caption2.monospaced()).padding(6).allowsHitTesting(false)
                }.frame(width:wide ? proxy.size.width*0.42:nil,height:wide ? nil:proxy.size.height*0.34)
                terminal
            }
        }
        .safeAreaInset(edge:.top) {
            HStack {
                if !history.isEmpty {
                    Button("Back",systemImage:"chevron.left"){history.removeLast();reset()}
                }
                Spacer()
                Text("Ⅱ  DIVE PAUSED").font(.caption.monospaced().bold())
                Spacer()
                Button("Resume"){sea.resumeSurvey(tracking:nil)}.buttonStyle(.bordered)
            }.padding(.horizontal)
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.mint).tint(.mint)
    }

    private func reset(){search="";link=nil;editing=false}

    private var terminal:some View {
        VStack(alignment:.leading,spacing:6){
            HStack {
                Text(entry.life.Name).font(.headline.monospaced()).foregroundStyle(.white)
                Spacer()
                if entry.id != root.id {
                    Button("Track"){sea.resumeSurvey(tracking:entry)}.buttonStyle(.borderedProminent)
                }
            }
            Text((entry.life.Scanned ? "SCANNED":"PREDICTED")+" · "+entry.hint(sea.surveyPilot))
                .font(.caption.monospaced()).foregroundStyle(.cyan)
            HStack {
                Image(systemName:"magnifyingglass")
                TextField("Search nearby life or facts",text:$search).focused($editing)
                    .autocorrectionDisabled().submitLabel(.search)
                    .onChange(of:search){_,v in if !v.isEmpty {link=nil}}
                if editing || !search.isEmpty || link != nil {
                    Button("Clear"){reset()}
                }
            }.padding(.horizontal,10).frame(minHeight:44).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8){
                    if search.isEmpty && link==nil && !editing {
                        let facts=["> \(entry.life.Rank) · \(entry.life.Kind) · \(entry.life.size)",
                                   "> \(entry.traits.note)","> Explore a shared fact ↓"]
                        ForEach(facts.prefix(lines),id:\.self){Text($0)}
                        ForEach(entry.links,id:\.self){ tag in
                            Button {link=tag} label:{
                                HStack { Text(tag); Spacer(); Image(systemName:"chevron.right") }
                                    .frame(minHeight:44).contentShape(Rectangle())
                            }.foregroundStyle(.cyan)
                        }
                    } else {
                        let results=entry.nearby(sea.catalog,link:link,query:search)
                        Text("> \(link ?? "Nearby") · \(results.count) contacts")
                        ForEach(results){ item in
                            Button { history.append(item);reset() } label:{
                                VStack(alignment:.leading,spacing:4){
                                    Text("› \(item.life.Name) · \(item.habitat)")
                                    Text(item.hint(sea.surveyPilot)).font(.caption).foregroundStyle(.cyan)
                                }.frame(maxWidth:.infinity,minHeight:48,alignment:.leading).contentShape(Rectangle())
                            }
                        }
                    }
                }.font(.subheadline.monospaced()).frame(maxWidth:.infinity,alignment:.leading)
            }.id(entry.id+(link ?? search)).scrollDismissesKeyboard(.interactively)
        }.padding(.horizontal,14).padding(.vertical,8)
        .background(Color(red:0.01,green:0.06,blue:0.075))
        .task(id:entry.id){
            lines=0
            for i in 1...3 {
                do {try await Task.sleep(for:.milliseconds(145))} catch {return}
                lines=i
            }
        }
    }
}
