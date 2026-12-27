"""Blender 4.3: blender -b -t 4 -P tools/cockpit_generation/build.py
All design dimensions are in Godot local metres (+Y up, -Z forward).
"""
import bpy, bmesh
from math import sin, cos, pi, radians
from mathutils import Vector as V, Matrix as M
from pathlib import Path

bpy.ops.wm.read_factory_settings(use_empty=True)
OUT = Path(__file__).resolve().parents[2] / 'assets/models/cockpit_v2'
OUT.mkdir(parents=True, exist_ok=True)
steel, panel, rubber, edge, brass, copper = range(6)
materials = []
for name, color, metallic, roughness in [
    ('Pressure steel', (0.066,0.081,0.078), .52,.44),
    ('Enamel', (.123,.146,.135), .33,.52),
    ('Neoprene', (.013,.017,.018), .02,.72),
    ('Machined rim', (.23,.24,.225), .78,.34),
    ('Bronze fittings', (.29,.20,.105), .65,.38),
    ('Signal cable', (.172,.047,.018), .24,.6)]:
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.metallic, mat.roughness = metallic, roughness
    materials.append(mat)

verts, faces, slots = [], [], []
frame = M.Identity(4)
def mount(p=(0,0,0), pitch=0, yaw=0):
    global frame
    frame = M.Translation(p) @ M.Rotation(radians(yaw),4,'Y') @ M.Rotation(radians(pitch),4,'X')

def finish(name):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    for m in materials:
        mesh.materials.append(m)
    for f, slot in zip(mesh.polygons, slots):
        f.material_index = slot
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(ob)
    verts.clear()
    faces.clear()
    slots.clear()

def sweep(rings, material, loop=False):
    n = len(rings[0])
    start = len(verts)
    for ring in rings:
        for p in ring:
            x,y,z = frame @ V(p)
            verts.append((x,-z,y))
    for i in range(len(rings) if loop else len(rings)-1):
        a, b = start+i*n, start+((i+1)%len(rings))*n
        for j in range(n):
            k=(j+1)%n
            faces.append((a+j,a+k,b+k,b+j))
            slots.append(material)
    if not loop:
        faces.extend([tuple(range(start,start+n)), tuple(range(len(verts)-n,len(verts)))])
        slots.extend([material]*2)

def rounded(w,h,r,n=3):
    r=min(w*.49,h*.49,r)
    return [(sx*(w/2-r)+r*cos(t),sy*(h/2-r)+r*sin(t))
            for i,(sx,sy) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)])
            for j in range(n+1) for t in [(i+j/n)*pi/2]]

# Model tiny paint losses on the flat face beside each bevel. Coordinates
# stay inside the opaque strip, including on the pressure frame.
from random import Random
wear_rng = Random(730)
chips = []
def distress(outer, inner, normal):
    lift = normal.normalized() * .00045
    for j in range(len(outer)):
        a,b,c,d = (V(r[k]) for r,k in [(outer,j-1),(outer,j),(inner,j-1),(inner,j)])
        length = (b-a).length
        if length < .07:
            continue
        for _ in range(round(length*11)):
            t0 = wear_rng.uniform(.01,.77)
            span = min(.21,wear_rng.uniform(.005,.039)/length)
            width = wear_rng.uniform(.0008,.0036)
            strip = []
            for i in range(7):
                t = t0 + span*i/6
                p = a.lerp(b,t) + lift
                axis = (c.lerp(d,t)+lift-p).normalized()
                lo = wear_rng.uniform(.04,.39)
                hi = lo+.03 if i in (0,6) else wear_rng.uniform(.53,1)
                strip.append([frame @ (p + axis*width*f) for f in (lo,hi)])
            chips.append((strip,edge if wear_rng.random()<.68 else copper))

def plate(x,y,z,w,h,d,mat=panel,r=.012,b=.003):
    b=min(b,d*.4,r*.65)
    if mat in (steel,panel) and min(w,h) > .12:
        contour = [(x+u,y+v,z) for u,v in rounded(w-2*b,h-2*b,r-b)]
        distress(contour,[(x+(u-x)*.9,y+(v-y)*.9,z) for u,v,_ in contour],V((0,0,1)))
    sweep([[(x+u,y+v,z+t) for u,v in rounded(w-2*k,h-2*k,r-k)]
           for t,k in [(-d,b),(-d+b,0),(-b,0),(0,b)]],mat)

