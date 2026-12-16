import SwiftUI
import SceneKit

enum Lever:Hashable { case ahead,back }
struct Echo:Identifiable {
    let id:String
    let key:SIMD2<Int>
    let index:Int
    let title,size:String
    let range:Float
}

@MainActor final class OceanScene:NSObject,ObservableObject {
    typealias V=SIMD3<Float>
    typealias Key=SIMD2<Int>
    @Published var saved=false; @Published var ready=false; @Published var busy=false; @Published var thinking=false
    @Published var message=""; @Published var zone=""; @Published var telemetry=""; @Published var direction=""
    @Published var profile=[Double]()
    @Published var log:SignalLog?
    @Published var report:SurveyRecord?
    @Published var scanStatus=""
    @Published var bearing=""
    private(set) var catalog=[SurveyRecord]()
    private var target:SurveyRecord?
    private var lock:SurveyLock?
    private let beam=SurveyBeam()
    private var flights=[String:Startle]()
    private var savingScan=false
    private var suspended=false
    var contacts=[Echo]()
    var keys=Set<Lever>()
    private let store=OceanStore()
    private let scene=SCNScene(), rig=SCNNode(), camera=SCNNode()
    private let sub=PelagicAssets.sub(), water=OceanWorld.water()
    private let sky=OceanWorld.sky()
    private var origin=Key.zero
    private var loaded:Key?
    private var loading=false
    private var patches=[Key:Patch](),land=[Key:SCNNode]()
    private var swimmers=[String:SCNNode]()
    private var pilot=Helm(),lastSave:Helm?
    private var ticker:CADisplayLink?
    private var time=0.0,previous=0.0,lastHUD = -1.0,lastWrite=0.0
    private var chase=PelagicCamera()
    private var velocity=0.0
    private var steering=PelagicSteering()
    private var submerged:Bool?
    private var nearest=Key.zero
    private var paused=false
    private weak var view:SCNView?
    private var stopped=false
    private let snow=SCNParticleSystem(),wake=SCNParticleSystem()
    private let shafts=SCNNode()
    private let reticle=UILabel()
    private let sun=SCNLight(),fill=SCNLight()

