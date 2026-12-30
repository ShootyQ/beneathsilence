"""Phase 5.1: deterministic bathymetry and seam-matched tile GLBs (metres).
Survey coordinates: east x, north y. The ship anchorage (505,500) is world
origin; GLTF Y-up, survey east/north are GLTF X/Z. No coral or vegetation.
"""
import argparse, json, math, struct, sys
from array import array
from pathlib import Path

SIZE=1000
STEP=2.5
ANCHOR=(505,500)
FRINGE=100
ISLANDS=((350,500,90,65,16),(650,780,55,43,12),(140,220,32,27,7))
TRANSECT=((0,130),(100,55),(220,20),(260,0),(440,0),(480,10),
          (550,20),(650,35),(730,55),(800,90),(1000,180))
HABITATS=((490,535),(510,460),(560,525),(550,470),(595,615),(650,640),
          (450,670),(350,715),(410,310),(490,285),(570,325),(260,335))

def smooth(a,b,x):
    t=max(0.,min(1.,(x-a)/(b-a)))
    return t*t*(3-2*t)

def profile(x):
    for (a,d),(b,e) in zip(TRANSECT,TRANSECT[1:]):
        if x<=b:
            return d+(e-d)*smooth(a,b,x)
    return TRANSECT[-1][1]

def noise(x,y):
    return (1.3*math.sin(.041*x+.023*y)+.9*math.cos(.037*y-.012*x)
          +.38*math.sin(.137*x+.08*y)+.18*math.cos(.23*y-.10*x))

def blob(x,y,cx,cy,rx,ry):
    return math.exp(-((x-cx)/rx)**2-((y-cy)/ry)**2)

def island_radius(x,y,island):
    cx,cy,rx,ry,_=island
    u,v=(x-cx)/rx,(y-cy)/ry
    angle=math.atan2(v,u)
    return math.hypot(u,v)/(1+.055*math.sin(angle*5)+.035*math.cos(angle*3))

def core_height(x,y):
    """Continuous seabed plus emerged islands, channels, banks and a blue hole."""
    radial=math.hypot((x-500)/415,(y-500)/435)
    depth=17+6*smooth(.20,.8,radial)+145*smooth(.64,1.39,radial)
    # Keep the central west/east transect recognisable without straight contours.
    transect_weight=math.exp(-((y-500)/125)**2)
    target=max(12,profile(x))
    depth=depth*(1-transect_weight)+target*transect_weight
    h=-depth+noise(x,y)
    # Rounded reef foundations and separated banks. Coral is a separate future pass.
    for cx,cy,rx,ry,rise in ((545,555,50,31,8),(650,665,55,40,10),
        (380,715,70,38,9),(280,340,50,45,8),(525,285,63,42,8),
        (630,420,32,73,5),(180,390,33,62,6),(750,740,36,33,6)):
        h+=rise*blob(x,y,cx,cy,rx,ry)
    # Labyrinth: adjacent raised ribs separated by a winding sandy channel.
    corridor=500+28*math.sin((y-230)/55)
    gate=blob(x,y,500,280,145,105)
    h+=gate*(5*math.exp(-((x-corridor-32)/20)**2)
             +5*math.exp(-((x-corridor+32)/20)**2)
             -8*math.exp(-((x-corridor)/15)**2))
    # Blue Hole: shallow rim, steep wall, rounded 120 m basin.
    rr=math.hypot((x-710)/47,(y-250)/42)
    h+=( -120-h)*(1-smooth(.48,1.02,rr))
    h+=4*math.exp(-((rr-1.08)/.17)**2)
    h=min(-3.0,h)
    for island in ISLANDS:
        r=island_radius(x,y,island)
        if r<1:
            peak=island[-1]
            # Smooth shore, steep weathered interior, always continuous at sea level.
            return peak*(1-r*r)**1.35 + noise(x,y)*(1-r)**.75*.65
        if r<1.70:
            h*=smooth(1,1.70,r)
    return h

def height(x,y):
    # A 100 m temporary transition collar joins a 200 m optical backdrop.
    a,b=max(0,min(SIZE,x)),max(0,min(SIZE,y))
    t=smooth(0,FRINGE,max(abs(x-a),abs(y-b)))
    return core_height(a,b)*(1-t)+(-199.98)*t

def vertex_color(x,y,z):
    # Subtle dry limestone and muted green earth above the beach.
    t=smooth(.7,3.5,z)
    q=.5+.5*math.sin(.09*x+.05*y)*math.cos(.085*y-.03*x)
    land=(.34+.20*q,.46+.16*q,.24+.14*q)
    return tuple(1-t+t*c for c in land)+(1.,)

