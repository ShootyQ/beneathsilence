"""Read existing GLB base-color images without changing original assets."""
import json
import struct
from pathlib import Path

NAMES=("electric_coral_tang","moorish_idol","coral_clownfish",
       "threadfin_butterflyfish","mandarin_dragonet","reef_lionfish",
       "silver_reef_shark","silver_barracuda")

def read_glb(path):
    raw=Path(path).read_bytes()
    magic,version,total=struct.unpack_from("<4sII",raw)
    if magic!=b"glTF" or version!=2 or total!=len(raw):
        raise ValueError("Invalid GLB: "+str(path))
    offset=12
    chunks={}
    while offset<len(raw):
        length,kind=struct.unpack_from("<II",raw,offset)
        offset+=8
        if offset+length>len(raw):
            raise ValueError("Truncated GLB chunk: "+str(path))
        chunks[kind]=raw[offset:offset+length]
        offset+=length
    return json.loads(chunks[0x4e4f534a]),chunks[0x004e4942]

def color_source(path,folder):
    doc,blob=read_glb(path)
    prim=doc["meshes"][0]["primitives"][0]
    mat=doc["materials"][prim["material"]]
    pbr=mat.get("pbrMetallicRoughness",{})
    texture=pbr.get("baseColorTexture")
    if texture is None:
        if "COLOR_0" not in prim["attributes"]:
            raise ValueError("No texture or vertex color in "+str(path))
        return None
    image=doc["images"][doc["textures"][texture["index"]]["source"]]
    view=doc["bufferViews"][image["bufferView"]]
    if view.get("buffer",0)!=0 or image["mimeType"]!="image/png":
        raise ValueError("Expected embedded PNG in "+str(path))
    start=view.get("byteOffset",0)
    data=blob[start:start+view["byteLength"]]
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("Invalid color PNG in "+str(path))
    folder=Path(folder)
    folder.mkdir(parents=True,exist_ok=True)
    target=folder/(Path(path).stem+"_original_color.png")
    target.write_bytes(data)
    return target


