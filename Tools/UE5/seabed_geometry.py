"""Deterministic 500 m shelf mesh and seamless sand PBR maps, no external packages.
Can run in Unreal's bundled Python or ordinary Python. Lengths are metres.
"""
import argparse
import json
import math
import random
import struct
import zlib
from pathlib import Path
from array import array

SIZE = 500
STEP = 2
# Oval, rounded limestone foundations; intentionally no coral or vegetation.
BANKS = [
    (-80, -72, 34, 20, 11, .45),
    (-130, 24, 28, 48, 13, -.32),
    (67, -50, 42, 22, 12, -.53),
    (100, 68, 26, 38, 12, .55),
    (-38, 110, 48, 24, 14, -.2),
    (13, -155, 48, 19, 14, .3),
    (155, -105, 25, 30, 10, -.7),
    (-152, -135, 28, 30, 9, .8),
]

def smooth(a, b, x):
    t = min(1., max(0., (x-a)/(b-a)))
    return t*t*(3-2*t)

def height(x, y):
    """Smooth connected heightfield; deep edges join original -120 m plane."""
    swell = (1.45*math.sin(.047*x+.017*y) +
             1.15*math.cos(.029*y-.018*x) +
             .64*math.sin(.109*x+.075*y+.7*math.sin(.028*y)) +
             .27*math.cos(.21*y-.094*x))
    basin = 3.5*math.exp(-((x-13)**2+(y+5)**2)/(56**2))
    bank = 0.
    for cx, cy, rx, ry, rise, angle in BANKS:
        dx, dy = x-cx, y-cy
        u = (math.cos(angle)*dx+math.sin(angle)*dy)/rx
        v = (-math.sin(angle)*dx+math.cos(angle)*dy)/ry
        r = math.hypot(u,v)
        # Broad shelves with gently irregular shoulders, completely connected to sand.
        core = (1-smooth(.12, 1.50, r))
        bank += rise*core*(.92+.08*math.cos(.17*x+.12*y))
    inner = min(-5.0, -21.5 + swell - basin + bank)
    edge = smooth(176., 250., max(abs(x),abs(y)))
    return inner*(1-edge)-119.98*edge

def png(path, size, pixels):
    def chunk(kind, data):
        return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)
    stride = size*3
    raw = b''.join(b'\x00'+pixels[i:i+stride] for i in range(0,len(pixels),stride))
    path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',size,size,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(raw,9))+chunk(b'IEND',b''))

def make_sand_maps(out, n=512):
    rng = random.Random(91267)
    tau = 2*math.pi
    heights, colors = [], bytearray()
    for j in range(n):
        v = j/n*tau
        for i in range(n):
            u = i/n*tau
            # 8 to 10 gently curved ripple crests across a 2.8 m patch.
            phase=9*u+1.05*math.sin(v)+.32*math.sin(2*v+u)+.18*math.sin(3*u-v)
            ripple=(.5+.5*math.sin(phase))**1.65
            fine=rng.random()-.5
            h=.012*ripple+.0013*math.sin(37*u+13*v)+.0005*fine
            heights.append(h)
            tone=3.5*math.sin(u+2*v)+2.3*math.cos(3*u-v)+3.2*ripple+fine*12
            colors.extend(max(0,min(255,round(c+tone))) for c in (218,207,183))
    normals=bytearray()
    d=2.8/n
    for j in range(n):
        for i in range(n):
            dx=(heights[j*n+(i+1)%n]-heights[j*n+(i-1)%n])/(2*d)
            dy=(heights[((j+1)%n)*n+i]-heights[((j-1)%n)*n+i])/(2*d)
            length=math.sqrt(dx*dx+dy*dy+1)
            normals.extend(round(127.5*(1+q/length)) for q in (-dx,-dy,1))
    png(out/'shelf_sand_color.png',n,bytes(colors))
    png(out/'shelf_sand_normal.png',n,bytes(normals))

