"""Download Poly Haven rock models, shrink them and export them as .glb.

Run from the project root:

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
        --python tools/blender_scripts/rocks.py

Output: assets/models/village/rock_a.glb, rock_b.glb, boulder.glb
Downloads go to tools/blender_scripts/.cache/ (git-ignored). Their 1K textures
are copied to assets/textures/<id>/ and referenced from the .glb, like every
other model. Credits are written to docs/CREDITS.md (models section).

Steps for each rock: import the Poly Haven glTF, join its parts, reduce it to
a low triangle count (Decimate modifier), scale it to a real-world size, move
the origin to the bottom centre, then export.
"""

import os
import shutil
import sys

import bmesh
import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import common  # noqa: E402
import fetch_textures as fetch  # noqa: E402  (plain Python: downloads + credits)

CACHE_DIR = os.path.join(HERE, ".cache")
OUTPUT_DIR = os.path.join(common.PROJECT_ROOT, "assets", "models", "village")

# output name -> (Poly Haven id, target triangles, largest dimension in meters, credit text)
ROCKS = {
    "rock_a": ("rock_07", 800, 0.6, "Village: small rock"),
    "rock_b": ("rock_09", 800, 1.0, "Village: medium rock"),
    "boulder": ("boulder_01", 1500, 2.0, "Village: large boulder"),
}


def download_model(asset_id):
    """Download the 1K glTF, its .bin and textures into the cache. Returns the .gltf path."""
    folder = os.path.join(CACHE_DIR, asset_id)
    files = fetch.get_json(f"{fetch.API}/files/{asset_id}")["gltf"]["1k"]["gltf"]
    targets = {f"{asset_id}_1k.gltf": files["url"]}
    targets.update({name: info["url"] for name, info in files["include"].items()})
    for name, url in targets.items():
        path = os.path.join(folder, name)
        if os.path.exists(path):
            continue
        os.makedirs(os.path.dirname(path), exist_ok=True)
        print(f"  download {os.path.relpath(path, common.PROJECT_ROOT)}")
        fetch.download(url, path)
    return os.path.join(folder, f"{asset_id}_1k.gltf")


def copy_textures(asset_id):
    """Copy the model's 1K textures to assets/textures/<id>/ (shared texture folder)."""
    target = os.path.join(common.TEXTURE_DIR, asset_id)
    os.makedirs(target, exist_ok=True)
    source = os.path.join(CACHE_DIR, asset_id, "textures")
    for name in os.listdir(source):
        shutil.copyfile(os.path.join(source, name), os.path.join(target, name))


def import_rock(gltf_path):
    """Import a glTF and return its meshes joined into one object, transforms applied."""
    bpy.ops.import_scene.gltf(filepath=gltf_path)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.parent = None
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return obj


def decimate(obj, target_tris):
    """Reduce the mesh to about target_tris triangles (keeps the UVs).

    One pass can stop early on very dense meshes (UV seams block some
    collapses), so we repeat until we are close to the target.
    """
    # The glTF importer splits vertices at every UV seam and sharp normal, and
    # Decimate cannot collapse across those splits. Weld them first (the UVs
    # are stored per corner, so they survive).
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(obj.data)
    bm.free()
    for _ in range(6):
        current = common.triangle_count(obj)
        if current <= target_tris * 1.1:
            break
        mod = obj.modifiers.new("Decimate", "DECIMATE")
        mod.ratio = max(0.01, target_tris / current)
        bpy.ops.object.modifier_apply(modifier=mod.name)


def scale_and_place(obj, largest):
    """Scale so the largest dimension is `largest` m, origin at the bottom centre."""
    obj.scale *= largest / max(obj.dimensions)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    corners = [obj.matrix_world @ v.co for v in obj.data.vertices]
    cx = (min(c.x for c in corners) + max(c.x for c in corners)) / 2
    cy = (min(c.y for c in corners) + max(c.y for c in corners)) / 2
    bottom = min(c.z for c in corners)
    for v in obj.data.vertices:
        v.co.x -= cx
        v.co.y -= cy
        v.co.z -= bottom
    obj.location = (0, 0, 0)


def main():
    credits = []
    for name, (asset_id, tris, size, use) in ROCKS.items():
        print(name, asset_id)
        gltf = download_model(asset_id)
        copy_textures(asset_id)
        common.clear_scene()
        obj = import_rock(gltf)
        decimate(obj, tris)
        scale_and_place(obj, size)
        # Replace the imported material with ours: same textures, but external
        # references to assets/textures/<id>/ and single sided.
        obj.data.materials.clear()
        obj.data.materials.append(common.make_material(asset_id, arm=True))
        obj.name = name
        for polygon in obj.data.polygons:
            polygon.use_smooth = True
        common.export_glb(obj, name, OUTPUT_DIR)
        info = fetch.get_json(f"{fetch.API}/info/{asset_id}")
        credits.append((asset_id, f"{use} ({name}.glb)", list(info["authors"].keys())))
    fetch.write_credits(credits, kind="models")


main()
