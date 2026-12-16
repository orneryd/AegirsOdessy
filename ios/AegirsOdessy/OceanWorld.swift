import SceneKit
import UIKit

enum OceanWorld {
    typealias V=SIMD3<Float>
    static let art=AegirsOdessyAssets.self
    static func sky()->UIImage {
        let fmt=UIGraphicsImageRendererFormat()
        fmt.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:800,height:1200),format:fmt).image { box in
            let c=box.cgContext
            let sky=[UIColor(red:0.04,green:0.27,blue:0.57,alpha:1),.systemTeal,UIColor(red:1,green:0.84,blue:0.64,alpha:1),.white]
            c.drawLinearGradient(CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:sky.map(\.cgColor) as CFArray,locations:[0,0.48,0.83,1])!,start:.zero,end:CGPoint(x:0,y:540),options:.drawsAfterEndLocation)
            let sun=CGPoint(x:562,y:324)
            c.drawRadialGradient(CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[UIColor.white.cgColor,UIColor.systemYellow.withAlphaComponent(0.52).cgColor,UIColor.systemYellow.withAlphaComponent(0).cgColor] as CFArray,locations:nil)!,startCenter:sun,startRadius:36,endCenter:sun,endRadius:230,options:.drawsBeforeStartLocation)
            for i in 0..<44 {
                let y=350+CGFloat(sin(Double(i)*0.43)*42)
                c.setFillColor(UIColor.white.withAlphaComponent(0.08).cgColor)
                c.fillEllipse(in:CGRect(x:CGFloat(i*77%880)-110,y:y,width:180,height:CGFloat(4+i%11)))
            }
        }
    }

    // Three directional wave trains share frequencies with the floating hull.
    static func water()->SCNNode {
        let g=art.grid(124,124){u,v in
            let a=(u-0.5)*2,b=(v-0.5)*2
            return V(a*(22+94*a*a),0,b*(22+94*b*b))
        }
        let root=SCNNode()
        let n=art.part(root,g,UIColor(red:0.04,green:0.46,blue:0.62,alpha:1))
        let m=g.firstMaterial!
        m.specular.contents=UIColor.white
        m.shininess=0.94
        m.transparency=0.91
        m.writesToDepthBuffer=false
        n.renderingOrder=20
        g.shaderModifiers=[.geometry:"""
        #pragma arguments
        float phaseA;
        float phaseB;
        float phaseC;
        #pragma body
        float x = _geometry.position.x;
        float z = _geometry.position.z;
        float a = x*0.56 + z*0.32 + phaseA;
        float b = x*0.81 - z*1.22 + phaseB;
        float d = z*2.35 + x*1.43 + phaseC;
        _geometry.position.y += 0.20*sin(a)+0.095*sin(b)+0.038*sin(d);
        _geometry.position.x += 0.09*cos(a);
        _geometry.normal = normalize(float3(-0.112*cos(a)-0.077*cos(b)-0.054*cos(d),1.0,-0.064*cos(a)+0.116*cos(b)-0.089*cos(d)));
        """,.surface:"""
        float rim=pow(1.0-abs(dot(normalize(_surface.normal),normalize(_surface.view))),3.0);
        float2 uv=_surface.diffuseTexcoord*140.0;
        float gleam=sin(uv.x*2.0+scn_frame.time+sin(uv.y*1.7))*sin(uv.y*3.7+scn_frame.time);
        _surface.diffuse.rgb=mix(float3(0.01,0.26,0.34),float3(0.14,0.53,0.75),rim);
        _surface.emission.rgb+=float3(0.14,0.28,0.33)*(rim+smoothstep(0.90,1.0,gleam));
        """]
        return root
    }

    // Batch branching colonies per pigment so polyps do not become scene nodes.
    static func corals(_ root:SCNNode,_ tile:Patch,_ random:()->Float) {
        let colors:[UIColor]=tile.Floor[40]>65 ? [.cyan,.systemIndigo,.systemMint] : [.systemPink,.systemOrange,.systemTeal]
        for pigment in 0..<3 {
            var v=[SCNVector3](),normals=[SCNVector3](),ix=[Int32]()
            func limb(_ start:V,_ direction:V,_ radius:Float,_ level:Int) {
                let end=start+direction
                let axis=simd_normalize(direction)
                let x=simd_normalize(simd_cross(axis,V(0,0,1))),z=simd_cross(x,axis)
                let base=Int32(v.count)
                for j in 0..<5 {
                    let a=Float(j)*1.256637
                    let n=x*cos(a)+z*sin(a)
                    v.append(SCNVector3(start+n*radius))
                    v.append(SCNVector3(end+n*radius*(level==0 ? 0.12:0.72)))
                    normals += [SCNVector3(n),SCNVector3(n)]
                    let b=base+Int32(j*2),c=base+Int32((j+1)%5*2)
                    ix += [b,c,b+1,c,c+1,b+1]
                }
                guard level>0 else{return}
                for side:Float in [-1,1] {
                    let length=simd_length(direction)
                    let fan=V(side*(0.31+random()*0.5),0.39+random()*0.46,(random()-0.5)*0.7)
                    limb(end,simd_normalize(axis*0.38+fan)*length*0.75,radius*0.69,level-1)
                }
            }
            for i in 0..<20 {
                var x=random()*58-29,z=random()*58-29
                if i<5 {x=(random()-0.5)*24;z = -5-random()*11}
                let y=Float(-tile.bottom(Double(x)+Double(tile.X*64),Double(z)+Double(tile.Z*64)))
                let size=0.3+random()*1.05
                limb(V(x,y-0.25,z),V(0.18,size,0),size*0.19,3)
            }
            let g=SCNGeometry(sources:[SCNGeometrySource(vertices:v),SCNGeometrySource(normals:normals)],elements:[SCNGeometryElement(indices:ix,primitiveType:.triangles)])
            art.part(root,g,colors[pigment],glow:tile.Floor[40]>65 ? 0.6:0.23)
        }
    }

    static func shaftTexture()->UIImage {
        let fmt=UIGraphicsImageRendererFormat()
        fmt.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:256,height:256),format:fmt).image { b in
            let c=b.cgContext
            for j in 0..<26 {
                let x=CGFloat((j*89)%245)
                let tint=UIColor(red:0.38,green:0.89,blue:1,alpha:j%5==0 ? 0.085:0.029)
                c.saveGState()
                c.move(to:CGPoint(x:x,y:0))
                c.addLine(to:CGPoint(x:x+CGFloat(j%9+2),y:0))
                c.addLine(to:CGPoint(x:x-66,y:256))
                c.addLine(to:CGPoint(x:x-89,y:256))
                c.closePath();c.clip()
                c.drawLinearGradient(CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[tint.withAlphaComponent(0).cgColor,tint.cgColor,tint.withAlphaComponent(0).cgColor] as CFArray,locations:[0,0.38,1])!,start:.zero,end:CGPoint(x:0,y:246),options:[])
                c.restoreGState()
            }
        }
    }

    static func patch(_ a:Patch)->SCNNode {
        let root=SCNNode()
        let g=art.grid(8,8){u,v in
            V(u*64-32,-Float(a.Floor[Int(v*8)*9+Int(u*8)]),v*64-32)
        }
        let hue=CGFloat(a.Seed%100)*0.001
        let rock=UIColor(hue:0.46+hue,saturation:0.66,brightness:0.52,alpha:1)
        art.part(root,g,rock)
        g.shaderModifiers=[.surface:"""
        float2 p = _surface.diffuseTexcoord*41.0;
        float f=sin(p.x*1.8+sin(p.y*2.7+scn_frame.time*0.44))+cos(p.y*2.2+cos(p.x*1.55+scn_frame.time*0.57));
        float web = pow(max(0.0,1.0-abs(f)),6.0);
        _surface.diffuse.rgb *= 0.76+0.24*sin(p.x+sin(p.y))+web*0.82;
        """]
        var seed=UInt64(a.Seed)
        func random()->Float {
            seed=seed &* 6364136223846793005 &+ 1
            return Float(seed>>40)/16777216
        }
        for i in 0..<30 {
            let x=random()*60-30,z=random()*60-30
            if hypot(x,z)<5 {continue}
            let y=Float(-a.bottom(Double(x)+Double(a.X*64),Double(z)+Double(a.Z*64)))
            let r=0.45+random()*2.7
            let geom=SCNSphere(radius:1)
            geom.isGeodesic=true
            geom.segmentCount=8
            let n=art.part(root,geom,rock,V(x,y-0.6,z),V(r,0.5+r*random(),r*1.2))
            n.eulerAngles.y=random()*6.28
            if i%3==0 {
                let color=UIColor(hue:CGFloat(random()),saturation:0.8,brightness:0.93,alpha:1)
                for j in 0..<5 {
                    let branch=art.oval(n,color,V(0,1,0),V(0.085,0.55+random()*0.5,0.085),0.27)
                    branch.eulerAngles=SCNVector3(random(),0,Float(j-2)*0.48)
                }
            }
        }
        corals(root,a,random)
        if a.Drive != nil {
            let recorder=SCNNode()
            recorder.name="recorder"
            recorder.simdPosition=V(0,-Float(a.Floor[40])+1,0)
            root.addChildNode(recorder)
            art.part(recorder,SCNBox(width:1.6,height:0.88,length:0.98,chamferRadius:0.1),.orange,glow:0.35)
            for i:Float in [-0.5,0.5] {
                art.part(recorder,SCNBox(width:0.18,height:0.93,length:1.03,chamferRadius:0.05),.darkGray,V(i,0,0))
            }
            art.oval(recorder,.yellow,V(0,0.54,0),V(repeating:0.16),2)
            let ring=art.part(recorder,SCNTorus(ringRadius:1.3,pipeRadius:0.038),.yellow,V(0,1,0),glow:1.7)
            ring.runAction(.repeatForever(.sequence([.moveBy(x:0,y:3,z:0,duration:2),.moveBy(x:0,y:-3,z:0,duration:0)])))
        }
        return root
    }
}
