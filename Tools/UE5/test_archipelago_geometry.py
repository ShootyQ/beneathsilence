"""Offline geometry validation; no Unreal installation needed."""
import json, math, struct, tempfile
from pathlib import Path
import archipelago_geometry as g

def glb(path):
    raw=path.read_bytes()
    magic,version,length=struct.unpack_from('<4sII',raw)
    assert (magic,version,length)==(b'glTF',2,len(raw))
    length,kind=struct.unpack_from('<I4s',raw,12)
    assert kind==b'JSON'
    meta=json.loads(raw[20:20+length])
    end=20+length
    size,kind=struct.unpack_from('<I4s',raw,end)
    assert kind==b'BIN\0' and end+8+size==len(raw)
    data=raw[end+8:]
    def read(i):
        a=meta['accessors'][i];v=meta['bufferViews'][a['bufferView']]
        k={'VEC3':3,'VEC2':2,'VEC4':4,'SCALAR':1}[a['type']]
        code='I' if a['componentType']==5125 else 'f'
        return list(struct.iter_unpack('<'+code*k,data[v['byteOffset']:v['byteOffset']+v['byteLength']]))
    return [read(i) for i in range(5)]

def validate(folder,m):
    assert len(m['tiles'])==36 and sum(not t['fringe'] for t in m['tiles'])==16
    assert sum(t['triangles'] for t in m['tiles'])==460800
    assert all(g.height(x,y)>5 for x,y,*_ in g.ISLANDS)
    assert g.height(710,250)<-115
    assert -15<g.height(*g.ANCHOR)<-5
    assert g.height(g.ANCHOR[0]-17,g.ANCHOR[1]) < -4.2
    assert g.height(g.ANCHOR[0]+23,g.ANCHOR[1]) < -5
    assert g.height(0,500)<-120 and g.height(1000,500)<-170
    assert abs(g.height(1100,500)+199.98)<.001
    for p in g.HABITATS: assert -45 < g.height(*p) < -4
    boundaries={}
    for t in m['tiles']:
        pos,norm,uv,col,idx=glb(folder/(t['name']+'.glb'))
        assert len(pos)==len(norm)==len(uv)==len(col)==t['vertices']
        assert len(idx)==3*t['triangles']
        assert max(i[0] for i in idx)<len(pos)
        nx=round((t['x1']-t['x0'])/g.STEP)+1
        ny=round((t['y1']-t['y0'])/g.STEP)+1
        # Shared positions, UVs, normals and vertex colors must match exactly.
        for j in range(ny):
            for i in range(nx):
                if i not in (0,nx-1) and j not in (0,ny-1):continue
                k=j*nx+i
                point=pos[k];key=(point[0],point[2])
                value=(point,norm[k],uv[k],col[k])
                if key in boundaries: assert boundaries[key]==value,(key,t['name'])
                else: boundaries[key]=value
        assert all(math.isfinite(v) for p in pos for v in p)
        assert all(abs(sum(q*q for q in n)-1)<1e-5 for n in norm)
    print('PASS: 36 valid GLBs, 460,800 triangles, exact shared borders, three islands, safe anchorage, blue hole and 200 m collar.')

if __name__=='__main__':
    with tempfile.TemporaryDirectory() as d:
        folder=Path(d);validate(folder,g.generate(folder))
