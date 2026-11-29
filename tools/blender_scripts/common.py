"""Shared helpers for the Blender model scripts.

Used by the other scripts in this folder, which add this folder to sys.path
and then `import common`. Run them headless, for example:

    Blender -b --factory-startup --python tools/blender_scripts/bridge_parts.py

Conventions used everywhere:
  * 1 Blender unit = 1 meter (real-world scale).
  * Textures are mapped in meters: a "tile size" of 0.5 means one copy of the
    texture covers 0.5 m x 0.5 m, so it never stretches on long parts.
    Poly Haven publishes each texture's real-world size; fetch_textures.py
    saves it to assets/textures/<id>/info.json and tile_size() reads it.
"""

import json
import math
import os
import random
import struct
import zlib

import bpy
import bmesh
from mathutils import Vector

# --- Project folders ----------------------------------------------------------
PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TEXTURE_DIR = os.path.join(PROJECT_ROOT, "assets", "textures")
MODEL_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "bridge")


# --- Scene --------------------------------------------------------------------
def clear_scene():
    """Delete every object, mesh, material and image so each part starts clean."""
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for collection in (bpy.data.meshes, bpy.data.materials, bpy.data.images):
        for item in list(collection):
            collection.remove(item)


# --- Materials ----------------------------------------------------------------
def _load_image(asset_id, map_name, is_color):
    """Load assets/textures/<id>/<id>_<map>_1k.jpg, marking the color space."""
    path = os.path.join(TEXTURE_DIR, asset_id, f"{asset_id}_{map_name}_1k.jpg")
    image = bpy.data.images.load(path)
    image.colorspace_settings.name = "sRGB" if is_color else "Non-Color"
    return image


def tile_size(asset_id, fallback):
    """Real-world size in meters of one copy of a texture.

    Read from assets/textures/<id>/info.json (written by fetch_textures.py).
    If that file is missing, use `fallback` instead.
    """
    path = os.path.join(TEXTURE_DIR, asset_id, "info.json")
    try:
        with open(path) as f:
            return float(json.load(f)["tile_size_m"])
    except (OSError, KeyError, ValueError):
        return fallback


def uv_offset(seed_name):
    """A repeatable pseudo-random (u, v) shift, in tiles, for one part.

    Seeded from the part's name, so rerunning gives identical models, but
    different parts start on different spots of the texture (no two beams
    begin on the same knot).
    """
    rng = random.Random(zlib.crc32(seed_name.encode()))
    return rng.random(), rng.random()


def make_material(asset_id, double_sided=False, arm=False):
    """Build a Principled BSDF material from a texture folder.

    double_sided=False turns on backface culling (glTF "doubleSided": false):
    closed meshes never show their insides, which is cheaper to draw.

    Needs <id>_diff_1k.jpg, <id>_nor_gl_1k.jpg and <id>_rough_1k.jpg
    (see fetch_textures.py). Poly Haven *models* (rocks.py) ship one packed
    "arm" map instead of a roughness map: pass arm=True and the roughness
    (green channel) and metalness (blue channel) are read from <id>_arm_1k.jpg. Nodes are found by type, never by name,
    because node names change with the Blender UI language.
    """
    material = bpy.data.materials.new(asset_id)
    material.use_backface_culling = not double_sided
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")

    def image_node(map_name, is_color):
        node = nodes.new("ShaderNodeTexImage")
        node.image = _load_image(asset_id, map_name, is_color)
        return node

    diffuse = image_node("diff", True)
    roughness = image_node("arm" if arm else "rough", False)
    normal_image = image_node("nor_gl", False)
    normal_map = nodes.new("ShaderNodeNormalMap")  # turns the image into a normal

    links.new(diffuse.outputs["Color"], bsdf.inputs["Base Color"])
    if arm:
        # arm = Ambient occlusion (R), Roughness (G), Metalness (B)
        split = nodes.new("ShaderNodeSeparateColor")
        links.new(roughness.outputs["Color"], split.inputs["Color"])
        links.new(split.outputs["Green"], bsdf.inputs["Roughness"])
        links.new(split.outputs["Blue"], bsdf.inputs["Metallic"])
    else:
        links.new(roughness.outputs["Color"], bsdf.inputs["Roughness"])
    links.new(normal_image.outputs["Color"], normal_map.inputs["Color"])
    links.new(normal_map.outputs["Normal"], bsdf.inputs["Normal"])
    return material


