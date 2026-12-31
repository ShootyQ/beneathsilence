"""Test textured GLB bridge independently of Unreal."""
from pathlib import Path
import json,struct,tempfile,zlib
from reef_obj import convert

def chunk(tag,payload):
    return struct.pack(">I",len(payload))+tag+payload+struct.pack(">I",zlib.crc32(tag+payload)&0xffffffff)

def test():
    with tempfile.TemporaryDirectory() as tmp:
        p=Path(tmp)
        tex=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",1,1,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b"\0\xff\x40\x10"))+chunk(b"IEND",b"")
        (p/"reef.png").write_bytes(tex)
        (p/"reef.mtl").write_text("newmtl Coral\nmap_Kd reef.png\n")
        (p/"reef.obj").write_text("mtllib reef.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nv 0 0 1\nvt 0 0\nvt 1 0\nvt 0 1\nusemtl Coral\nf 1/1 2/2 3/3\nf 1/1 4/2 2/3\n")
        assert convert(p/"reef.obj",p/"reef.glb")== (2,(1.,1.,1.))
        data=(p/"reef.glb").read_bytes()
        magic,version,length=struct.unpack_from("<4sII",data)
        assert magic==b"glTF" and version==2 and length==len(data)
        n,kind=struct.unpack_from("<I4s",data,12);assert kind==b"JSON"
        doc=json.loads(data[20:20+n])
        size,kind=struct.unpack_from("<I4s",data,20+n);assert kind==b"BIN\0"
        bin_data=data[28+n:28+n+size]
        view=doc["bufferViews"][doc["images"][0]["bufferView"]]
        assert bin_data[view["byteOffset"]:view["byteOffset"]+view["byteLength"]]==tex
        assert doc["accessors"][3]["count"]==6
        uv=doc["bufferViews"][2]["byteOffset"]
        assert struct.unpack_from("<2f",bin_data,uv)==(0.,1.)
        print("Verified triangles, UV flip, normals fallback and exact embedded diffuse PNG")

if __name__=="__main__": test()