def circle(x,y,z,r,n=20):
    return [(x+r*cos(i*2*pi/n),y+r*sin(i*2*pi/n),z) for i in range(n)]

def bolt(x,y,z,r=.005):
    sweep([circle(x,y,z,r,8),circle(x,y,z+r*.65,r,8),circle(x,y,z+r,r*.68,8)],edge)

def rim(x,y,z,r,t,depth,mat=edge):
    sweep([circle(x,y,z+dz,r+dr,40) for dr,dz in
           [(0,0),(0,depth-.002),(-.002,depth),(-t,depth),(-t,0)]],mat,True)

def tube(points,r,mat=rubber,n=10):
    pts=list(map(V,points))
    axis=V((0,0,1))
    rings=[]
    for i,p in enumerate(pts):
        tangent=(pts[min(i+1,len(pts)-1)]-pts[max(i-1,0)]).normalized()
        if abs(axis.dot(tangent))>.99:
            axis=tangent.orthogonal().normalized()
        perp=tangent.cross(axis).normalized()
        axis=perp.cross(tangent)
        radius=r[i] if isinstance(r,list) else r
        rings.append([p+radius*(cos(a)*axis+sin(a)*perp) for a in [2*pi*j/n for j in range(n)]])
    sweep(rings,mat)

def cable(a,b,c,d,r,mat=rubber):
    tube([V(a)*(1-t)**3+V(b)*3*t*(1-t)**2+V(c)*3*t*t*(1-t)+V(d)*t**3
          for t in [i/16 for i in range(17)]],r,mat)

# Each window is a hollow extrusion. No transparent surface or interior cap.
def window(corners):
    a,b,c,d=map(V,corners)
    w=((b-a).length+(c-d).length)/2
    h=((d-a).length+(c-b).length)/2
    def uv(x,y):
        u,v=x/w+.5,y/h+.5
        return a.lerp(b,u).lerp(d.lerp(c,u),v)
    normal=(b-a).cross(d-a).normalized()
    if normal.dot(-(a+b+c+d))<0:
        normal=-normal
    def contour(k,z):
        return [uv(x,y)+normal*z for x,y in rounded(w-2*k,h-2*k,.064-k,5)]
    for mat,profile in [
        (steel,[(-.003,-.047),(-.003,.002),(.002,.008),(.032,.008),(.038,.001),(.038,-.047)]),
        (rubber,[(.036,-.022),(.036,0),(.042,.003),(.048,-.002),(.048,-.022)]),
        (edge,[(.034,-.003),(.034,.003),(.036,.003),(.036,-.003)])]:
        sweep([contour(*q) for q in profile],mat,True)
    distress(contour(.002,.008), contour(.012,.008), normal)
    # Close the little wedges between neighboring rounded extrusions.
    for sx in (-1,1):
        for sy in (-1,1):
            sweep([[uv(sx*(w/2-x),sy*(h/2-y))+normal*z
                    for x,y in [(-.003,-.003),(.072,-.003),(-.003,.072)]]
                   for z in (-.036,-.006)],steel)
    for side in (-1,1):
        for length,vertical in [(w,False),(h,True)]:
            count=max(2,round(length/.14))
            for i in range(count):
                s=(length-.13)*(i/(count-1)-.5)
                x,y=(side*(w*.5-.016),s) if vertical else (s,side*(h*.5-.016))
                p=uv(x,y)+normal*.007
                tube([p,p+normal*.004,p+normal*.006],[.006,.006,.0035],edge,8)

# Contiguous sill, main posts, eyebrow lights and roof line.
rows=[
    [(.48,-.255,-1.26),(1.105,-.314,-.81),(1.31,-.36,-.16)],
    [(.55,.39,-1.26),(1.01,.448,-.81),(1.255,.50,-.16)],
    [(.53,.80,-1.19),(.89,.80,-.63),(1.18,.80,-.16)]]
