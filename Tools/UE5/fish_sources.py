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
