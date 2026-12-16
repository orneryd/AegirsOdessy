#!/bin/bash
set -eu
cd "$(dirname "$0")/../AegirsOdessy"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
{
echo 'import Foundation
import simd'
sed -n '/^struct SeaLife/,/^struct OceanReply/{ /^struct OceanReply/!p; }' Ocean.swift
sed '/^import SwiftUI/,$d' OceanSurvey.swift
cat <<'TEST'
var lock = SurveyLock(id:"a")
precondition(lock.tick(1.9, range:15, visible:true) == .locking)
precondition(lock.tick(0.2, range:15.01, visible:true) == .lost)
precondition(lock.tick(2, range:8, visible:true) == .lost)
lock = SurveyLock(id:"b")
precondition(lock.tick(2, range:5, visible:false) == .lost)
lock = SurveyLock(id:"a")
precondition(lock.tick(1, range:9, visible:true) == .locking)
precondition(lock.tick(1, range:8, visible:true) == .complete)
var flight = Startle()
let p = SIMD3<Float>(0,0,-8)
for v:Float in [3,-9] {
    flight.move(p,velocity:SIMD3(0,0,-v),dt:0.05)
    precondition(flight.offset == .zero)
}
for _ in 0..<20 { flight.move(p,velocity:SIMD3(0,0,-9),dt:0.05) }
precondition(simd_length(p+flight.offset)>15)
for _ in 0..<160 { flight.move(p,velocity:.zero,dt:0.05) }
precondition(simd_length(flight.offset)<0.1)
let life = SeaLife(Name:"Amber tang",Kind:"fish",Rank:"Common",CM:24,Variant:1,Hue:0,X:0,Z:0,Depth:9,Scanned:false)
let entry = SurveyRecord(id:"a",life:life,habitat:"Shelf",position:SIMD3(-30,-9,-40),live:false)
precondition(entry.matches("ALGAE") && entry.matches("shelf") && !entry.matches("shark"))
precondition(entry.hint(Helm()).contains("50 m") && entry.hint(Helm()).contains("323°"))
let neighbor = SurveyRecord(id:"b",life:life,habitat:"Lagoon",position:SIMD3(0,-8,-6),live:true)
let catalog=[entry,neighbor]
precondition(entry.nearby(catalog,link:"Energy · Algae",query:"").map(\.id)==["b"])
precondition(entry.nearby(catalog,link:"Habitat · Shelf",query:"").isEmpty)
precondition(entry.nearby(catalog,link:nil,query:"lagoon").map(\.id)==["b"])
precondition(neighbor.distanceSquared(Helm()) == 100 && neighbor.hint(Helm()).hasPrefix("Live 0°"))
precondition(!neighbor.life.Scanned)
print("Survey checks passed")
TEST
} > "$tmp/main.swift"
swift "$tmp/main.swift"
