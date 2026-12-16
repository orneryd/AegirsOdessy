## Pelagic ocean demo

Open **⋯ → Pelagic · 3D ocean** and confirm creation. The original Reef
expedition remains separate. Drag horizontally to turn and vertically to aim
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
Enabling Heimdall in the log sends one fictional prompt per chosen question
to the configured provider, which may be remote. A failed reply leaves the
current page intact. Choose a local reply to continue without a model.

### How it works

The iPhone creates an isolated ocean database with a stable seed, a pilot
checkpoint, and 64 m patches stored by signed grid coordinates. A moving
three-by-three window bounds the rendered terrain. Saved patches accumulate
on disk as you explore. Deleting the ocean through the confirmation menu
removes that database. The phone uses the same catalog identity guard as
Galaxy and Reef. Only ocean databases opt out of BM25 and vector search.
Game nodes also carry the embedding skip marker. Direct node IDs handle
spatial lookups. LEADS_TO edges link recovered recorders to their destinations.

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

Run `go test -tags nolocalllm ./pkg/ioshost -run TestOcean -count=1` for
disk-backed save, dialogue, signal, search and tile seam checks. In the
simulator, verify that the sub surfaces and dives, that swimming crosses a
patch boundary without gaps, and that the three animal poses animate without
distorted joints. Check the SceneKit log for runtime shader failures.