for low,high in zip(rows,rows[1:]):
    for sign in [-1,1]:
        for i in range(2):
            window([(sign*x,y,z) for x,y,z in (low[i],low[i+1],high[i+1],high[i])])
    x,y,z=low[0]
    u,v,t=high[0]
    if low is rows[0]:
        window([(-x,y,z),(x,y,z),(u,v,t),(-u,v,t)])
    else:
        sweep([[(-x,y,z+dz),(x,y,z+dz),(u,v,t+dz),(-u,v,t+dz)] for dz in (0,-.035)],steel)
finish('Canopy')
# Hull skirts, roof, side walls, rear pressure bulkhead and floor.
for sign in [-1,1]:
    for a,b in zip(rows[0],rows[0][1:]):
        sweep([[(sign*(x+dx),yy,z) for x,y,z,yy in [(*a,a[1]),(*b,b[1]),(*b,-.97),(*a,-.97)]]
               for dx in (0,.035)],steel)
    for a,b in zip(rows[2],rows[2][1:]):
        sweep([[(sign*x,y+dy,z) for x,y,z in [a,b,(b[0],.80,1),(a[0],.80,1)]] for dy in (0,.04)],steel)
    sweep([[(sign*(x+dx),y,z) for x,y,z in [(1.31,-.97,-.16),(1.31,-.36,-.16),(1.255,.5,-.16),(1.18,.8,-.16),(1.18,.8,1),(1.31,-.97,1)]] for dx in (0,.06)],steel)
    for z in (.05,.48,.905):
        tube([(sign*1.29,-.96,z),(sign*1.24,.48,z),(sign*1.16,.765,z),(sign*.9,.794,z),(0,.794,z)],.035)
plate(0,-.608,-1.255,1.0,.72,.044,steel)
mount((0,0,1),0,180)
plate(0,-.08,0,2.64,1.8,.06)
mount((0,.8,0),90)
plate(0,-.095,0,1.075,2.19,.05,steel)
mount((0,-.96,0),-90)
plate(0,.12,0,2.66,2.28,.05,rubber)
for i in range(-3,4):
    plate(i*.32,0,.009,.317,1.9,.02,steel)
mount()
finish('PressureCabin')

def fasten(x,y,w,h,z):
    for i in (-1,1):
        for j in (-1,1):
            bolt(x+i*w/2,y+j*h/2,z,.0055)

# Mounts match the controller's existing local instruments.
mount((0,.56,-1.14),-19)
plate(0,0,-.005,1.014,.28,.145,steel,.026,.009)
plate(0,0,.001,.99,.253,.018,panel,.017)
plate(-.166,0,.005,.642,.232,.009,steel)
fasten(0,0,.95,.21,.007)
for x,y,r in [(-.31,0,.086),(-.11,0,.086),(.055,.05,.044),(.055,-.05,.044)]:
    rim(x,y,.002,r*1.12,.009,.027,brass)
    if r>.06:
        fasten(x,y,.166,.166,.006)
mount()
for s in (-1,1):
    plate(.318*s,.754,-1.145,.052,.131,.055,edge)
    cable((s*.47,.57,-1.2),(s*.69,.50,-1.16),(s*.65,.85,-.83),(s*.82,.81,-.54),.011)
    cable((s*.32,.45,-1.17),(s*.30,.32,-1.21),(s*.20,.30,-1.22),(s*.18,.44,-1.19),.006)
finish('SuspendedCluster')