def outward_copy(source, folder):
    """Rebuild the six reef fish GLBs in Saved with outward winding, clean
    smooth outward normals, exact original UVs, and the exact glTF 2.0 schema
    proven by reef_obj.py on UE 5.9 Interchange. Leaves RawAssets untouched."""
    from array import array
    import math
    import sys

    source = Path(source)
    if source.stem not in NAMES[:6]:
        return source
    doc, blob = read_glb(source)
    prim = doc["meshes"][0]["primitives"][0]

    def layout(index, kind, allowed_components):
        acc = doc["accessors"][index]
        view = doc["bufferViews"][acc["bufferView"]]
        if (acc["type"] != kind or acc["componentType"] not in allowed_components or
                "byteStride" in view or "sparse" in acc or view.get("buffer", 0) != 0):
            raise ValueError("Unexpected reef mesh format: " + source.name)
        return view.get("byteOffset", 0) + acc.get("byteOffset", 0), acc["count"], acc["componentType"]

    pos_off, n, _ = layout(prim["attributes"]["POSITION"], "VEC3", (5126,))
    uv_off, nuv, _ = layout(prim["attributes"]["TEXCOORD_0"], "VEC2", (5126,))
    idx_off, count, idx_type = layout(prim["indices"], "SCALAR", (5123, 5125))
    if n != nuv or count % 3 or len(doc["meshes"]) != 1 or len(doc["meshes"][0]["primitives"]) != 1:
        raise ValueError("Unexpected reef topology: " + source.name)

    mat_def = doc["materials"][prim["material"]]
    tex_ref = mat_def.get("pbrMetallicRoughness", {}).get("baseColorTexture")
    if tex_ref is None:
        raise ValueError("Missing embedded color texture in " + source.name)
    image = doc["images"][doc["textures"][tex_ref["index"]]["source"]]
    img_view = doc["bufferViews"][image["bufferView"]]
    img_start = img_view.get("byteOffset", 0)
    png_bytes = blob[img_start:img_start + img_view["byteLength"]]
    if not png_bytes.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("Invalid embedded PNG in " + source.name)

    positions = [struct.unpack_from("<3f", blob, pos_off + i * 12) for i in range(n)]
    uvs = [struct.unpack_from("<2f", blob, uv_off + i * 8) for i in range(n)]
    idx_fmt = "<3H" if idx_type == 5123 else "<3I"
    idx_step = 6 if idx_type == 5123 else 12
    tris = [struct.unpack_from(idx_fmt, blob, idx_off + k) for k in range(0, count * (idx_step // 3), idx_step)]

    # Compute signed volume (6x); flip winding when inward-facing.
    signed = 0.0
    for i, j, k in tris:
        a, b, c = positions[i], positions[j], positions[k]
        signed += (
            a[0] * (b[1] * c[2] - b[2] * c[1])
            + a[1] * (b[2] * c[0] - b[0] * c[2])
            + a[2] * (b[0] * c[1] - b[1] * c[0])
        )
    if signed < 0.0:
        tris = [(i, k, j) for (i, j, k) in tris]

    # Recompute clean area-weighted smooth outward normals from face winding
    # to eliminate inverted-normal black specks inherited from raw STL meshes.
    sums = [[0.0, 0.0, 0.0] for _ in range(n)]
    for i, j, k in tris:
        a, b, c = positions[i], positions[j], positions[k]
        ux, uy, uz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
        vx, vy, vz = c[0] - a[0], c[1] - a[1], c[2] - a[2]
        cx = uy * vz - uz * vy
        cy = uz * vx - ux * vz
        cz = ux * vy - uy * vx
        for idx in (i, j, k):
            sums[idx][0] += cx
            sums[idx][1] += cy
            sums[idx][2] += cz

    p_arr = array("f")
    n_arr = array("f")
    uv_arr = array("f")
    idx_arr = array("I")
    for idx in range(n):
        p_arr.extend(positions[idx])
        uv_arr.extend(uvs[idx])
        nx, ny, nz = sums[idx]
        length = math.sqrt(nx * nx + ny * ny + nz * nz)
        if length > 1e-15:
            n_arr.extend((nx / length, ny / length, nz / length))
        else:
            n_arr.extend((0.0, 1.0, 0.0))
    for i, j, k in tris:
        idx_arr.extend((i, j, k))

    mins = [min(p_arr[c::3]) for c in range(3)]
    maxs = [max(p_arr[c::3]) for c in range(3)]

    bin_data = bytearray()
    views = []

    def append_view(raw_bytes, target=None):
        bin_data.extend(b"\0" * (-len(bin_data) % 4))
        off = len(bin_data)
        bin_data.extend(raw_bytes)
        view = {"buffer": 0, "byteOffset": off, "byteLength": len(raw_bytes)}
        if target is not None:
            view["target"] = target
        views.append(view)
        return len(views) - 1

    for arr, target in ((p_arr, 34962), (n_arr, 34962), (uv_arr, 34962), (idx_arr, 34963)):
        if sys.byteorder != "little":
            arr.byteswap()
        append_view(arr.tobytes(), target)
    image_view = append_view(png_bytes)

    stem = source.stem
    gltf = {
        "asset": {"version": "2.0", "generator": "Beneath Reef Fish Clean GLB"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": stem}],
        "meshes": [{
            "name": stem,
            "primitives": [{
                "attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2},
                "indices": 3,
                "material": 0,
            }],
        }],
        "materials": [{
            "name": stem + "_Material",
            "doubleSided": True,
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0},
                "metallicFactor": 0,
                "roughnessFactor": 0.65,
            },
        }],
        "textures": [{"source": 0, "sampler": 0}],
        "samplers": [{"wrapS": 10497, "wrapT": 10497}],
        "images": [{"name": stem + "_Color", "bufferView": image_view, "mimeType": "image/png"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": n, "type": "VEC3", "min": mins, "max": maxs},
            {"bufferView": 1, "componentType": 5126, "count": n, "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": n, "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx_arr), "type": "SCALAR"},
        ],
        "bufferViews": views,
        "buffers": [{"byteLength": len(bin_data)}],
    }

    js = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    js += b" " * (-len(js) % 4)
    bin_data.extend(b"\0" * (-len(bin_data) % 4))

    target = Path(folder) / "Outward" / source.name
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.resolve() == source.resolve():
        raise ValueError("Refusing to overwrite original")
    with target.open("wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(js) + 8 + len(bin_data)))
        f.write(struct.pack("<I4s", len(js), b"JSON"))
        f.write(js)
        f.write(struct.pack("<I4s", len(bin_data), b"BIN\0"))
        f.write(bin_data)
    return target

