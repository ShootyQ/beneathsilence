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
    """Correct the six mirrored reef bodies in Saved. Leave source assets intact."""
    source=Path(source)
    if source.stem not in NAMES[:6]:
        return source
    doc,blob=read_glb(source)
    prim=doc["meshes"][0]["primitives"][0]
    def layout(index,kind,component):
        acc=doc["accessors"][index]
        view=doc["bufferViews"][acc["bufferView"]]
        if (acc["type"]!=kind or acc["componentType"]!=component or
                "byteStride" in view or "sparse" in acc or view.get("buffer",0)!=0):
            raise ValueError("Unexpected reef mesh format: "+source.name)
        return view.get("byteOffset",0)+acc.get("byteOffset",0),acc["count"]
    pos,n=layout(prim["attributes"]["POSITION"],"VEC3",5126)
    normal,nn=layout(prim["attributes"]["NORMAL"],"VEC3",5126)
    indices,count=layout(prim["indices"],"SCALAR",5123)
    if n!=nn or count%3 or "TANGENT" in prim["attributes"] or len(doc["meshes"])!=1 or len(doc["meshes"][0]["primitives"])!=1:
        raise ValueError("Unexpected reef topology: "+source.name)
    # These bodies are built around X=0. Test face orientation independently
    # from authored vertex normals so a later corrected export stays correct.
    p=[struct.unpack_from("<3f",blob,pos+i*12) for i in range(n)]
    data=bytearray(blob)
    signed=0.
    for offset in range(indices,indices+count*2,6):
        i,j,k=struct.unpack_from("<3H",blob,offset)
        a,b,c=p[i],p[j],p[k]
        signed+=(a[0]+b[0]+c[0])*((b[1]-a[1])*(c[2]-a[2])-(b[2]-a[2])*(c[1]-a[1]))
        struct.pack_into("<3H",data,offset,i,k,j)
    if signed>=0:
        data=bytearray(blob)
    normals=[struct.unpack_from("<3f",blob,normal+i*12) for i in range(n)]
    if sum(point[0]*v[0] for point,v in zip(p,normals))<0:
        for i,(x,y,z) in enumerate(normals):
            struct.pack_into("<3f",data,normal+i*12,-x,-y,-z)
    raw=source.read_bytes()
    if not raw.endswith(blob):
        raise ValueError("Expected terminal GLB binary chunk")
    target=Path(folder)/"Outward"/source.name
    target.parent.mkdir(parents=True,exist_ok=True)
    if target.resolve()==source.resolve():
        raise ValueError("Refusing to overwrite original")
    target.write_bytes(raw[:-len(blob)]+data)
    return target