def make_plain_material(name, color, roughness=0.5):
    """A material with a single color and no texture (dark glass, water...).

    color is (r, g, b) in linear 0..1. Single sided, like make_material.
    """
    material = bpy.data.materials.new(name)
    material.use_backface_culling = True
    bsdf = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    return material


# --- Mesh building ------------------------------------------------------------
def make_box_bmesh(size_x, size_y, size_z):
    """A box centered on the origin (so the object origin is its center)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for vert in bm.verts:
        vert.co.x *= size_x
        vert.co.y *= size_y
        vert.co.z *= size_z
    return bm


def bevel_all_edges(bm, width):
    """Round off every edge with a tiny 1-segment bevel (catches light nicely)."""
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=width, segments=1,
                    affect="EDGES")


def apply_box_uvs(bm, tile_size, grain_axis=0, seed_name=None, faces=None):
    """Real-world box UV projection: 1 texture tile = tile_size meters.

    Each face is projected along its dominant normal axis (like a cube
    projection). Because UVs are plain meters / tile_size, a 6 m beam gets
    6 / tile_size repeats instead of one stretched image.

    grain_axis: 0 = X, 1 = Y, 2 = Z. The texture's grain runs along its V
    direction, so we point V along this model axis on the faces that contain it.
    seed_name: if given, shift the UVs by a repeatable random amount (see uv_offset).
    faces: only these faces (default: every face), so one mesh can mix materials.
    """
    uv_layer = bm.loops.layers.uv.verify()
    offset_u, offset_v = uv_offset(seed_name) if seed_name else (0.0, 0.0)
    for face in (faces if faces is not None else bm.faces):
        n = face.normal
        dominant = max(range(3), key=lambda i: abs(n[i]))
        a, b = [i for i in range(3) if i != dominant]  # the two in-plane axes
        # Put the grain axis on V. End grain faces (no grain axis) keep a, b.
        u_axis, v_axis = (b, a) if grain_axis == a else (a, b)
        for loop in face.loops:
            co = loop.vert.co
            loop[uv_layer].uv = (co[u_axis] / tile_size + offset_u,
                                 co[v_axis] / tile_size + offset_v)


def apply_slope_uvs(bm, tile_size, seed_name=None, faces=None):
    """Real-world UVs for faces that slope around the X axis (gable roofs).

    U runs along X (the ridge). V runs "up the slope": the in-plane direction
    perpendicular to X, pointing upward. Rows of tiles therefore stay parallel
    to the ridge and never skew. Faces facing along X (the gable ends of a roof
    slab) are mapped from the side (U = Y, V = Z).
    """
    uv_layer = bm.loops.layers.uv.verify()
    offset_u, offset_v = uv_offset(seed_name) if seed_name else (0.0, 0.0)
    for face in (faces if faces is not None else bm.faces):
        n = face.normal
        if abs(n.x) <= 0.7:
            v_dir = n.cross(Vector((1, 0, 0))).normalized()
            if v_dir.z < -1e-6 or (abs(v_dir.z) <= 1e-6 and v_dir.y < 0):
                v_dir = -v_dir
        for loop in face.loops:
            co = loop.vert.co
            if abs(n.x) > 0.7:
                u, v = co.y, co.z
            else:
                u, v = co.x, co.dot(v_dir)
            loop[uv_layer].uv = (u / tile_size + offset_u, v / tile_size + offset_v)


def build_tube(points, radii, sides, tile_size, ref_axis=(0, 0, 1), seed_name=None):
    """Sweep a round cross-section along a path. Returns a bmesh.

    points:   list of Vector, the center line of the tube
    radii:    one radius per point (lets us taper a log)
    sides:    number of sides around (6 = rope, 8 = log)
    tile_size: texture tile size in meters (UVs are in real meters)
    ref_axis: any direction not parallel to the path, used to orient the rings
    seed_name: shift the UVs by a repeatable random amount (see uv_offset)

    The side faces share the vertices of each ring, so smooth shading blends
    their normals into a round surface. The two end caps get their own
    vertices, so the cap edge stays sharp. UVs: U goes around the tube, V goes
    along it (texture grain follows the tube).
    """
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    ref = Vector(ref_axis)
    offset_u, offset_v = uv_offset(seed_name) if seed_name else (0.0, 0.0)

    # Build one ring of vertices per path point, once, and reuse it.
    rings = []        # rings[i][s] is a BMVert
    frames = []       # (side_a, side_b): the two axes perpendicular to the path
    distances = []    # how far along the path each ring is (for V)
    distance = 0.0
    for i, (p, r) in enumerate(zip(points, radii)):
        if i > 0:
            distance += (p - points[i - 1]).length
        distances.append(distance)
        # Path direction at this point
        t = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
        side_a = t.cross(ref).normalized()
        side_b = t.cross(side_a).normalized()
        frames.append((side_a, side_b))
        ring = []
        for s in range(sides):
            angle = 2.0 * math.pi * s / sides
            ring.append(bm.verts.new(p + r * (math.cos(angle) * side_a
                                              + math.sin(angle) * side_b)))
        rings.append(ring)

    # Side faces. U = distance around the (average) circumference.
    for i in range(len(rings) - 1):
        circumference = 2.0 * math.pi * (radii[i] + radii[i + 1]) / 2.0
        for s in range(sides):
            s2 = (s + 1) % sides
            face = bm.faces.new([rings[i][s], rings[i][s2], rings[i + 1][s2], rings[i + 1][s]])
            face.smooth = True
            # Use s + 1 (not s2) so the last face doesn't wrap U back to 0.
            u0, u1 = s / sides * circumference, (s + 1) / sides * circumference
            v0, v1 = distances[i], distances[i + 1]
            uvs = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
            for loop, (u, v) in zip(face.loops, uvs):
                loop[uv_layer].uv = (u / tile_size + offset_u, v / tile_size + offset_v)

    # End caps: copies of the end rings. Their UVs are a flat top-down view,
    # measured along the two axes perpendicular to the path.
    for index, flip in ((0, True), (len(rings) - 1, False)):
        side_a, side_b = frames[index]
        center = points[index]
        ring = rings[index]
        face = bm.faces.new([bm.verts.new(v.co) for v in (reversed(ring) if flip else ring)])
        for loop in face.loops:
            offset = loop.vert.co - center
            loop[uv_layer].uv = (offset.dot(side_a) / tile_size + offset_u,
                                 offset.dot(side_b) / tile_size + offset_v)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def bmesh_to_object(bm, name, material, smooth=False):
    """Turn a bmesh into a scene object with a material. Frees the bmesh."""
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(material)
    for polygon in mesh.polygons:
        polygon.use_smooth = smooth
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


# --- Reporting and export -------------------------------------------------------
def triangle_count(obj):
    """Number of triangles after modifiers are applied."""
    mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    mesh.calc_loop_triangles()
    count = len(mesh.loop_triangles)
    obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh_clear()
    return count


def _drop_duplicate_image_data(path):
    """Remove the leftover embedded copy of each externally referenced image.

    With export_keep_originals the exporter writes the image as a file URI
    but also keeps its bytes inside the .glb. Godot warns about images that
    have both, so we cut the unused bytes out of the file here.

    This is a workaround for the glTF-Blender-IO exporter in Blender 5.3 and
    expects its layout: a 12 byte header, a JSON chunk, then one BIN chunk.
    Anything else raises an error instead of writing a broken file.
    """
    with open(path, "rb") as f:
        data = f.read()
    magic, version, _total = struct.unpack_from("<4sII", data, 0)
    json_len, json_type = struct.unpack_from("<II", data, 12)
    if magic != b"glTF" or version != 2 or json_type != 0x4E4F534A:  # "JSON"
        raise RuntimeError(f"{path}: not the glTF 2.0 .glb layout we expect")
    doc = json.loads(data[20:20 + json_len])
    bin_header = 20 + json_len
    bin_len, bin_type = struct.unpack_from("<II", data, bin_header)
    if bin_type != 0x004E4942:  # "BIN\0"
        raise RuntimeError(f"{path}: second chunk is not a BIN chunk")
    binary = data[bin_header + 8:bin_header + 8 + bin_len]

    # Buffer views that only exist to hold those image copies
    image_views = {img.pop("bufferView") for img in doc.get("images", [])
                   if "uri" in img and "bufferView" in img}
    if not image_views:
        return
    # Cut those views out of the binary and renumber the rest. (With several
    # materials, mesh data and image copies are interleaved, so they are not
    # always at the end.)
    views = doc["bufferViews"]
    new_views, new_binary, new_index = [], bytearray(), {}
    for old_i, view in enumerate(views):
        if old_i in image_views:
            continue
        start = view.get("byteOffset", 0)
        new_binary += b"\0" * (-len(new_binary) % 4)   # keep every view 4-byte aligned
        new_index[old_i] = len(new_views)
        view = dict(view, byteOffset=len(new_binary))
        new_binary += binary[start:start + view["byteLength"]]
        new_views.append(view)
    for accessor in doc.get("accessors", []):
        if "bufferView" in accessor:
            accessor["bufferView"] = new_index[accessor["bufferView"]]
    doc["bufferViews"] = new_views
    doc["buffers"][0]["byteLength"] = len(new_binary)
    binary = bytes(new_binary)

    json_bytes = json.dumps(doc, separators=(",", ":")).encode()
    json_bytes += b" " * (-len(json_bytes) % 4)   # chunks are 4-byte aligned
    binary += b"\0" * (-len(binary) % 4)
    total = 12 + 8 + len(json_bytes) + 8 + len(binary)
    # Write to a temporary file first so a crash can't leave a half-written .glb.
    temp_path = path + ".tmp"
    with open(temp_path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total))
        f.write(struct.pack("<I4s", len(json_bytes), b"JSON") + json_bytes)
        f.write(struct.pack("<I4s", len(binary), b"BIN\0") + binary)
    os.replace(temp_path, path)


def export_glb(obj, name, model_dir=None):
    """Export one object to <model_dir>/<name>.glb and print a summary.

    model_dir defaults to assets/models/bridge. Returns the file path.
    """
    model_dir = model_dir or MODEL_DIR
    os.makedirs(model_dir, exist_ok=True)
    path = os.path.join(model_dir, f"{name}.glb")

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",     # one binary file (textures stay external, see below)
        use_selection=True,      # only this object
        export_apply=True,       # apply modifiers
        export_yup=True,         # Godot is Y-up (this is the default)
        export_materials="EXPORT",
        # Reference the shared texture files (../../textures/...) instead of
        # embedding copies: one texture set for all models keeps the repo small.
        export_keep_originals=True,
    )
    _drop_duplicate_image_data(path)
    d = obj.dimensions
    print(f"EXPORTED {name}.glb  size(m) X={d.x:.3f} Y={d.y:.3f} Z={d.z:.3f}  "
          f"tris={triangle_count(obj)}  bytes={os.path.getsize(path)}")
    return path
