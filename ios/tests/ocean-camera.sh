#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
source=ios/AegirsOdessy/OceanScene.swift
grep -q 'v.allowsCameraControl=false' "$source"
grep -q 'steer.maximumNumberOfTouches=1' "$source"
grep -q 'select.require(toFail:steer)' "$source"
{
echo 'import SceneKit'
sed -n '/^struct Helm:/,/^}/p' ios/AegirsOdessy/Ocean.swift
sed -n '/^struct AegirsOdessySteering {/,/^}/p' "$source"
sed -n '/^struct AegirsOdessyCamera {/,/^}/p' "$source"
cat <<'SWIFT'
let rig=SCNNode(), hull=SCNNode(), camera=SCNNode()
rig.addChildNode(camera)
rig.addChildNode(hull)
var chase=AegirsOdessyCamera()
for degrees in [81, 0, 90, 180, 270, 359, 0, -90, -181] {
    let heading=Float(degrees)*Float.pi/180
    rig.simdEulerAngles=SIMD3(0,-heading,0)
    rig.simdPosition=SIMD3(12,-14,-23)
    hull.simdEulerAngles=SIMD3(0.24,0,-0.36)
    for gap:Float in [7,1.5,0,-5,7] {
        chase.place(camera,dt:1/60){ _ in gap }
        let forward=camera.simdWorldFront
        let axis=simd_normalize(SIMD2(forward.x,forward.z))
        precondition(simd_length(axis-SIMD2(sin(heading),-cos(heading)))<0.0001)
        precondition(abs(camera.simdWorldRight.y)<0.0001)
        precondition(camera.simdPosition.x==0 && camera.simdPosition.z>3)
        precondition(abs(forward.y+0.057)<0.002)
        if gap == -5 { precondition(camera.simdPosition.z<4) }
    }
}
for _ in 0..<120 { chase.place(camera,dt:1/60){ _ in 100 } }
precondition(abs(camera.simdPosition.z-cos(Float(0.21))*7.6)<0.001)
var steering=AegirsOdessySteering(), pilot=Helm(Depth:20)
steering.drag(dx:150,dy:90,pilot:&pilot)
precondition(pilot.Yaw>0 && steering.pitch<0 && pilot.Depth==20 && pilot.X==0)
let start=pilot
steering.advance(&pilot,meters:5)
precondition(pilot.X>0 && pilot.Z<0 && pilot.Depth>20)
steering.advance(&pilot,meters:-5)
precondition(abs(pilot.X)+abs(pilot.Z)+abs(pilot.Depth-start.Depth)<1e-8)
for dy:Double in [-3000,3000,100,-50,300] {
    steering.drag(dx:600,dy:dy,pilot:&pilot)
    precondition(abs(steering.pitch)<=Double.pi/3 && abs(pilot.Yaw)<2*Double.pi)
    rig.simdEulerAngles=SIMD3(0,-Float(pilot.Yaw),0)
    for _ in 0..<120 {chase.place(camera,dt:1/60,pitch:Float(steering.pitch)){_ in 100}}
    let f=camera.simdWorldFront
    precondition(abs(camera.simdWorldRight.y)<0.0001)
    precondition(abs(f.y-sin(Float(steering.pitch)-0.057))<0.002)
    precondition(simd_length(simd_normalize(SIMD2(f.x,f.z))-SIMD2(Float(sin(pilot.Yaw)),Float(-cos(pilot.Yaw))))<0.001)
}
chase.place(camera,dt:1/60,pitch:1){_ in 1.5}
precondition(camera.simdPosition.y >= -0.751 && abs(camera.simdWorldRight.y)<0.0001)
print("Ægir’s Odessy camera heading, leveling, ridge clearance and return passed")
SWIFT
} >"$work/main.swift"
swift "$work/main.swift"
