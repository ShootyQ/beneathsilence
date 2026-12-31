"""Lossless geometry/UV + diffuse image conversion from Meshy OBJ to GLB.
Meshy exports Y-up, same as glTF. No external packages needed inside UE.
"""
from array import array
import json, math, struct, sys
from pathlib import Path

def convert(obj, out):
    obj=Path(obj); out=Path(out)
    vertices=[]; normals=[]; uvs=[]; faces=[]; materials=[]; libraries=[]
    def idx(value,size):
        n=int(value)
        i=n-1 if n>0 else size+n
        if i<0 or i>=size: raise ValueError("OBJ index outside list")
        return i
    with obj.open(encoding="utf-8-sig") as file:
        for line in file:
            line=line.partition("#")[0].strip()
            if not line: continue
            tag,*values=line.split()
            if tag=="v": vertices.append(tuple(map(float,values[:3])))
            elif tag=="vt": uvs.append((float(values[0]),1-float(values[1])))
            elif tag=="vn": normals.append(tuple(map(float,values[:3])))
            elif tag=="mtllib": libraries.append(line.split(None,1)[1])
            elif tag=="usemtl": materials.append(line.split(None,1)[1])
            elif tag=="f":
                polygon=[]
                for spec in values:
                    parts=spec.split("/")
                    if len(parts)<2 or not parts[1]: raise ValueError("No texture UV on "+str(obj))
                    polygon.append((idx(parts[0],len(vertices)),idx(parts[1],len(uvs)),idx(parts[2],len(normals)) if len(parts)>2 and parts[2] else -1))
                for j in range(1,len(polygon)-1):
                    faces.append((polygon[0],polygon[j],polygon[j+1]))
    if not vertices or not faces or len(set(materials))>1 or len(libraries)!=1:
        raise ValueError("Expected one textured Meshy mesh/material: "+str(obj))
    mtl=obj.parent/libraries[0]
    diffuse=None
    for line in mtl.read_text(encoding="utf-8-sig").splitlines():
        if line.strip().startswith("map_Kd "):
            diffuse=mtl.parent/line.strip().split(None,1)[1]
            break
    if not diffuse or not diffuse.is_file(): raise ValueError("Missing diffuse image for "+str(obj))
    mime={".png":"image/png",".jpg":"image/jpeg",".jpeg":"image/jpeg"}.get(diffuse.suffix.lower())
    if not mime: raise ValueError("Unsupported texture format: "+str(diffuse))
    # Reconstruct smooth source normals only if OBJ omitted them.
    sums=[[0.,0.,0.] for _ in vertices] if any(t[2]<0 for f in faces for t in f) else []
    def normal(v):
        length=math.sqrt(sum(x*x for x in v))
        return tuple(x/length for x in v) if length>1e-15 else (0.,1.,0.)
    if sums:
        for f in faces:
            a,b,c=(vertices[t[0]] for t in f)
            u=tuple(b[i]-a[i] for i in range(3)); v=tuple(c[i]-a[i] for i in range(3))
            cross=(u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0])
            for t in f:
                for k in range(3): sums[t[0]][k]+=cross[k]
    p,n,uv,indices=array("f"),array("f"),array("f"),array("I")
    lookup={}
    for face in faces:
        for key in face:
            if key not in lookup:
                lookup[key]=len(lookup)
                vi,ti,ni=key
                p.extend(vertices[vi]);uv.extend(uvs[ti])
                n.extend(normal(normals[ni] if ni>=0 else sums[vi]))
            indices.append(lookup[key])
    mins=[min(p[i::3]) for i in range(3)]
    maxs=[max(p[i::3]) for i in range(3)]
    if not all(math.isfinite(x) for x in mins+maxs) or min(b-a for a,b in zip(mins,maxs))<=0:
        raise ValueError("Bad model dimensions")
    data=bytearray(); views=[]
    def append(raw,target=None):
        data.extend(b"\0"*(-len(data)%4))
        off=len(data);data.extend(raw)
        view={"buffer":0,"byteOffset":off,"byteLength":len(raw)}
        if target: view["target"]=target
        views.append(view)
        return len(views)-1
    for a,target in ((p,34962),(n,34962),(uv,34962),(indices,34963)):
        if sys.byteorder!="little": a.byteswap()
        append(a.tobytes(),target)
    image_view=append(diffuse.read_bytes())
    count=len(lookup)
    g={"asset":{"version":"2.0","generator":"Beneath Meshy OBJ bridge"},"scene":0,"scenes":[{"nodes":[0]}],
       "nodes":[{"mesh":0,"name":out.stem}],"meshes":[{"name":out.stem,"primitives":[{"attributes":{"POSITION":0,"NORMAL":1,"TEXCOORD_0":2},"indices":3,"material":0}]}],
       "materials":[{"name":out.stem+"_Material","doubleSided":True,"pbrMetallicRoughness":{"baseColorTexture":{"index":0},"metallicFactor":0,"roughnessFactor":.78}}],
       "textures":[{"source":0,"sampler":0}],"samplers":[{"wrapS":10497,"wrapT":10497}],
       "images":[{"name":out.stem+"_Color","bufferView":image_view,"mimeType":mime}],
       "accessors":[{"bufferView":0,"componentType":5126,"count":count,"type":"VEC3","min":mins,"max":maxs},
                    {"bufferView":1,"componentType":5126,"count":count,"type":"VEC3"},
                    {"bufferView":2,"componentType":5126,"count":count,"type":"VEC2"},
                    {"bufferView":3,"componentType":5125,"count":len(indices),"type":"SCALAR"}],
       "bufferViews":views,"buffers":[{"byteLength":len(data)}]}
    js=json.dumps(g,separators=(",",":")).encode()
    js+=b" "*(-len(js)%4);data.extend(b"\0"*(-len(data)%4))
    out.parent.mkdir(parents=True,exist_ok=True)
    with out.open("wb") as f:
        f.write(struct.pack("<4sII",b"glTF",2,12+8+len(js)+8+len(data)))
        f.write(struct.pack("<I4s",len(js),b"JSON"));f.write(js)
        f.write(struct.pack("<I4s",len(data),b"BIN\0"));f.write(data)
    return len(faces),tuple(b-a for a,b in zip(mins,maxs))
