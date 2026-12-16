<p align="center"><img src="ios/Assets.xcassets/Emblem.imageset/AegirsOdessy.png" width="220" alt="A yellow submarine beneath a manta ray"></p>

# Ægir’s Odessy

**An iPhone game by Ornery Development**

Pilot a submersible through a procedural ocean. Study its wildlife and follow
recovered black boxes to rare sightings. Play offline without an account.

## Your voyages

Select **New voyage**, name the save, and accept, shuffle or enter a numeric
seed. A seed can be any unsigned 64-bit integer, including zero. Each voyage
has a separate graph. The same seed reproduces terrain and species templates
while your pilot, discoveries, and investigations start fresh.

Tap a saved voyage to resume it. Its **⋯** menu lets you rename it, copy the
seed, start a fresh voyage with that seed, or confirm permanent deletion.
Use the back arrow to save and exit. Saves live in this app's local
Application Support directory. Removing the app removes its local saves.
The earlier NornicPhone demo and this game have separate sandboxes.

## Controls

Drag horizontally to turn and vertically to aim
up or down (up to 60°). Hold Go or Reverse to travel along that heading.
Release to hover and pinch to zoom. Roll stays level. Choose **⋯ → Level pitch**
to travel horizontally again. Pitch resets when you reopen the voyage.
The camera stays level behind the sub as it turns, dives and recovers recorders. The hull takes no damage. Sonar lists nearby contacts and their sizes.

Approach gently. Moving toward fish faster than 4 m/s within 12 m can
scatter them. Tap a contact in the water or on sonar and keep it on screen
within 15 m for two seconds while the spotlight narrows. Losing the lock
cancels the scan. Close the distance and tap again.

A successful scan pauses the dive. Drag to rotate the specimen and tap a
field guide fact or search across the nine loaded patches. The guide combines
fictional species notes with saved habitat and specimen data. Predicted
contacts still need a scan. **Track** resumes the dive with a compass bearing,
horizontal distance and depth. **Near** estimates the location when a live
position is unavailable. Tap the bearing to clear it. Recorder progress is
separate.

The first recorder is directly below the starting position. Approach within
12 m and tap the amber signal to recover it. Tap the new signal to read the
log, steer toward its bearing, and scan the rare contact. A completed log
lets you resume searching for other recorders. Local fragments are the default.

The optional **AI narrator** in a recorder can use Apple Intelligence on a
supported device or an OpenAI-compatible HTTPS provider. Enter the API base
URL (including the version path), model ID and key. The key is stored in the
iPhone Keychain for that endpoint. When remote narration is enabled the
selected question and fictional story context are sent to the provider.
Each choice requests one response. Turn it off to use local fragments.

## Build

Use Apple Silicon, Xcode with the iOS 26.1 SDK, and Go 1.27.4. The Go bridge
links the released NornicDB storage package directly. The game runs without
a NornicDB server or checkout. Build the matching native archive before
building in Xcode and repeat after Go changes.

~~~sh
./build-go.sh simulator
./build-go.sh device
open ios/AegirsOdessy.xcodeproj
~~~

Select AegirsOdessy, your device, and a signing team for the app ID
com.orneryd.AegirsOdessy. For an unsigned simulator build with a booted iPhone,
run the following from the repository root.

~~~sh
xcodebuild -project ios/AegirsOdessy.xcodeproj -scheme AegirsOdessy -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 -derivedDataPath /tmp/aegirsodessy build
xcrun simctl install booted /tmp/aegirsodessy/Build/Products/Debug-iphonesimulator/AegirsOdessy.app
xcrun simctl launch booted com.orneryd.AegirsOdessy
~~~

## Tests

~~~sh
go test -race -count=1 -cover ./...
go vet ./...
bash ios/tests/ocean-camera.sh
bash ios/tests/ocean-survey.sh
~~~

Install the simulator build first. Run the UI test against the same simulator
with its UDID in SIMULATOR_ID. Tests use an isolated temporary save directory.

~~~sh
xcodebuild -project ios/tests/VoyageUI.xcodeproj -scheme VoyageUI \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO test
~~~

## Persistence

Each UUID folder holds a manifest and a disk-backed NornicDB graph. Direct
node reads avoid full-text and vector indexes. The renderer streams a
three-by-three window of 64 m tiles. Each recovered recorder links to its
destination through a LEADS_TO relationship.

NornicDB stores terrain samples, population templates, scan flags, recorder
history and active route. Movement checkpoints occur about every three seconds
and on pause. Visual phases such as tail beats, schools and wave ripples
resume procedurally. No model runs in the frame or terrain generation loops.
The simulation owns route validity and selects sightings before calling the
writer. This adapts the environment feedback idea in
[Voyager](https://arxiv.org/abs/2305.16291) and bounded contextual recall
from [Generative Agents](https://arxiv.org/abs/2304.03442).
The writer gets the current page, question and confirmed sighting. Its output
can supply prose and two choices. The game rejects malformed or repeated
fragments and never evaluates generated commands.

### Art sources and regeneration

Shark, manta ray and whale swim poses are adapted from the April 2018
[Quaternius Animated Fish Pack](https://quaternius.com/packs/animatedfish.html)
under [CC0](https://creativecommons.org/publicdomain/zero/1.0/).
The [GLB conversions](https://github.com/trebeljahr/quaternius-showcase/tree/main/public/glb/fish_pack)
are Shark.glb, Manta_ray.glb and Whale.glb. Their checksums are pinned in
`bake-ocean.py`. With Python 3.11, bpy 4.3.0 and NumPy 1.26.4, run
`python ios/bake-ocean.py /path/to/fish_pack` from the repository root.
The checked-in Swimmers.plist contains twelve sampled poses per model in
unit-length coordinates. The renderer varies scale, pigment and playback
speed. Other animals and marine plants use procedural meshes. No purchased
source assets or licensed commercial packages are included.

The app icon and loading illustration were generated for Ægir’s Odessy.
The original game code was extracted from orneryd/NornicDB at
a3f759a0e under the [NornicDB MIT license](NornicDB-LICENSE.md).
The original-iphone-explorers tag preserves the earlier Reef prototype
and pre-extraction game sources for reference.

## License

Ægir’s Odessy is released under the [MIT License](LICENSE).
The [NornicDB copyright notice](NornicDB-LICENSE.md) applies to the inherited
code. The Quaternius assets described above remain under CC0.