def make_mesh(out):
    n=SIZE//STEP+1
    pos,norm,uv,indices=array('f'),array('f'),array('f'),array('I')
    # glTF Y up; origin at sea level, grid centered at launch. X/Z are horizontal.
    for j in range(n):
        y=j*STEP-SIZE/2
        for i in range(n):
            x=i*STEP-SIZE/2
            z=height(x,y)
            dx=(height(x+.1,y)-height(x-.1,y))/.2
            dy=(height(x,y+.1)-height(x,y-.1))/.2
            length=math.sqrt(dx*dx+dy*dy+1)
            pos.extend((x,z,y))
            norm.extend((-dx/length,1/length,-dy/length))
            uv.extend((x/2.8,y/2.8))
    for j in range(n-1):
        for i in range(n-1):
            a=j*n+i
            indices.extend((a,a+n,a+1,a+1,a+n,a+n+1))
    # Build a standard little-endian glTF 2.0 binary, including PBR fallback material.
    import sys
    if sys.byteorder != 'little':
        for a in (pos,norm,uv,indices): a.byteswap()
    data=bytearray(); views=[]
    def append(blob,target=None):
        while len(data)%4:data.append(0)
        view={'buffer':0,'byteOffset':len(data),'byteLength':len(blob)}
        if target:view['target']=target
        data.extend(blob);views.append(view);return len(views)-1
    p=append(pos.tobytes(),34962); q=append(norm.tobytes(),34962); t=append(uv.tobytes(),34962); ix=append(indices.tobytes(),34963)
    img0=append((out/'shelf_sand_color.png').read_bytes())
    img1=append((out/'shelf_sand_normal.png').read_bytes())
    g={'asset':{'version':'2.0','generator':'BeneathTheSilence shelf generator'},'scene':0,
       'scenes':[{'nodes':[0]}],'nodes':[{'mesh':0,'name':'SM_SunlitShelf'}],
       'meshes':[{'name':'SM_SunlitShelf','primitives':[{'attributes':{'POSITION':0,'NORMAL':1,'TEXCOORD_0':2},'indices':3,'material':0}]}],
       'materials':[{'name':'M_ShelfSandFallback','pbrMetallicRoughness':{'baseColorTexture':{'index':0},'metallicFactor':0,'roughnessFactor':.87},'normalTexture':{'index':1},'doubleSided':False}],
       'images':[{'name':'shelf_sand_color','bufferView':img0,'mimeType':'image/png'},{'name':'shelf_sand_normal','bufferView':img1,'mimeType':'image/png'}],
       'samplers':[{'wrapS':10497,'wrapT':10497,'magFilter':9729,'minFilter':9987}],
       'textures':[{'source':0,'sampler':0},{'source':1,'sampler':0}],
       'accessors':[{'bufferView':p,'componentType':5126,'count':n*n,'type':'VEC3','min':[-SIZE/2,min(pos[1::3]),-SIZE/2],'max':[SIZE/2,max(pos[1::3]),SIZE/2]},
                    {'bufferView':q,'componentType':5126,'count':n*n,'type':'VEC3'},
                    {'bufferView':t,'componentType':5126,'count':n*n,'type':'VEC2'},
                    {'bufferView':ix,'componentType':5125,'count':len(indices),'type':'SCALAR','min':[0],'max':[n*n-1]}],
       'bufferViews':views,'buffers':[{'byteLength':len(data)}]}
    j=json.dumps(g,separators=(',',':')).encode()
    j+=b' '*((-len(j))%4);data+=b'\x00'*((-len(data))%4)
    output=out/'SM_SunlitShelf.glb'
    output.write_bytes(struct.pack('<4sII',b'glTF',2,12+8+len(j)+8+len(data))+struct.pack('<I4s',len(j),b'JSON')+j+struct.pack('<I4s',len(data),b'BIN\x00')+data)
    return output

def generate(out):
    out=Path(out);out.mkdir(parents=True,exist_ok=True)
    make_sand_maps(out)
    return make_mesh(out)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('output')
    args=parser.parse_args()
    print(generate(args.output))
