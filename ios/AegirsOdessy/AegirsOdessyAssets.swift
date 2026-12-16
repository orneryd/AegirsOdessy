import SceneKit
import UIKit

// Unit-length animal meshes. Joint locations are expressed in body lengths.
enum AegirsOdessyAssets {
    typealias V = SIMD3<Float>
    static func grid(_ w:Int,_ h:Int,_ point:(Float,Float)->V) -> SCNGeometry {
        var vertices=[SCNVector3](),uv=[CGPoint](),tri=[Int32]()
        var normals = Array(repeating:V.zero,count:(w+1)*(h+1))
        for j in 0...h {
            for i in 0...w {
                let u=Float(i)/Float(w), v=Float(j)/Float(h)
                vertices.append(SCNVector3(point(u,v)))
                uv.append(CGPoint(x:CGFloat(u),y:CGFloat(v)))
                if i<w && j<h {
                    let a=Int32(j*(w+1)+i), b=a+Int32(w+1)
                    tri += [a,b,a+1,b,b+1,a+1]
                }
            }
        }
        for i in stride(from:0,to:tri.count,by:3) {
            let a=Int(tri[i]), b=Int(tri[i+1]), d=Int(tri[i+2])
            let n=simd_cross(V(vertices[b])-V(vertices[a]),V(vertices[d])-V(vertices[a]))
            normals[a]+=n; normals[b]+=n; normals[d]+=n
        }
        let ns=normals.map { SCNVector3(simd_length_squared($0)>1e-16 ? simd_normalize($0) : V(0,1,0)) }
        return SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:ns),SCNGeometrySource(textureCoordinates:uv)],elements:[SCNGeometryElement(indices:tri,primitiveType:.triangles)])
    }

    @discardableResult static func part(_ root:SCNNode,_ g:SCNGeometry,_ color:UIColor,_ pos:V = .zero,_ scale:V = V(repeating:1), glow:CGFloat=0) -> SCNNode {
        let m=SCNMaterial()
        m.diffuse.contents=color
        m.emission.contents=color.withAlphaComponent(1)
        m.emission.intensity=glow
        m.lightingModel = .blinn
        m.specular.contents=UIColor(white:0.38,alpha:1)
        m.shininess=0.32
        m.isDoubleSided=true
        g.materials=[m]
        let node=SCNNode(geometry:g)
        node.simdPosition=pos
        node.simdScale=scale
        root.addChildNode(node)
        return node
    }
    @discardableResult static func oval(_ root:SCNNode,_ color:UIColor,_ pos:V,_ scale:V,_ glow:CGFloat=0) -> SCNNode {
        let g=SCNSphere(radius:1)
        g.segmentCount=16
        return part(root,g,color,pos,scale,glow:glow)
    }

    static func skin(_ s:SeaLife,_ color:UIColor) -> UIImage {
        let fmt=UIGraphicsImageRendererFormat()
        fmt.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:192,height:96),format:fmt).image { box in
            let c=box.cgContext
            let colors=[color.cgColor,UIColor.white.cgColor,color.cgColor,UIColor.black.cgColor,color.cgColor]
            c.drawLinearGradient(CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:nil)!,start:.zero,end:CGPoint(x:0,y:96),options:[])
            let n=4+s.Variant%9
            for k in 0..<n {
                let x=CGFloat(k*192/n)
                c.setFillColor((k%2==0 ? UIColor.white:UIColor.black).withAlphaComponent(0.4).cgColor)
                if s.Variant%3==0 {
                    c.fillEllipse(in:CGRect(x:x,y:34,width:10,height:21))
                    c.fillEllipse(in:CGRect(x:x+7,y:87,width:7,height:8))
                } else {
                    c.move(to:CGPoint(x:x,y:0)); c.addLine(to:CGPoint(x:x+8,y:0))
                    c.addLine(to:CGPoint(x:x+20,y:60)); c.addLine(to:CGPoint(x:x+13,y:96))
                    c.closePath(); c.fillPath()
                }
            }
            c.setFillColor(UIColor.white.withAlphaComponent(0.35).cgColor)
            for j in 0..<14 { for i in 0..<30 {
                c.fillEllipse(in:CGRect(x:i*6+j%2*3,y:j*7,width:3,height:1))
            }}
        }
    }

    private struct SwimCycle:Decodable {
        struct Face:Decodable { let name:String;let indices:Data }
        let faces:[Face]
        let frames:[Data]
        let duration:Double

        func poses()->[SCNGeometry] {
            let triangles=faces.map { SCNGeometryElement(data:$0.indices,primitiveType:.triangles,primitiveCount:$0.indices.count/6,bytesPerIndex:2) }
            return frames.map { data in
                let sources=[SCNGeometrySource.Semantic.vertex,.normal].enumerated().map { i,semantic in
                    SCNGeometrySource(data:data,semantic:semantic,vectorCount:data.count/24,usesFloatComponents:true,componentsPerVector:3,bytesPerComponent:4,dataOffset:i*12,dataStride:24)
                }
                return SCNGeometry(sources:sources,elements:triangles)
            }
        }
    }
    private static let library:[String:(SwimCycle,[SCNGeometry])] = {
        guard let url=Bundle.main.url(forResource:"Swimmers",withExtension:"plist"),
              let data=try? Data(contentsOf:url),
              let items=try? PropertyListDecoder().decode([String:SwimCycle].self,from:data) else {return [:]}
        return items.mapValues{ ($0,$0.poses()) }
    }()

    static func swimmer(_ key:String,_ s:SeaLife)->SCNNode? {
        guard let (cycle,poses)=library[key],let g=poses.first?.copy() as? SCNGeometry else{return nil}
        let node=SCNNode(geometry:g)
        let hue=0.47+s.Hue*0.24
        g.materials=cycle.faces.map { face in
            let m=SCNMaterial()
            let upper=face.name=="Top"
            let color=UIColor(hue:s.Rank=="Common" ? hue:s.Hue,saturation:upper ? 0.69:0.24,brightness:upper ? 0.67:0.97,alpha:1)
            m.diffuse.contents=color
            m.specular.contents=UIColor(white:0.48,alpha:1)
            m.emission.contents=color
            m.emission.intensity=s.Rank=="Common" ? 0.12:0.52
            m.lightingModel = .blinn
            return m
        }
        let morph=SCNMorpher()
        morph.calculationMode = .normalized
        morph.targets=Array(poses.dropFirst())
        node.morpher=morph
        for i in 1..<poses.count {
            let anim=CAKeyframeAnimation(keyPath:"weights[\(i-1)]")
            anim.values=(0...poses.count).map{NSNumber(value:$0==i ? 1.0:0.0)}
            anim.duration=cycle.duration*(0.86+0.26*s.Hue)
            anim.repeatCount = .infinity
            anim.timeOffset=cycle.duration*s.Hue
            morph.addAnimation(anim,forKey:"swim-\(i)")
        }
        return node
    }

    static func animal(_ s:SeaLife) -> SCNNode {
        let rigs=["ray":"Manta_ray","hunter":"Shark","whale":"Whale"]
        if let key=rigs[s.Kind],let node=swimmer(key,s) {return node}
        let root=SCNNode()
        let tint=UIColor(hue:s.Hue,saturation:0.78,brightness:1,alpha:1)
        let fin=UIColor(hue:(s.Hue+0.11).truncatingRemainder(dividingBy:1),saturation:0.88,brightness:1,alpha:1)
        let glow:CGFloat=s.Rank == "Common" ? 0.16:0.76
        if s.Kind=="flora" || s.Kind=="sponge" {
            for i in 0..<7 {
                let a=Float(i)*2.4
                let height=0.45+Float((s.Variant+i*7)%12)/22
                let g=grid(8,9) { u,v in
                    let width:Float = s.Kind=="flora" ? 0.012:0.063
                    let radius=0.22*v+0.05
                    return V(cos(a)*radius+cos(u*6.283)*width+sin(v*7+a)*0.045,v*height,sin(a)*radius+sin(u*6.283)*0.05)
                }
                let n=part(root,g,i%2==0 ? tint:fin,glow:0.1)
                if s.Kind=="flora" { n.geometry?.shaderModifiers=[.geometry:"_geometry.position.x += 0.1 * _geometry.position.y * sin(u_time + _geometry.position.y * 4.0);"] }
            }
            return root
        }
        if s.Kind=="jelly" || s.Kind=="squid" {
            let bell=oval(root,tint,V(0,0.16,0),s.Kind=="jelly" ? V(0.38,0.25,0.38):V(0.16,0.38,0.16),0.65)
            bell.opacity=0.83
            for i in 0..<9 {
                let a=Float(i)*2.4
                let g=grid(4,10){u,v in
                    let r:Float=s.Kind=="jelly" ? 0.22:0.09
                    return V(cos(a)*r+0.018*cos(u*6.283),-v*(0.42+Float(i%4)*0.072),sin(a)*r+0.018*sin(u*6.283))
                }
                g.shaderModifiers=[.geometry:"_geometry.position.x += _geometry.position.y * 0.15 * sin(u_time * 2.2 + _geometry.position.y * 9.0);"]
                part(root,g,fin,glow:0.65)
            }
            return root
        }
        let ray=s.Kind=="ray", turtle=s.Kind=="turtle"
        let height:Float=ray ? 0.038 : s.Kind=="eel" ? 0.041 : s.Kind=="hunter" ? 0.095 : 0.14+Float(s.Variant%6)*0.012
        let width:Float=turtle ? 0.24:ray ? 0.16:height*0.6
        let g=grid(26,16){u,v in
            let r=sqrt(max(0,1-pow(2*u-1,2)))*(0.34+0.85*u)
            return V(-0.39+0.87*u,height*r*sin(v*2*Float.pi),width*r*cos(v*2*Float.pi))
        }
        let flex="""
        float tail = max(0.0, 0.27 - _geometry.position.x);
        _geometry.position.z += tail * tail * 0.19 * sin(u_time * 5.4 + _geometry.position.x * 5.0);
        """
        if !turtle {g.shaderModifiers=[.geometry:flex]}
        let body=part(root,g,tint,glow:glow)
        body.geometry?.firstMaterial?.diffuse.contents=skin(s,tint)
        if turtle { oval(root,fin,V(0.42,0,0),V(0.13,0.09,0.09),0.14) }
        for side:Float in [-1,1] {
            let eye=V(turtle ? 0.47:0.34,height*0.24,(turtle ? 0.072:width*0.76)*side)
            oval(root,.white,eye,V(repeating:0.033),0.38)
            oval(root,.black,eye+V(0.012,0,side*0.018),V(repeating:0.022))
            let wing=grid(9,9){u,v in
                let span:Float=ray ? 0.55:turtle ? 0.42:0.18
                return V(0.24-v*0.41-u*(1-v)*(ray ? 0.56:0.16),-v*0.06+sin(u*3.14)*0.028,side*(width*0.45+span*v))
            }
            wing.shaderModifiers=[.geometry:"_geometry.position.y += pow(abs(_geometry.position.z),2.0)*0.64*sin(u_time*2.1+abs(_geometry.position.z)*4.0);"]
            part(root,wing,fin,glow:glow)
        }
        if !turtle {
            let tail=grid(6,8){u,v in
                let y=v-0.5
                return V(-0.29-u*(ray ? 0.55:0.15+0.19*abs(y)),y*(ray ? 0.018:0.06+u*0.32),0)
            }
            tail.shaderModifiers=[.geometry:flex]
            part(root,tail,fin,glow:glow)
            if !ray {
                let crest=grid(4,4){u,v in V(0.12-u*(1-v)*0.32-v*0.08,height*(0.45+v*1.15),0)}
                part(root,crest,fin,glow:glow)
            }
        }
        return root
    }

    static func sub() -> SCNNode {
        let root=SCNNode()
        let gold=UIColor(red:1,green:0.54,blue:0.025,alpha:1)
        let steel=UIColor(red:0.09,green:0.16,blue:0.21,alpha:1)
        oval(root,gold,.zero,V(0.66,0.55,1.1),0.22)
        oval(root,steel,V(0,0.09,-0.71),V(0.59,0.49,0.6))
        oval(root,.cyan,V(0,0.42,-0.28),V(0.35,0.23,0.42),0.35)
        for side:Float in [-1,1] {
            oval(root,steel,V(side*0.63,0,0.34),V(0.21,0.21,0.63))
            oval(root,.cyan,V(side*0.63,0,0.91),V(0.14,0.14,0.045),1.3)
            oval(root,.white,V(side*0.52,0,-0.72),V(0.12,0.12,0.1),2)
            oval(root,steel,V(side*0.38,-0.48,0),V(0.066,0.08,0.94))
            let brace=part(root,SCNCylinder(radius:0.038,height:0.55),gold,V(side*0.38,-0.24,0.45))
            brace.eulerAngles.x=0.18
        }
        let hoop=part(root,SCNTorus(ringRadius:0.265,pipeRadius:0.048),steel,V(0,0,1))
        hoop.eulerAngles.x = .pi/2
        let prop=oval(root,.gray,V(0,0,1.02),V(0.225,0.045,0.036))
        prop.runAction(.repeatForever(.rotateBy(x:0,y:0,z:6.283,duration:0.5)))
        part(root,SCNCylinder(radius:0.032,height:0.44),steel,V(0,0.68,0.3))
        oval(root,.systemOrange,V(0,0.91,0.3),V(repeating:0.078),1.6)
        return root
    }
}
