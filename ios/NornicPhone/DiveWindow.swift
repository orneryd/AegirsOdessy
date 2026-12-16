import SwiftUI

// A fixed-rate cockpit. Only a helm command or a tap crosses the database bridge.
struct DiveWindow: View {
    let reef: Reef
    let origin: Int?
    let reduce: Bool
    let selected: Int?
    let scan: (Int) -> Void
    @State private var start = Date()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.animation(minimumInterval:1/24,paused:reduce || phase != .active)) { clock in
            GeometryReader { proxy in
                let t = reduce ? 0 : max(0,clock.date.timeIntervalSince(start))
                let travel = reduce || origin == nil ? 1 : min(1,t/1.1)
                let previous = reef.Points[origin ?? reef.At]
                let drift = CGFloat(pow(1-travel,2))
                let size = proxy.size
                let depth = CGFloat(-reef.here.Y)+CGFloat(reef.here.Y-previous.Y)*drift
                ZStack {
                    Canvas { c,s in
                        backdrop(&c,s,t,drift,previous)
                        sonar(&c,s,drift,previous)
                    }
                    if reef.here.Shoal >= 4, let hunter = reef.here.Life?[1] {
                        target(hunter,4,t,size).opacity(travel).disabled(travel < 1)
                    }
                    ForEach(0..<4,id:\.self) { i in
                        if let l = reef.here.Life?[i] {
                            target(l,i,t,size)
                                .opacity(travel).disabled(travel < 1)
                        }
                    }
                    VStack {
                        HStack {
                            Label("SUB 01",systemImage:"viewfinder")
                            Spacer()
                            Text("↓ \(Int(depth)-4) m")
                            Spacer()
                            Text("Floor \(Int(depth)) m")
                        }.padding(10).background(.black.opacity(0.36))
                        Spacer()
                        HStack {
                            Text("W")
                            Spacer()
                            Text("SONAR  ·  96 m")
                            Spacer()
                            Text("E")
                        }.padding(.horizontal,12).padding(.bottom,4)
                    }.font(.caption.monospaced().bold()).foregroundStyle(.mint).allowsHitTesting(false)
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius:28))
        .overlay(RoundedRectangle(cornerRadius:28).stroke(.cyan.opacity(0.35),lineWidth:2))
        .padding(.horizontal,6)
    }

    // A barracuda lunges at the sprats. They break formation, evade and regroup.
    private func target(_ l: Reef.Life,_ i:Int,_ t:Double,_ s:CGSize) -> some View {
        let beat = t.truncatingRemainder(dividingBy:8)
        let rush = CGFloat(exp(-pow((beat-4)/0.72,2)))
        let flee = CGFloat(exp(-pow((beat-4.2)/0.63,2)))
        // Larger schools attract a rival. The two hunters contest the feeding lane.
        let clash = CGFloat(exp(-pow((beat-6.4)/0.54,2)))
        let slot = i == 4 ? 1 : i
        let x: CGFloat = [0.43+0.10*sin(t*0.7),0.24+0.31*rush,0.62+0.16*flee,0.79,0.40+0.06*clash][i]
        let y: CGFloat = [0.24+0.025*sin(t),0.49-0.035*rush+0.045*clash,0.47-0.12*flee,0.67,0.68-0.115*clash][i]
        let length = min(s.width*0.41,CGFloat(18+6.6*sqrt(Double(l.CM))))
        let width = max(60,length+6)
        let color: Color = !l.Scanned ? .mint : l.color
        return Button { scan(slot) } label: {
            VStack(spacing:0) {
                Canvas { c,rect in
                    c.translateBy(x:rect.width/2,y:rect.height/2)
                    let tint: Color = l.Rank == "Common" ? [.orange,.cyan,.yellow,.mint][slot] : l.color
                    if i == 2 {
                        for k in 1..<reef.here.Shoal {
                            var school = c
                            let a = Double(k)*2.4
                            school.translateBy(x:CGFloat(cos(a))*(21+12*flee),y:CGFloat(sin(a))*(13+10*flee))
                            specimen(&school,l.Kind,length*0.63,t+a,tint)
                        }
                    }
                    if i == 4 { c.scaleBy(x:-1,y:1) }
                    specimen(&c,l.Kind,length,t,tint)
                }.frame(width:width,height:min(70,s.height*0.125))
                Text(l.Scanned ? l.Name + " · " + l.measure : "⊕ " + l.measure)
                    .font(.caption2.monospaced().bold()).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(color).padding(.horizontal,6).padding(.vertical,3)
                    .background(.black.opacity(0.7),in:Capsule())
                    .frame(width:min(width+10,s.width*0.34))
            }.contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius:16).stroke(color.opacity(selected == slot ? 1 : 0.63),
                         style:StrokeStyle(lineWidth:selected == slot ? 2 : 1,dash:[10,8])))
        }.buttonStyle(.plain)
            .accessibilityLabel(l.Scanned ? l.Name : "Scan contact \(i+1), \(l.measure)")
            .position(x:x*s.width,y:y*s.height)
    }

    private func specimen(_ c:inout GraphicsContext,_ k:String,_ length:CGFloat,_ t:Double,_ tint:Color) {
        c.scaleBy(x:length/100,y:length/100)
        let wave = CGFloat(sin(4*t))
        func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) -> Path {
            Path(ellipseIn:CGRect(x:x,y:y,width:w,height:h))
        }
        let shine = GraphicsContext.Shading.linearGradient(Gradient(colors:[.white,tint,.teal,.indigo]), startPoint:CGPoint(x:0,y:-22),endPoint:CGPoint(x:0,y:28))
        if k == "F" || k == "J" {
            for j in -3...3 {
                let a = CGFloat(j)
                var leaf = Path()
                leaf.move(to:CGPoint(x:0,y:k == "F" ? 30 : -4))
                leaf.addQuadCurve(to:CGPoint(x:a*10+wave*6,y:k == "F" ? -45+abs(a)*9 : 32+abs(a)*4),
                                  control:CGPoint(x:a*4-wave*10,y:5))
                c.stroke(leaf,with:.color(tint.opacity(0.85)),style:StrokeStyle(lineWidth:k == "F" ? 7 : 2,lineCap:.round))
            }
            if k == "J" { c.fill(oval(-38,-32,76,38+wave*4),with:shine) }
            return
        }
        if k == "M" || k == "T" {
            for sign:CGFloat in [-1,1] {
                var fin = Path()
                fin.move(to:CGPoint(x:-29,y:0))
                fin.addQuadCurve(to:CGPoint(x:18,y:sign*(20+6*wave)),control:CGPoint(x:-5,y:sign*10))
                fin.addLine(to:CGPoint(x:25,y:0))
                c.fill(fin,with:shine)
            }
        }
        if k != "T" {
            var tail = Path()
            tail.move(to:CGPoint(x:-22,y:0))
            tail.addLine(to:CGPoint(x:-48,y:wave*5-17))
            tail.addLine(to:CGPoint(x:-43,y:wave*5))
            tail.addLine(to:CGPoint(x:-48,y:wave*5+17))
            c.fill(tail,with:.color(tint))
        } else { c.fill(oval(25,-8,23,16),with:.color(.mint)) }
        let h:CGFloat = k == "P" ? 10 : k == "M" ? 8 : 17
        c.fill(oval(-34,-h,76,h*2),with:shine)
        if k == "R" || k == "T" {
            for j in -1...1 { c.fill(oval(CGFloat(j*14)-5,-13,7,25),with:.color(.indigo.opacity(0.55))) }
        }
        c.fill(oval(27,-6,6,6),with:.color(.black))
    }

    private func backdrop(_ c: inout GraphicsContext,_ s:CGSize,_ t:Double,_ drift:CGFloat,_ old:Reef.Point) {
        let w=s.width,h=s.height
        let rect = CGRect(origin:.zero,size:s)
        let sky = Color(red:0.01,green:0.56,blue:0.63)
        c.fill(Path(rect),with:.radialGradient(Gradient(colors:[.mint,sky,Color(red:0,green:0.12,blue:0.24),.black]),center:CGPoint(x:w*0.3,y:-20),startRadius:0,endRadius:h))
        let dx = CGFloat(reef.here.X-old.X)*drift
        let dz = CGFloat(reef.here.Z-old.Z)*drift
        for n in 0..<9 {
            let x = CGFloat(n)*w/8
            var shaft = Path()
            shaft.move(to:CGPoint(x:x,y:0))
            shaft.addLine(to:CGPoint(x:x+20,y:0))
            shaft.addLine(to:CGPoint(x:x-100+30*sin(t*0.4+Double(n)),y:h*0.65))
            c.fill(shaft,with:.color(.white.opacity(0.055)))
        }
        // Project successive ridges from the sampled 3D graph around the sub.
        for z in 0..<5 {
            var ridge = Path()
            ridge.move(to:CGPoint(x:0,y:h))
            for j in 0...48 {
                let column = min(4,j/12)
                let p = reef.Points[z*5+column]
                let q = reef.Points[z*5+min(4,column+1)]
                let depth = CGFloat(p.Y)+CGFloat(q.Y-p.Y)*CGFloat(j%12)/12
                let base = 0.44+CGFloat(z)*0.085-depth/230
                let noise = sin(Double(j*7+z*16+reef.At))*0.023
                let x = (CGFloat(j)/48*1.6-0.3)*w+dx*CGFloat(z+1)
                ridge.addLine(to:CGPoint(x:x,y:(base+noise)*h+dz))
            }
            ridge.addLine(to:CGPoint(x:w,y:h))
            c.fill(ridge,with:.color(Color(red:0.01,green:0.29-Double(z)*0.055,blue:0.36-Double(z)*0.054)))
        }
        for i in 0..<84 {
            let x = (CGFloat(i*57)+w+dx*3+10*sin(t+Double(i))).truncatingRemainder(dividingBy:max(w,1))
            let y = h-(CGFloat(i*91)+t*Double(i%9+3)).truncatingRemainder(dividingBy:max(h,1))
            c.fill(Path(ellipseIn:CGRect(x:x,y:y,width:2,height:2)),with:.color(.white.opacity(0.34)))
        }
    }

    private func sonar(_ c:inout GraphicsContext,_ s:CGSize,_ drift:CGFloat,_ old:Reef.Point) {
        let w=s.width,h=s.height
        let top=h*0.80
        c.fill(Path(CGRect(x:0,y:top,width:w,height:h-top)),with:.color(.black.opacity(0.58)))
        var path=Path()
        for i in 0..<5 {
            let p = reef.Points[(reef.At/5)*5+i]
            let x = w*(0.5+CGFloat(p.X)/112)
            let point=CGPoint(x:x,y:top+CGFloat(-p.Y)*h/220)
            if i==0 { path.move(to:point) } else { path.addLine(to:point) }
            c.fill(Path(ellipseIn:CGRect(x:x-3,y:point.y-3,width:6,height:6)),with:.color(.mint))
        }
        c.stroke(path,with:.color(.mint),lineWidth:1.5)
        let px=CGFloat(reef.here.X)+CGFloat(old.X-reef.here.X)*drift
        let x=w*(0.5+px/112)
        let py=CGFloat(reef.here.Y)+CGFloat(old.Y-reef.here.Y)*drift
        let y=top+(-py-4)*h/220
        c.fill(Path(ellipseIn:CGRect(x:x-10,y:y-5,width:20,height:9)),with:.color(.yellow))
        c.fill(Path(CGRect(x:x-3,y:y-8,width:6,height:4)),with:.color(.yellow))
    }
}
