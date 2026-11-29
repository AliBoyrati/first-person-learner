"""Download CC0 PBR textures from Poly Haven (https://polyhaven.com).

Plain Python, standard library only. Run from the project root:

    python3 tools/blender_scripts/fetch_textures.py

For every texture id listed in TEXTURES it downloads three 1K JPG maps:
    <id>_diff_1k.jpg    colour (diffuse)
    <id>_nor_gl_1k.jpg  normal map, OpenGL convention (what Blender/Godot expect)
    <id>_rough_1k.jpg   roughness
into assets/textures/<id>/. Files that already exist are skipped.
It also saves info.json next to them (the texture's real-world size, which
common.py uses as the UV tile size) and updates the generated part of
docs/CREDITS.md using the author names from the API.
"""

import json
import os
import urllib.request

# --- Which textures to use (all verified to exist on Poly Haven) -------------
# id -> what we use it for
TEXTURES = {
    "rough_wood": "Sawn timber: beams and deck planks",
    "bark_brown_01": "Bark: round log posts",
    # Poly Haven has no rope texture. Hessian (jute fibre) is the closest
    # natural-fibre look, so we use it for rope.
    "hessian_230": "Rope (jute fibre look)",
    # Riverbank terrain (riverbank.py)
    "grass_ground": "Terrain: village grass",
    "brown_mud_02": "Terrain: muddy river banks",
    "river_small_rocks": "Terrain: pebbles on the riverbed",
    "stony_dirt_path": "Terrain: dirt path to the bridge",
    # Village houses (village.py)
    "white_stucco": "Village: whitewashed plaster house walls",
    "rough_block_wall": "Village: stone walls, plinths, well and chimneys",
    "clay_roof_tiles": "Village: clay tile roofs",
    "roof_slates_02": "Village: slate shingle roof of the stone house",
}

# Map label in our file names -> key in the Poly Haven "files" API response
MAPS = {"diff": "Diffuse", "nor_gl": "nor_gl", "rough": "Rough"}
RESOLUTION = "1k"

API = "https://api.polyhaven.com"
HEADERS = {"User-Agent": "FirstPersonLearner-texture-fetch/1.0"}

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TEXTURE_DIR = os.path.join(PROJECT_ROOT, "assets", "textures")
CREDITS_FILE = os.path.join(PROJECT_ROOT, "docs", "CREDITS.md")


def get_json(url):
    """Download a URL and parse it as JSON."""
    request = urllib.request.Request(url, headers=HEADERS)
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def download(url, path):
    """Download a URL to a file path.

    We save to "<path>.part" first and rename when done, so an interrupted
    download never leaves a broken file that would be skipped next time.
    """
    request = urllib.request.Request(url, headers=HEADERS)
    part_path = path + ".part"
    with urllib.request.urlopen(request, timeout=120) as response, open(part_path, "wb") as f:
        f.write(response.read())
    os.replace(part_path, path)


def fetch_texture(asset_id):
    """Download the maps of one texture. Returns the list of author names."""
    folder = os.path.join(TEXTURE_DIR, asset_id)
    os.makedirs(folder, exist_ok=True)
    files = get_json(f"{API}/files/{asset_id}")
    for label, api_key in MAPS.items():
        target = os.path.join(folder, f"{asset_id}_{label}_{RESOLUTION}.jpg")
        if os.path.exists(target):
            print(f"  skip     {os.path.relpath(target, PROJECT_ROOT)}")
            continue
        url = files[api_key][RESOLUTION]["jpg"]["url"]
        download(url, target)
        print(f"  download {os.path.relpath(target, PROJECT_ROOT)}")
    info = get_json(f"{API}/info/{asset_id}")
    # "dimensions" is the real-world size of the texture in millimeters.
    width_mm, height_mm = info["dimensions"]
    with open(os.path.join(folder, "info.json"), "w") as f:
        json.dump({"dimensions_mm": [width_mm, height_mm],
                   "tile_size_m": round(max(width_mm, height_mm) / 1000.0, 4)},
                  f, indent=2)
        f.write("\n")
    return list(info["authors"].keys())


BEGIN_MARK = "<!-- BEGIN GENERATED: Poly Haven textures -->"
END_MARK = "<!-- END GENERATED -->"
# The models section (written by rocks.py) has its own markers, so the two
# scripts never overwrite each other's table.
MODELS_BEGIN_MARK = "<!-- BEGIN GENERATED: Poly Haven models -->"
MODELS_END_MARK = "<!-- END GENERATED MODELS -->"


def write_credits(rows, kind="textures"):
    """Update a generated table in docs/CREDITS.md from (id, use, authors) rows.

    kind is "textures" (written by this script) or "models" (written by rocks.py).
    Only the text between the BEGIN/END markers is replaced, so credits added
    by hand elsewhere in the file survive. If the file has no markers yet,
    the generated section is appended.
    """
    if kind == "models":
        begin, end, script = MODELS_BEGIN_MARK, MODELS_END_MARK, "rocks.py"
    else:
        begin, end, script = BEGIN_MARK, END_MARK, "fetch_textures.py"
    lines = [
        begin,
        f"<!-- Written by tools/blender_scripts/{script}. Do not edit by hand. -->",
        "",
        f"## Poly Haven {kind}",
        "",
        # Poly Haven publishes everything under CC0, so every row is CC0.
        "All Poly Haven assets are CC0 (public domain), so the license is always CC0.",
        "",
        "| Asset | Used for | Source | Author | License |",
        "|---|---|---|---|---|",
    ]
    for asset_id, use, authors in rows:
        url = f"https://polyhaven.com/a/{asset_id}"
        lines.append(f"| {asset_id} | {use} | <{url}> | {', '.join(authors)} | CC0 |")
    lines.append(end)
    section = "\n".join(lines)

    if os.path.exists(CREDITS_FILE):
        with open(CREDITS_FILE) as f:
            text = f.read()
    else:
        text = "# Credits\n\n"
    if begin in text and end in text:
        start = text.index(begin)
        stop = text.index(end) + len(end)
        text = text[:start] + section + text[stop:]
    else:
        # First run with markers. Drop the older, fully generated table if present.
        if kind == "textures" and "| Asset | Used for |" in text:
            text = "# Credits\n\n"
        text = text.rstrip("\n") + "\n\n" + section + "\n"
    with open(CREDITS_FILE + ".part", "w") as f:
        f.write(text)
    os.replace(CREDITS_FILE + ".part", CREDITS_FILE)
    print(f"Wrote {os.path.relpath(CREDITS_FILE, PROJECT_ROOT)}")


def main():
    rows = []
    for asset_id, use in TEXTURES.items():
        print(asset_id)
        rows.append((asset_id, use, fetch_texture(asset_id)))
    write_credits(rows)


if __name__ == "__main__":
    main()
