"""Validate actual repo GLBs without Unreal."""
import tempfile
import struct
from pathlib import Path
from fish_sources import NAMES, read_glb, color_source, outward_copy

def test():
    raw=Path(__file__).resolve().parents[2]/"RawAssets"/"Models"/"Fish"
    with tempfile.TemporaryDirectory() as tmp:
        for i,name in enumerate(NAMES):
            p=raw/(name+".glb")
            doc,_=read_glb(p)
            assert not doc.get("animations"),name
            file=color_source(p,tmp)
            assert bool(file)==(i<6),name
            if file:
                original=file.read_bytes()
                fixed=outward_copy(p,tmp)
                assert outward_copy(fixed,Path(tmp)/"repeat").read_bytes()==fixed.read_bytes()
                assert color_source(fixed,tmp).read_bytes()==original
                doc2,b=read_glb(fixed)
                assert doc==doc2
                _,before=read_glb(p)
                uv=doc["bufferViews"][doc["accessors"][2]["bufferView"]]
                k=uv.get("byteOffset",0)
                assert b[k:k+uv["byteLength"]]==before[k:k+uv["byteLength"]]
                def vectors(i):
                    a=doc["accessors"][i]
                    offset=doc["bufferViews"][a["bufferView"]].get("byteOffset",0)
                    return [struct.unpack_from("<3f",b,offset+j*12) for j in range(a["count"])]
                points=vectors(0)
                assert sum(p[0]*n[0] for p,n in zip(points,vectors(1)))>0
                iv=doc["bufferViews"][doc["accessors"][3]["bufferView"]]
                start=iv.get("byteOffset",0)
                volume=0.
                for tri in struct.iter_unpack("<3H",b[start:start+iv["byteLength"]]):
                    x,y,z=[points[t] for t in tri]
                    volume+=x[0]*(y[1]*z[2]-y[2]*z[1])+x[1]*(y[2]*z[0]-y[0]*z[2])+x[2]*(y[0]*z[1]-y[1]*z[0])
                assert volume>0,name
                assert file.stat().st_size>1000
            else:
                assert outward_copy(p,tmp)==p
                assert "COLOR_0" in doc["meshes"][0]["primitives"][0]["attributes"]
    print("Verified 6 original embedded fish PNGs and 2 vertex-color fish.")

if __name__=="__main__":
    test()