for s in (-1,1):
    mount((s*.62,-.43,-.80),-24,-32*s)
    plate(0,-.02,-.004,.537,.36,.235,steel,.022,.009)
    plate(0,-.02,.004,.506,.331,.016,panel)
    fasten(0,-.02,.48,.302,.005)
    if s<0:
        x,y=-.055,.015
        sweep([[(x+u,y+v,z) for u,v in rounded(w,h,r,5)] for w,h,r,z in [
            (.337,.254,.021,.003),(.337,.254,.021,.029),(.323,.24,.017,.038),
            (.279,.209,.012,.038),(.271,.201,.009,.027),(.271,.201,.009,.006)]],rubber,True)
        fasten(x,y,.305,.222,.039)
    else:
        plate(-.045,.01,.009,.294,.278,.01,steel)
        rim(-.045,.01,.009,.132,.014,.022,rubber)
        rim(-.045,.01,.026,.128,.004,.006,brass)
        fasten(-.045,.01,.263,.245,.01)
    mount((s*1.02,-.47,-.42),-22,-62*s)
    plate(0,-.02,-.004,.49,.367,.24,steel,.023,.009)
    plate(0,-.02,.005,.454,.335,.018,panel)
    fasten(0,-.02,.42,.31,.006)
    mount()
    cable((s*.13,-.79,-.685),(s*.57,-.71,-.86),(s*1.15,-.82,-.50),(s*1.19,-.76,.52),.037,steel)
    for y in (-.69,-.755):
        cable((s*.03,y,-.81),(s*.48,y,-.83),(s*.93,y,-.60),(s*1.14,y,.02),.026)
    mount((s*.206,-.857,-.598),-38)
    plate(0,0,0,.145,.22,.034,edge,.022)
    for j in range(7):
        plate(0,j*.026-.078,.009,.113,.016,.013,rubber,.006)
    tube([(0,-.11,-.035),(0,-.19,-.054)],.024,steel)
finish('InstrumentWings')

mount((0,-.44,-.96),-24)
plate(0,-.02,-.003,.845,.36,.24,steel,.019,.006)
plate(0,-.02,.004,.82,.343,.015,panel)
fasten(0,-.02,.79,.312,.005)
for s in (-1,1):
    plate(s*.27,.012,.015,.224,.207,.014,steel)
    fasten(s*.27,.012,.202,.182,.016)
    for x in (.227,.29):
        tube([(x*s,-.064,.015),(x*s,-.064,.051),(x*s,-.064,.058)],[.021,.021,.016],edge,12)
        cable((x*s,-.064,.05),(x*s,-.066,.24),(x*s,-.34,.2),(s*.09,-.34,.08),.012)
# Pedestal and stepped gaiter. The yoke itself is a separate moving asset.
plate(0,-.268,.215,.242,.32,.227,steel,.025,.008)
plate(0,-.27,.218,.202,.275,.013,rubber)
fasten(0,-.27,.18,.25,.219)
for i in range(5):
    w=.179-i*.021
    sweep([[(u,-.113+.022*i+dy,.122+v) for u,v in rounded(w-k,w-k,.022)]
           for k,dy in [(.02,0),(0,.007),(0,.014),(.02,.023)]],rubber)
tube([(0,-.015,.122),(0,.034,.12)],.035,edge)
finish('HelmPedestal')

def export(filename):
    bpy.ops.export_scene.gltf(filepath=str(OUT/filename), export_format='GLB',
        export_texcoords=False, export_yup=True, export_cameras=False, export_lights=False)

export('pressure_cabin.glb')
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
mount()
for strip,slot in chips:
    start = len(verts)
    for pair in strip:
        for x,y,z in pair:
            verts.append((x,-z,y))
    for i in range(start,len(verts)-2,2):
        faces.append((i,i+1,i+3,i+2))
        slots.append(slot)
finish('EdgeWear')
export('edge_wear.glb')
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
plate(0,.012,.046,.111,.094,.091,steel,.022,.007)
plate(0,.012,.05,.094,.074,.012,rubber)
fasten(0,.012,.077,.057,.051)
for s in (-1,1):
    path=[(0,.003,0),(.11,.003,0),(.132,.007,0),(.145,.019,0),(.15,.04,.002),
          (.149,.07,.005),(.141,.105,.008),(.131,.133,.011),(.128,.163,.014)]
    tube([(s*x,y,z) for x,y,z in path],[.021,.021,.023,.025,.024,.021,.023,.022,.027],rubber,16)
    plate(s*.128,.163,.041,.073,.055,.058,steel,.024,.006)
    rim(s*.118,.168,.039,.018,.004,.006)
    bolt(s*.151,.157,.042,.004)
finish('GripAssembly')
export('helm.glb')
