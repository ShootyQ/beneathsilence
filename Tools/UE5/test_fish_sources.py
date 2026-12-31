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
                doc2, b = read_glb(fixed)
                assert doc2["meshes"][0]["name"] == name, name
                assert doc2["images"][0]["name"] == name + "_Color", name
                assert doc2["accessors"][3]["componentType"] == 5125, name
                _, before = read_glb(p)
                uv_before = doc["bufferViews"][doc["accessors"][2]["bufferView"]]
                uv_after = doc2["bufferViews"][doc2["accessors"][2]["bufferView"]]
                k0 = uv_before.get("byteOffset", 0)
                k1 = uv_after.get("byteOffset", 0)
                assert b[k1:k1 + uv_after["byteLength"]] == before[k0:k0 + uv_before["byteLength"]], name

                def vectors(idx):
                    a = doc2["accessors"][idx]
                    offset = doc2["bufferViews"][a["bufferView"]].get("byteOffset", 0)
                    return [struct.unpack_from("<3f", b, offset + j * 12) for j in range(a["count"])]

                points = vectors(0)
                normals = vectors(1)
                assert sum(pt[0] * nm[0] for pt, nm in zip(points, normals)) > 0
                iv = doc2["bufferViews"][doc2["accessors"][3]["bufferView"]]
                start = iv.get("byteOffset", 0)
                volume = 0.0
                face_sum = [[0.0, 0.0, 0.0] for _ in range(len(points))]
                for tri in struct.iter_unpack("<3I", b[start:start + iv["byteLength"]]):
                    x, y, z = [points[t] for t in tri]
                    volume += x[0] * (y[1] * z[2] - y[2] * z[1]) + x[1] * (y[2] * z[0] - y[0] * z[2]) + x[2] * (y[0] * z[1] - y[1] * z[0])
                    ux, uy, uz = y[0] - x[0], y[1] - x[1], y[2] - x[2]
                    vx, vy, vz = z[0] - x[0], z[1] - x[1], z[2] - x[2]
                    cx, cy, cz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
                    for t in tri:
                        face_sum[t][0] += cx
                        face_sum[t][1] += cy
                        face_sum[t][2] += cz
                assert volume > 0, name
                inverted = sum(1 for nm, fs in zip(normals, face_sum) if nm[0] * fs[0] + nm[1] * fs[1] + nm[2] * fs[2] < -1e-9)
                aligned = sum(1 for nm, fs in zip(normals, face_sum) if nm[0] * fs[0] + nm[1] * fs[1] + nm[2] * fs[2] > 0)
                assert inverted == 0 and aligned > int(len(points) * 0.9), f"{name}: inv={inverted} aligned={aligned}/{len(points)}"
                assert file.stat().st_size > 1000
            else:
                assert outward_copy(p, tmp) == p
                assert "COLOR_0" in doc["meshes"][0]["primitives"][0]["attributes"]
    print("Verified 6 clean coral-schema fish GLBs (outward winding, smooth normals, exact UVs/PNGs) and 2 vertex-color fish.")

if __name__=="__main__":
    test()