    func begin() async {
        stopped=false
        saved=await store.exists
        if saved && !ready {open("resume")}
    }
    func open(_ op:String) {
        guard !busy else{return}
        busy=true
        if op=="delete" {pause(true)}
        Task {
            defer {busy=false}
            do {
                let reply=try await store.send(op)
                saved=await store.exists
                if let p=reply.Pilot {
                    pilot=p;lastSave=p;origin=p.key
                    let tiles=try await store.send("patch",origin).Tiles ?? []
                    guard !stopped else{return}
                    install(tiles,origin)
                    if p.Tracking {log=try await store.send("recover",Key(p.SourceX,p.SourceZ)).Log}
                    ready=true;message="Drag down and hold Go to dive"
                    pause(false)
                } else {
                    ticker?.invalidate();ticker=nil;ready=false;log=nil
                    land.values.forEach{$0.removeFromParentNode()}
                    swimmers.values.forEach{$0.removeFromParentNode()}
                    land.removeAll();patches.removeAll();swimmers.removeAll();loaded=nil
                    message=""
                }
            } catch {saved=await store.exists;message=error.localizedDescription;pause(false)}
        }
    }
    func viewport()->SCNView {
        let v=SCNView(frame:.zero,options:[SCNView.Option.preferredRenderingAPI.rawValue:SCNRenderingAPI.metal.rawValue])
        view=v
        reticle.font = .monospacedDigitSystemFont(ofSize:11,weight:.semibold)
        reticle.backgroundColor=UIColor.black.withAlphaComponent(0.55)
        reticle.textAlignment = .center
        reticle.layer.cornerRadius=11
        reticle.clipsToBounds=true
        reticle.isHidden=true
        v.addSubview(reticle)
        chase.place(camera, dt:0) { _ in .infinity }
        v.scene=scene;v.pointOfView=camera;v.isPlaying=true
        v.antialiasingMode = .multisampling2X
        v.preferredFramesPerSecond=60
        let steer=UIPanGestureRecognizer(target:self,action:#selector(pan))
        steer.maximumNumberOfTouches=1
        let select=UITapGestureRecognizer(target:self,action:#selector(tap))
        select.require(toFail:steer)
        v.addGestureRecognizer(steer)
        v.addGestureRecognizer(select)
        v.addGestureRecognizer(UIPinchGestureRecognizer(target:self,action:#selector(zoom)))
        v.allowsCameraControl=false
        if rig.parent==nil {
            let root=scene.rootNode
            root.addChildNode(rig);root.addChildNode(water)
            rig.addChildNode(sub);rig.addChildNode(camera)
            camera.camera=SCNCamera()
            camera.camera?.fieldOfView=69
            camera.camera?.zNear=0.08;camera.camera?.zFar=160
            camera.camera?.wantsHDR=true
            camera.camera?.wantsExposureAdaptation=false
            camera.camera?.bloomThreshold=0.9;camera.camera?.bloomIntensity=0.38
            let sunNode=SCNNode(),ambient=SCNNode()
            sun.type = .directional;sunNode.light=sun
            sunNode.eulerAngles=SCNVector3(-0.94,0.65,0)
            fill.type = .ambient;ambient.light=fill
            root.addChildNode(sunNode);root.addChildNode(ambient)
            let lamp=SCNNode()
            lamp.light=SCNLight();lamp.light?.type = .spot;lamp.light?.intensity=2400
            lamp.light?.spotInnerAngle=34;lamp.light?.spotOuterAngle=82
            lamp.light?.attenuationStartDistance=5;lamp.light?.attenuationEndDistance=32
            lamp.position=SCNVector3(0,0,-0.82)
            lamp.eulerAngles.x = -0.18
            sub.addChildNode(lamp)
            snow.emitterShape=SCNBox(width:26,height:18,length:32,chamferRadius:0)
            snow.birthLocation = .volume;snow.particleLifeSpan=9
            snow.particleSize=0.027;snow.particleSizeVariation=0.02
            snow.particleColor=UIColor.cyan.withAlphaComponent(0.42)
            snow.particleVelocity=0.24;snow.spreadingAngle=110
            snow.blendMode = .additive
            let dot=UIGraphicsImageRenderer(size:CGSize(width:16,height:16)).image { c in
                UIColor.white.setFill()
                c.cgContext.fillEllipse(in:CGRect(x:1,y:1,width:14,height:14))
            }
            snow.particleImage=dot
            rig.addParticleSystem(snow)
            wake.particleImage=dot
            wake.particleColor=UIColor.white.withAlphaComponent(0.48)
            wake.particleSize=0.046;wake.particleSizeVariation=0.035
            wake.particleLifeSpan=0.83;wake.particleVelocity=1.5
            wake.emittingDirection=SCNVector3(0,0.4,1);wake.spreadingAngle=28
            wake.acceleration=SCNVector3(0,1.5,0)
            let jet=SCNNode()
            jet.position=SCNVector3(0,0,1.2)
            sub.addChildNode(jet);jet.addParticleSystem(wake)
            let plane=SCNPlane(width:32,height:25)
            let m=SCNMaterial()
            m.lightingModel = .constant;m.diffuse.contents=OceanWorld.shaftTexture()
            m.writesToDepthBuffer=false;m.blendMode = .add
            plane.materials=[m]
            shafts.geometry=plane
            shafts.position=SCNVector3(0,0,-16)
            camera.addChildNode(shafts)
            shafts.runAction(.repeatForever(.sequence([.moveBy(x:2,y:0,z:0,duration:6),.moveBy(x:-2,y:0,z:0,duration:6)])))
        }
        lighting(false,0)
        ticker?.invalidate()
        let link=CADisplayLink(target:self,selector:#selector(step))
        link.preferredFrameRateRange=CAFrameRateRange(minimum:30,maximum:60,preferred:60)
        link.add(to:.main,forMode:.common);ticker=link
        return v
    }
    func leave(){
        pause(true);stopped=true;ticker?.invalidate();ticker=nil
    }
    func pause(_ flag:Bool){
        suspended=flag
        if flag { cancelScan() }
        updatePause()
    }
    private func updatePause(){
        let flag=suspended || savingScan || report != nil
        paused=flag;previous=0;keys.removeAll()
        velocity=0
        scene.isPaused=flag;view?.isPlaying = !flag
        ticker?.isPaused=flag
        if flag {checkpoint()}
    }
    func levelPitch(){steering.pitch=0}
    @objc private func pan(_ g:UIPanGestureRecognizer){
        guard !paused,g.state == .began || g.state == .changed || g.state == .ended else{return}
        let delta=g.translation(in:g.view)
        g.setTranslation(.zero,in:g.view)
        steering.drag(dx:Double(delta.x),dy:Double(delta.y),pilot:&pilot)
    }
    func resetZoom(){camera.camera?.fieldOfView=69}
    @objc private func zoom(_ g:UIPinchGestureRecognizer){
        guard let lens=camera.camera else{return}
        lens.fieldOfView=max(31,min(83,lens.fieldOfView/g.scale))
        g.scale=1
    }
    func pulse(_ lever:Lever){
        keys.insert(lever)
        Task {try? await Task.sleep(for:.milliseconds(450));keys.remove(lever)}
    }
    @objc private func tap(_ g:UITapGestureRecognizer){
        guard !paused,let v=view else{return}
        let p=g.location(in:v)
        var closest:Echo?,distance:CGFloat=44
        for hit in contacts {
            guard let node=swimmers[hit.id] else{continue}
            let q=v.projectPoint(node.presentation.worldPosition)
            let d=hypot(CGFloat(q.x)-p.x,CGFloat(q.y)-p.y)
            if q.z>0 && q.z<1 && d<distance {closest=hit;distance=d}
        }
        for hit in v.hitTest(p,options:[.searchMode:SCNHitTestSearchMode.all.rawValue]) {
            var node:SCNNode?=hit.node
            while let n=node {
                if n.name=="recorder" {recover();return}
                if let item=contacts.first(where:{$0.id==n.name}) {identify(item);return}
                node=n.parent
            }
        }
        if let closest {identify(closest)}
    }

    private func checkpoint(){
        guard ready,pilot != lastSave else{return}
        let p=pilot
        lastSave=p
        Task {
            do {_ = try await store.send("save",.zero,0,p)}
            catch {lastSave=nil;message="Save failed · "+error.localizedDescription}
        }
    }
    private func install(_ tiles:[Patch],_ key:Key){
        for k in Array(land.keys) where !tiles.contains(where:{$0.key==k}) {
            land.removeValue(forKey:k)?.removeFromParentNode()
            patches.removeValue(forKey:k)
        }
        for tile in tiles {
            patches[tile.key]=tile
            if land[tile.key]==nil {
                let root=OceanWorld.patch(tile)
                land[tile.key]=root;scene.rootNode.addChildNode(root)
            }
        }
        loaded=key;rebase(key)
    }
    private func rebase(_ key:Key){
        origin=key
        for (k,node) in land {node.simdPosition=V(Float(k.x-key.x)*64,0,Float(k.y-key.y)*64)}
    }
    private func stream(){
        let key=pilot.key
        guard loaded != key,!loading else{return}
        loading=true
        Task {
            defer{loading=false}
            do {
                let tiles=try await store.send("patch",key).Tiles ?? []
                if ready && !stopped {install(tiles,key);checkpoint()}
            } catch {message=error.localizedDescription;pause(true)}
        }
    }

    @objc private func step(_ link:CADisplayLink){
        guard ready,!paused else{return}
        let dt=previous==0 ? 0:min(0.05,link.timestamp-previous)
        previous=link.timestamp;time+=dt
        func axis(_ a:Lever,_ b:Lever)->Double{(keys.contains(a) ? 1:0)-(keys.contains(b) ? 1:0)}
        let drag=1-exp(-dt*7)
        velocity+=(axis(.ahead,.back)*10-velocity)*drag
        var p=pilot
        steering.advance(&p,meters:velocity*dt)
        let old=pilot
        if let patch=patches[p.key] {
            p.Depth=max(0,min(patch.bottom(p.X,p.Z)-1.5,p.Depth))
            pilot=p
        }
        stream()
        if time-lastWrite>3 {lastWrite=time;checkpoint()}
        if time>5 && message.hasPrefix("Drag down") {message=""}
        let x=Float(pilot.X-Double(origin.x*64)), z=Float(pilot.Z-Double(origin.y*64))
        let d=Float(pilot.Depth), t=Float(time)
        // Deep-water dispersion (omega squared = g times wave number).
        // Resolve phases in world space before converting to local GPU floats.
        let a=0.56*pilot.X+0.32*pilot.Z+2.51*time
        let b=0.81*pilot.X-1.22*pilot.Z+3.79*time
        let c=1.43*pilot.X+2.35*pilot.Z+5.2*time
        let g=water.childNodes.first?.geometry
        for (key,value) in [("phaseA",a),("phaseB",b),("phaseC",c)] {
            g?.setValue(NSNumber(value:Float(value.truncatingRemainder(dividingBy:2*Double.pi))),forKey:key)
        }
        let buoyancy=max(0,1-d)
        let bob=buoyancy*Float(0.20*sin(a)+0.095*sin(b)+0.038*sin(c))
        // Yaw is world-relative. Pitch stays local to the hull and chase camera.
        rig.simdPosition=V(x,-d,z)
        rig.simdEulerAngles=V(0,-Float(pilot.Yaw),0)
        sub.simdPosition.y=bob
        sub.simdEulerAngles=V(Float(steering.pitch)+bob*0.24,0,0)
        let sx=sin(pilot.Yaw), sz=cos(pilot.Yaw)
        chase.place(camera,dt:Float(dt),pitch:Float(steering.pitch)) { distance in
            var behind=pilot
            behind.X-=Double(distance)*sx
            behind.Z+=Double(distance)*sz
            guard let floor=patches[behind.key]?.bottom(behind.X,behind.Z) else{return .infinity}
            return Float(floor-pilot.Depth)
        }
        wake.birthRate=CGFloat(abs(velocity)*10)
        water.simdPosition=V(x,0,z)
        let under=camera.worldPosition.y < 0
        if under != submerged || time-lastHUD>0.16 {
            lighting(under,d)
            hud()
            lastHUD=time
        }
        let movement=V(Float(pilot.X-old.X),Float(old.Depth-pilot.Depth),Float(pilot.Z-old.Z))
        animate(t,Float(dt),dt>0 ? movement/Float(dt):.zero)
        if lock != nil { advanceScan(Float(dt)) } else { highlight() }
    }

    private func lighting(_ under:Bool,_ depth:Float) {
        let f=CGFloat(exp(-Double(depth)*0.024))
        let ocean=UIColor(red:0.006,green:0.018+0.31*f,blue:0.075+0.39*f,alpha:1)
        if under {scene.background.contents=ocean}
        else if submerged != false {scene.background.contents=sky}
        submerged=under
        scene.fogColor=under ? ocean:UIColor(red:0.78,green:0.89,blue:0.94,alpha:1)
        scene.fogStartDistance=under ? 4:22
        scene.fogEndDistance=under ? 26+f*17:75
        sun.intensity=under ? 240+f*800:1240
        fill.intensity=under ? 260+f*290:530
        fill.color=under ? UIColor(red:0.48,green:0.86,blue:1,alpha:1):UIColor.white
        shafts.opacity=under ? f:0
        snow.birthRate=under ? 44:0
    }

    private func animate(_ t:Float,_ dt:Float,_ motionVector:V){
        var alive=Set<String>(),echoes=[Echo]()
        for (key,patch) in patches {
            guard let root=land[key] else{continue}
            let offset=root.simdPosition-rig.simdPosition
            for (i,s) in patch.Life.enumerated(){
                let base=V(Float(s.X),-Float(s.Depth),Float(s.Z))
                let fixed=s.Kind=="flora" || s.Kind=="sponge"
                if abs(offset.x+base.x)>44 || abs(offset.z+base.z)>44 {continue}
                let phase=Float(s.Variant%628)*0.01
                let hunter=s.Kind=="hunter"
                let speed:Float=s.Kind=="whale" ? 0.14:hunter ? 0.34:s.Kind=="jelly" ? 0.085:0.23
                let hunt=pow(max(0,sin(t*0.41+Float(patch.Seed%10))),6)
                let a=t*speed+phase+sin(phase+t*0.36)*0.32
                let radius:Float=i==0 ? 2:s.Kind=="whale" ? 16:hunter ? 8:4
                let id="\(key.x).\(key.y).\(i)"
                var pos=base
                if !fixed {
                    pos+=V(sin(a)*radius,0.65*sin(a*1.8),cos(a)*radius*0.76)
                }
                if i==4 && key==pilot.key {
                    // A resident school follows a passing sub through otherwise empty water.
                    let lead=V(Float(sin(pilot.Yaw))*9,-4,-Float(cos(pilot.Yaw))*9)
                    let local=rig.simdPosition-root.simdPosition
                    let desired=V(local.x+lead.x,min(-2,local.y+sin(a)),local.z+lead.z)
                    let escort=desired+V(sin(a)*3,sin(a*2),cos(a)*3)
                    if let prior=swimmers[id] {
                        pos=simd_mix(prior.simdPosition - (flights[id]?.offset ?? .zero),escort,V(repeating:1-exp(-2.5*dt)))
                    }else{pos=escort}
                }
                if i==2 || i==1 {
                    // The predator converges on the school, which breaks away on approach.
                    let theta=t*0.23+Float(patch.Life[1].Variant%628)*0.01
                    let shoal=V(2+sin(theta)*4,-3+cos(theta*2),-9+cos(theta)*3)
                    if i==2 { pos=simd_mix(pos,shoal+V(-1.7,-1,0),V(repeating:hunt)) }
                    else { pos=shoal+V(2.6,0.55,-1.4)*hunt }
                }
                if !fixed && s.Kind != "jelly" {
                    var flight=flights[id] ?? Startle()
                    flight.move(pos+offset,velocity:motionVector,dt:dt)
                    flights[id]=flight
                    pos+=flight.offset
                    pos.y=min(-0.6,pos.y)
                }
                let bottom=Float(patch.bottom(Double(pos.x)+Double(key.x*64),Double(pos.z)+Double(key.y*64)))
                pos.y=fixed ? -bottom : max(1.8-bottom,pos.y)
                let range=simd_length(pos+offset)
                if range>39 {continue}
                alive.insert(id)
                var n=swimmers[id]
                if n==nil {
                    let animal=PelagicAssets.animal(s)
                    animal.name=id
                    let length=max(0.34,Float(s.CM)/100)
                    animal.simdScale=V(repeating:length)
                    if s.Kind=="fish" {
                        let source=animal.clone()
                        for j in 1...6 {
                            let copy=source.clone()
                            copy.simdPosition=V(-Float(j)*0.92,Float(sin(Double(j))),Float(j%2==0 ? -j:j)*0.65)
                            copy.simdScale=V(repeating:0.65+0.055*Float(j))
                            let swim=SCNAction.moveBy(x:0.36,y:0.20,z:0.35,duration:1.2+Double(j)*0.17)
                            swim.timingMode = .easeInEaseOut
                            copy.runAction(.repeatForever(.sequence([swim,swim.reversed()])))
                            animal.addChildNode(copy)
                        }
                    }
                    root.addChildNode(animal);swimmers[id]=animal;n=animal
                }
                guard let node=n else{continue}
                let motion=pos-node.simdPosition
                node.simdPosition=pos
                if !fixed {
                    if simd_length_squared(motion)>0.00000001 {
                        let yaw=atan2(-motion.z,motion.x)
                        let delta=yaw-node.eulerAngles.y
                        let tilt=atan2(motion.y,hypot(motion.x,motion.z))
                        let rotation=1-exp(-9*dt)
                        node.eulerAngles=SCNVector3(0.1*sin(a),node.eulerAngles.y+rotation*atan2(sin(delta),cos(delta)),max(-0.6,min(0.6,tilt)))
                    }
                    if s.Kind=="jelly" {node.scale.y=Float(s.CM)/100*(1+0.15*sin(3*t+phase))}
                }
                if range<36 {
                    echoes.append(Echo(id:id,key:key,index:i,title:s.Scanned ? s.Name:(s.Rank=="Common" ? "Unknown \(s.Kind)":"✦ Rare signal"),size:s.size,range:range))
                }
            }
        }
        for id in Array(swimmers.keys) where !alive.contains(id){
            flights.removeValue(forKey:id)
            swimmers.removeValue(forKey:id)?.removeFromParentNode()
        }
        contacts=echoes.sorted{$0.range<$1.range}
    }

    private func highlight(){
        guard let v=view,submerged==true else {reticle.isHidden=true;return}
        let bounds=v.bounds.insetBy(dx:48,dy:166)
        for hit in contacts where hit.range<19 {
            guard let n=swimmers[hit.id] else{continue}
            let q=v.projectPoint(n.worldPosition)
            let p=CGPoint(x:CGFloat(q.x),y:CGFloat(q.y))
            guard q.z>0,q.z<1,bounds.contains(p),hypot(p.x-v.bounds.midX,p.y-v.bounds.height*0.59)>72 else{continue}
            let rare=patches[hit.key]?.Life[hit.index].Rank != "Common"
            reticle.text=(rare ? "✦ ":"⊕ ")+hit.size
            reticle.textColor=rare ? .systemYellow:.systemMint
            reticle.bounds=CGRect(x:0,y:0,width:74,height:23)
            reticle.center=CGPoint(x:p.x,y:p.y-24)
            reticle.isHidden=false
            return
        }
        reticle.isHidden=true
    }

    private func hud(){
        guard let tile=patches[pilot.key] else{return}
        if let target { bearing=target.life.Name+" · "+located(target).hint(pilot) }
        zone=pilot.Depth<1 ? "Surface":tile.Habitat
        let heading=Int((pilot.Yaw*180/Double.pi+360).truncatingRemainder(dividingBy:360))
        telemetry="\(Int(pilot.Depth)) m ↓   \(heading)°   Pitch \(Int((steering.pitch*180 / .pi).rounded()))°   Floor \(Int(tile.bottom(pilot.X,pilot.Z))) m"
        profile=(0..<24).map{i in
            var p=pilot
            p.X+=Double(i-12)*cos(p.Yaw);p.Z+=Double(i-12)*sin(p.Yaw)
            let depth=patches[p.key]?.bottom(p.X,p.Z) ?? p.Depth+14
            return min(1,max(0.4,0.4+(depth-p.Depth)/36))
        }
        if let l=log {nearest=Key(l.X,l.Z)}
        else {
            nearest=Key(Int((pilot.X/256).rounded())*4,Int((pilot.Z/256).rounded())*4)
            if nearest==Key(pilot.SourceX,pilot.SourceZ) && pilot.Completed {
                let alternatives=[Key(nearest.x+4,nearest.y),Key(nearest.x-4,nearest.y),Key(nearest.x,nearest.y+4),Key(nearest.x,nearest.y-4)]
                func distance(_ k:Key)->Double { hypot(Double(k.x*64)-pilot.X,Double(k.y*64)-pilot.Z) }
                nearest=alternatives.min{distance($0)<distance($1)} ?? nearest
            }
        }
        let dx=Double(nearest.x*64)-pilot.X,dz=Double(nearest.y*64)-pilot.Z
        let headingTo=atan2(dx,-dz)-pilot.Yaw
        let delta=atan2(sin(headingTo),cos(headingTo))
        let dist=hypot(dx,dz)
        let marker=dist<3 ? "◎" : abs(delta)<0.14 ? "↑":delta>0 ? "↱":"↰"
        let goal=log == nil ? "Black box":"Rare signal"
        let y=patches[nearest].map{log==nil ? $0.Floor[40]-1:$0.Life[0].Depth} ?? 0
        if log?.Solved==true {direction="✓ Sighting verified · View log"}
        else if log==nil && hypot(dist,pilot.Depth-y)<12 {direction="Recover black box"}
        else {direction="\(marker) \(goal) · \(Int(dist)) m"+(y>0 ? " · depth \(Int(y)) m":"")}
    }
    func identify(_ hit:Echo){
        guard report==nil,!savingScan else{return}
        cancelScan()
        message=""
        lock=SurveyLock(id:hit.id)
        advanceScan(0)
    }

    func cancelScan(){
        guard lock != nil else{return}
        lock=nil
        scanStatus=""
        beam.removeFromParentNode()
        reticle.isHidden=true
    }

    private func advanceScan(_ dt:Float){
        guard var current=lock,let v=view,let node=swimmers[current.id],
              let hit=contacts.first(where:{$0.id==current.id}) else {
            cancelScan();message="Contact lost · Move closer and tap again";return
        }
        let q=v.projectPoint(node.worldPosition)
        let center=CGPoint(x:CGFloat(q.x),y:CGFloat(q.y))
        let visible=q.z>0 && q.z<1 && v.bounds.contains(center)
        switch current.tick(dt,range:hit.range,visible:visible) {
        case .lost:
            cancelScan()
            message=hit.range>15 ? "Out of range · Move within 15 m and tap again":"Lock lost · Face the contact and tap again"
        case .locking:
            lock=current
            beam.focus(from:rig,to:node,range:hit.range,progress:current.progress)
            reticle.text="◎ \(Int(current.progress*100))%"
            reticle.textColor = .systemMint
            reticle.bounds=CGRect(x:0,y:0,width:74,height:23)
            reticle.center=CGPoint(x:center.x,y:center.y-26)
            reticle.isHidden=false
            let status="Scanning · \(Int(ceil(hit.range))) / 15 m"
            if status != scanStatus {scanStatus=status}
        case .complete:
            cancelScan()
            savingScan=true
            updatePause()
            saveScan(hit)
        }
    }

    private func located(_ record:SurveyRecord)->SurveyRecord {
        var position=record.position
        let node=swimmers[record.id]
        if let node {
            let p=node.simdWorldPosition
            position=SIMD3(Double(origin.x*64)+Double(p.x),Double(p.y),Double(origin.y*64)+Double(p.z))
        }
        return SurveyRecord(id:record.id,life:record.life,habitat:record.habitat,position:position,live:node != nil)
    }

    func resumeSurvey(tracking:SurveyRecord?){
        target=tracking
        bearing=""
        guard report != nil else{return}
        report=nil
        catalog=[]
        updatePause()
    }

    private func saveScan(_ hit:Echo){
        Task {
            defer { savingScan=false;updatePause() }
            do {
                guard let a=try await store.send("scan",hit.key,hit.index).Tiles?.first,
                      a.Life.indices.contains(hit.index),a.Life[hit.index].Scanned else {
                    message="Scan not saved · Try again";return
                }
                guard !stopped else{return}
                patches[hit.key]=a
                catalog=patches.values.flatMap { tile in
                    tile.Life.enumerated().map { i,s in
                        let home=SIMD3(Double(tile.X*64)+s.X,-s.Depth,Double(tile.Z*64)+s.Z)
                        return located(SurveyRecord(id:"\(tile.X).\(tile.Z).\(i)",life:s,habitat:tile.Habitat,position:home,live:false))
                    }
                }.sorted {
                    let a=$0.distanceSquared(pilot),b=$1.distanceSquared(pilot)
                    return a==b ? $0.id<$1.id : a<b
                }
                report=catalog.first{$0.id==hit.id}
                if let l=log,hit.key==Key(l.X,l.Z),hit.index==0 {
                    log=try await store.send("recover",Key(l.SourceX,l.SourceZ)).Log
                }
            }catch{message=error.localizedDescription}
        }
    }
    var surveyPilot:Helm {pilot}
    func recover(){
        cancelScan()
        guard direction=="Recover black box" else {message="Steer toward the arrow and match the signal depth.";return}
        let key=nearest
        Task {
            do {
                log=try await store.send("recover",key).Log
                pilot.Completed=false;pilot.Tracking=true;pilot.SourceX=key.x;pilot.SourceZ=key.y
                checkpoint();message="Recovered · Tap Rare signal to read"
            }catch{message=error.localizedDescription}
        }
    }
    func finish(){
        log=nil;pilot.Completed=true;pilot.Tracking=false;checkpoint()
        message="Survey complete · Search the next sector"
    }
    func reply(_ index:Int,_ model:Bool){
        guard let l=log,!thinking else{return}
        thinking=true;message=""
        Task {
            defer{thinking=false}
            do {
                let next=try await store.send(model ? "reply":"offline",Key(l.SourceX,l.SourceZ),index).Log
                if log?.id==l.id {log=next}
            }catch{message=error.localizedDescription+" · Try a local fragment."}
        }
    }
}

struct PelagicSteering {
    var pitch=0.0

    mutating func drag(dx:Double,dy:Double,pilot:inout Helm){
        let radiansPerPoint=Double.pi/420
        pilot.Yaw=(pilot.Yaw+dx*radiansPerPoint).truncatingRemainder(dividingBy:2*Double.pi)
        pitch=max(-Double.pi/3,min(Double.pi/3,pitch-dy*radiansPerPoint))
    }

    func advance(_ pilot:inout Helm,meters:Double){
        let horizontal=cos(pitch)*meters
        pilot.X+=sin(pilot.Yaw)*horizontal
        pilot.Z-=cos(pilot.Yaw)*horizontal
        pilot.Depth-=sin(pitch)*meters
    }
}

// The rig supplies yaw. Rotating only about local X keeps the horizon level.
struct PelagicCamera {
    private static let height:Float = sin(0.21)*7.6
    private static let reach:Float = cos(0.21)*7.6
    private static let slope = (height-1.08)/(reach+1.4)
    private var distance = reach

    mutating func place(_ camera:SCNNode, dt:Float, pitch:Float=0, clearance:(Float)->Float) {
        let c=cos(pitch),s=sin(pitch)
        func offset(_ reach:Float)->SIMD2<Float>{
            let height=Self.height+(reach-Self.reach)*Self.slope
            return SIMD2(height*c-reach*s,reach*c+height*s)
        }
        // Sample the pitched boom in world-horizontal meters, retracting at ridges.
        var limit=Self.reach
        for i in 1...12 {
            let reach=Self.reach*Float(i)/12
            let point=offset(reach)
            if clearance(point.y)+point.x<0.75 {
                limit=max(3.4,reach-Self.reach/12)
                break
            }
        }
        distance=min(limit,distance+(limit-distance)*(1-exp(-6*dt)))
        let point=offset(distance)
        let lift=pitch>0 ? max(0,0.75-clearance(point.y)-point.x):0
        camera.simdPosition=SIMD3(0,point.x+lift,point.y)
        // At minimum reach, raise the lens above the seabed and keep the hull in frame.
        let correction=atan2(point.x+lift,point.y)-atan2(point.x,point.y)
        camera.simdEulerAngles=SIMD3(pitch-atan(Self.slope)-correction,0,0)
    }
}