def tile_specs():
    cuts=(-100,0,250,500,750,1000,1100)
    for j in range(6):
        for i in range(6):
            fringe=i in (0,5) or j in (0,5)
            yield dict(name=f"SM_Archipelago_{i}_{j}",x0=cuts[i],x1=cuts[i+1],
                       y0=cuts[j],y1=cuts[j+1],fringe=fringe,i=i,j=j)

def build_tile(spec,output):
    x0,x1,y0,y1=(spec[k] for k in ("x0","x1","y0","y1"))
    nx,ny=round((x1-x0)/STEP)+1,round((y1-y0)/STEP)+1
    pos,norm,uv,col,idx=array('f'),array('f'),array('f'),array('f'),array('I')
    # Cache neighbouring heights so each vertex is evaluated once.
    heights=[[height(x0+i*STEP,y0+j*STEP) for i in range(-1,nx+1)] for j in range(-1,ny+1)]
    for j in range(ny):
        y=y0+j*STEP
        for i in range(nx):
            x=x0+i*STEP
            z=heights[j+1][i+1]
            dx=(heights[j+1][i+2]-heights[j+1][i])/(2*STEP)
            dy=(heights[j+2][i+1]-heights[j][i+1])/(2*STEP)
            length=math.sqrt(dx*dx+dy*dy+1)
            pos.extend((x-ANCHOR[0],z,y-ANCHOR[1]))
            norm.extend((-dx/length,1/length,-dy/length))
            uv.extend(((x-ANCHOR[0])/2.8,(y-ANCHOR[1])/2.8))
            col.extend(vertex_color(x,y,z))
    for j in range(ny-1):
        for i in range(nx-1):
            a=j*nx+i
            idx.extend((a,a+nx,a+1,a+1,a+nx,a+nx+1))
    if sys.byteorder!='little':
        for a in (pos,norm,uv,col,idx):a.byteswap()
    data=bytearray(); views=[]
    def append(a,target):
        data.extend(b'\0'*((-len(data))%4))
        b=a.tobytes();view=dict(buffer=0,byteOffset=len(data),byteLength=len(b),target=target)
        data.extend(b);views.append(view);return len(views)-1
    for a,target in ((pos,34962),(norm,34962),(uv,34962),(col,34962),(idx,34963)):append(a,target)
    n=nx*ny
    zmin=min(min(row[1:-1]) for row in heights[1:-1])
    zmax=max(max(row[1:-1]) for row in heights[1:-1])
    name=spec['name']
    g=dict(asset=dict(version='2.0',generator='Beneath the Silence archipelago'),
        scene=0,scenes=[dict(nodes=[0])],nodes=[dict(mesh=0,name=name)],
        meshes=[dict(name=name,primitives=[dict(attributes=dict(POSITION=0,NORMAL=1,TEXCOORD_0=2,COLOR_0=3),indices=4,material=0)])],
        materials=[dict(name="M_ArchipelagoFallback",pbrMetallicRoughness=dict(baseColorFactor=[.77,.69,.53,1],metallicFactor=0,roughnessFactor=.9))],
        accessors=[dict(bufferView=0,componentType=5126,count=n,type='VEC3',
                        min=[x0-ANCHOR[0],zmin,y0-ANCHOR[1]],max=[x1-ANCHOR[0],zmax,y1-ANCHOR[1]]),
                   dict(bufferView=1,componentType=5126,count=n,type='VEC3'),
                   dict(bufferView=2,componentType=5126,count=n,type='VEC2'),
                   dict(bufferView=3,componentType=5126,count=n,type='VEC4'),
                   dict(bufferView=4,componentType=5125,count=len(idx),type='SCALAR',min=[0],max=[n-1])],
        bufferViews=views,buffers=[dict(byteLength=len(data))])
    j=json.dumps(g,separators=(',',':')).encode();j+=b' '*((-len(j))%4)
    data.extend(b'\0'*((-len(data))%4))
    output.write_bytes(struct.pack('<4sII',b'glTF',2,12+8+len(j)+8+len(data))+struct.pack('<I4s',len(j),b'JSON')+j+struct.pack('<I4s',len(data),b'BIN\0')+data)
    return dict(spec,vertices=n,triangles=len(idx)//3,zmin=zmin,zmax=zmax)

def generate(folder):
    folder=Path(folder);folder.mkdir(parents=True,exist_ok=True)
    tiles=[build_tile(s,folder/(s['name']+'.glb')) for s in tile_specs()]
    manifest=dict(size_m=SIZE,anchor=ANCHOR,step_m=STEP,tiles=tiles,habitats=HABITATS)
    (folder/'archipelago_manifest.json').write_text(json.dumps(manifest,indent=2))
    return manifest

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('folder');a=p.parse_args()
    m=generate(a.folder);print(len(m['tiles']),'tiles;',sum(t['triangles'] for t in m['tiles']),'triangles')
