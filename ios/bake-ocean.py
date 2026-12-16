"""Bake Quaternius CC0 swimming loops with Blender 4.3 (bpy 4.3, NumPy 1.26).

Pass a directory with the GLBs listed in ios/README.md. Only evaluated
world-space meshes are shipped. No Python or Blender runtime is required.
"""
import hashlib
from pathlib import Path
import plistlib
import struct
import sys

import bpy

SOURCES = {
    "Shark": "6d5cf3cd7ea749583b622a306cfcae4de85432efcc74a1ec6f52e5430cf13aff",
    "Whale": "153d6814c67039378fce22d4c347ed35d7febf2bedac866de91cf9b5dd7945f2",
    "Manta_ray": "32597a7752bac30dfceec15d2702e1fe4065f1f5cccc7ddd8e8196cb6fc2d51b",
}


def bake(path, digest):
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Unexpected source {path}")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path))
    scene = bpy.context.scene
    mesh, = [o for o in scene.objects if o.type == "MESH" and o.find_armature()]
    action, = bpy.data.actions
    start, end = action.frame_range
    frames = []
    for n in range(12):
        t = start + (end - start) * n / 12
        scene.frame_set(int(t), subframe=t - int(t))
        obj = mesh.evaluated_get(bpy.context.evaluated_depsgraph_get())
        data = obj.data
        points = [obj.matrix_world @ v.co for v in data.vertices]
        if not n:
            length = max(p.y for p in points) - min(p.y for p in points)
            data.calc_loop_triangles()
            faces = []
            for i, material in enumerate(data.materials):
                indices = [v for face in data.loop_triangles if face.material_index == i
                           for v in face.vertices]
                faces.append(dict(name=material.name, indices=struct.pack(f"<{len(indices)}H", *indices)))
        normal_matrix = obj.matrix_world.to_3x3().inverted().transposed()
        frame = bytearray()
        for pos, vertex in zip(points, data.vertices):
            p = pos / length
            a = (normal_matrix @ vertex.normal).normalized()
            frame.extend(struct.pack("<6f", -p.y, p.z, -p.x, -a.y, a.z, -a.x))
        frames.append(bytes(frame))
    assert len(set(frames)) > 6
    return dict(frames=frames, faces=faces, duration=(end - start) / scene.render.fps)


if __name__ == "__main__":
    source = Path(sys.argv[1]).resolve()
    models = {name: bake(source / (name + ".glb"), digest) for name, digest in SOURCES.items()}
    Path(__file__).with_name("Swimmers.plist").write_bytes(
        plistlib.dumps(models, fmt=plistlib.FMT_BINARY))
