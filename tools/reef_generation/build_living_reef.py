"""Original low-poly habitat details. Run from repo root:
blender -b --factory-startup --python tools/reef_generation/build_living_reef.py
Meshes use metres, Z-up in Blender / Y-up in GLB, anchored at sand level.
"""
import math, random
from pathlib import Path
import bpy
from mathutils import Vector, noise
from math import sin, cos, pi, sqrt

OUT=Path.cwd()/"assets/models/reef"
OUT.mkdir(parents=True,exist_ok=True)
rng=random.Random(17028)

def linear(x):
    x=max(0,min(1,x))
    return x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4

def mix(a,b,t):
    return tuple(x+(y-x)*t for x,y in zip(a,b))

class Builder:
    def __init__(self):
        self.v=[]; self.f=[]; self.c=[]
    def vertex(self,p,col):
        n=noise.noise_vector(Vector(p)*19)[0]
        col=tuple(max(0,min(1,x*(.92+.12*n))) for x in col)
        i=len(self.v);self.v.append(tuple(p));self.c.append(tuple(linear(x) for x in col)+(1,));return i
    def face(self,*i): self.f.append(tuple(i))
    def tube(self,points,radii,base,top,sides=6):
        rows=[]
        for i,p in enumerate(points):
            p=Vector(p)
            t=(Vector(points[min(i+1,len(points)-1)])-Vector(points[max(i-1,0)])).normalized()
            ref=Vector((0,1,0)) if abs(t.y)<.85 else Vector((1,0,0))
            u=t.cross(ref).normalized(); w=t.cross(u).normalized()
            col=mix(base,top,i/max(1,len(points)-1))
            rows.append([self.vertex(p+(u*cos(a*2*pi/sides)+w*sin(a*2*pi/sides))*radii[i],col) for a in range(sides)])
        for i in range(len(rows)-1):
            for j in range(sides):
                k=(j+1)%sides;self.face(rows[i][j],rows[i][k],rows[i+1][k],rows[i+1][j])
        self.face(*reversed(rows[0]));self.face(*rows[-1])
    def save(self,name):
        bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
        mesh=bpy.data.meshes.new(name);mesh.from_pydata(self.v,[],self.f);mesh.update()
        ob=bpy.data.objects.new(name,mesh);bpy.context.collection.objects.link(ob);ob.select_set(True);bpy.context.view_layer.objects.active=ob
        lo=min(v.co.z for v in mesh.vertices)
        for v in mesh.vertices:v.co.z-=lo
        colors=mesh.color_attributes.new(name='Col',type='BYTE_COLOR',domain='POINT')
        for i,c in enumerate(self.c):colors.data[i].color=c
        mesh.color_attributes.active_color=colors
        mat=bpy.data.materials.new(name+' organic');mat.use_nodes=True
        bsdf=mat.node_tree.nodes.get('Principled BSDF');bsdf.inputs['Roughness'].default_value=.85
        vcol=mat.node_tree.nodes.new('ShaderNodeVertexColor');vcol.layer_name='Col';mat.node_tree.links.new(vcol.outputs['Color'],bsdf.inputs['Base Color'])
        mesh.materials.append(mat)
        for poly in mesh.polygons:poly.use_smooth=True
        bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.mesh.normals_make_consistent(inside=False);bpy.ops.object.mode_set(mode='OBJECT')
        bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),export_format='GLB',use_selection=True,export_vertex_color='MATERIAL',export_yup=True)
        print(name, len(mesh.polygons),flush=True)

# Tiered whorls of plate coral: a rounded base, with thin undulating ridges
# rising from the center, like a living Montipora colony.
b=Builder()
b.tube([(0,0,0),(0,.02,.22),(.02,0,.60)],[.15,.12,.065],(.36,.20,.13),(.78,.43,.18),10)
for layer,(z,r,cx,cy) in enumerate([(.25,.47,-.11,.02),(.47,.69,.09,-.02),(.69,.82,-.04,.03),(.87,.42,.17,.04)]):
    rows=[]; N=32; phase=rng.random()*2*pi
    for q in range(5):
        t=(q+.09)/4.09;row=[]
        for i in range(N):
            a=i*2*pi/N
            radius=r*t*(1+.10*sin(a*5+phase)+.05*cos(a*9-phase))
            zz=z+.12*t*t+.055*sin(a*6+phase)*t*t+.018*sin(a*12)*t
            col=mix((.62,.25,.13),(.95,.64,.23),t**.8)
            row.append(b.vertex((cx+radius*cos(a),cy+radius*sin(a),zz),col))
        rows.append(row)
    for j in range(4):
        for i in range(N):
            k=(i+1)%N;b.face(rows[j][i],rows[j][k],rows[j+1][k],rows[j+1][i])
    b.face(*reversed(rows[0]))
    lip=[b.vertex((b.v[i][0],b.v[i][1],b.v[i][2]-.035),(.74,.39,.17)) for i in rows[-1]]
    for i in range(N):
        k=(i+1)%N;b.face(rows[-1][i],lip[i],lip[k],rows[-1][k])
    center=b.vertex((cx,cy,z-.035),(.41,.24,.13))
    for i in range(N):b.face(center,lip[(i+1)%N],lip[i])
b.save('plate_coral')

# Open branching gorgonian fan. Branches and short offshoots follow a ragged
# elliptical outline, retaining actual holes rather than a flat billboard.
b=Builder()
b.tube([(0,0,0),(.015,0,.19),(-.035,0,.48),(.04,.01,1.1)],[.055,.043,.029,.009],(.35,.11,.18),(.90,.40,.31),7)
for i in range(15):
    t=i/14; a=(t-.5)*2.42
    z_end=.58+1.02*cos(a); x_end=.90*sin(a)
    origin=Vector((0,0,.16+.27*rng.random()))
    end=Vector((x_end,.06*sin(a*3),z_end))
    points=[]
    for q in range(6):
        v=q/5
        p=origin.lerp(end,v);p.x+=sin(v*pi)*.10*sin(i*.9);p.y+=.045*sin(v*4+i)
        points.append(p)
    b.tube(points,[.028*(1-q/6)**1.1+.003 for q in range(6)],(.46,.13,.22),(.98,.48,.36),6)
    for q in [2,4]:
        p=points[q]
        for side in [-1,1]:
            dx=side*(.10+.055*rng.random())*(1-q/8)
            twig=[p, p+Vector((dx,.018*side,.075)),p+Vector((dx*1.18,.025*side,.18))]
            b.tube(twig,[.010,.006,.0028],(.65,.23,.31),(.95,.58,.42),5)
b.save('sea_fan')

# Low seagrass, solid thin curved leaves with a longitudinal crease.
b=Builder()
for i in range(18):
    a=rng.random()*2*pi; r=sqrt(rng.random())*.24; h=rng.uniform(.36,.74); w=rng.uniform(.035,.065)
    origin=Vector((cos(a)*r,sin(a)*r,0))
    # Cross section: a narrow folded leaf with thickness, not a billboard.
    rows=[]
    for q in range(6):
        t=q/5; center=origin+Vector((cos(a)*.24*t*t,sin(a)*.24*t*t,h*t))
        right=Vector((-sin(a),cos(a),0))*w*(1-.93*t)
        side=Vector((cos(a),sin(a),0))*.005*(1-.8*t)
        col=mix((.14,.31,.085),(.57,.70,.24),t)
        rows.append([b.vertex(center+right,col),b.vertex(center+side,col),b.vertex(center-right,col),b.vertex(center-side,col)])
    for q in range(5):
        for a0 in range(4):
            k=(a0+1)%4;b.face(rows[q][a0],rows[q][k],rows[q+1][k],rows[q+1][a0])
    b.face(*rows[-1]);b.face(*reversed(rows[0]))
b.save('seagrass')

# Tiny rounded five-armed sea star with mottled orange color.
b=Builder(); N=50; rows=[]
for q in range(5):
    t=.035+.965*q/4
    row=[]
    for j in range(N):
        a=j*2*pi/N
        r=(.085+.145*((1+cos(5*a))*.5)**1.9)*t
        z=.016+.042*(1-t*t)*(.8+.2*cos(5*a))
        col=mix((.86,.29,.085),(.98,.58,.22),t)
        row.append(b.vertex((r*cos(a),r*sin(a),z),col))
    rows.append(row)
for q in range(4):
    for j in range(N):
        k=(j+1)%N;b.face(rows[q][j],rows[q][k],rows[q+1][k],rows[q+1][j])
b.face(*reversed(rows[0]))
bottom=b.vertex((0,0,0),(.48,.18,.08))
for j in range(N):b.face(bottom,rows[-1][(j+1)%N],rows[-1][j])
b.save('sea_star')

# Irregular pale, encrusted limestone rubble: several low nodules, not a
# uniformly round boulder. Fine color islands suggest crustose algae.
b=Builder()
for i in range(6):
    a=rng.random()*2*pi;r0=.36*sqrt(rng.random()); c=Vector((r0*cos(a),r0*sin(a),.13))
    rx=rng.uniform(.15,.31); ry=rng.uniform(.14,.27); rz=rng.uniform(.13,.30)
    rows=[];n=14
    for j in range(7):
        phi=pi*(j+.04)/6.08; row=[]
        for k in range(n):
            th=k*2*pi/n
            unit=Vector((sin(phi)*cos(th),sin(phi)*sin(th),cos(phi)))
            wav=1+.12*noise.noise_vector(unit*3+Vector((i,3,2)))[0]
            pos=c+Vector((unit.x*rx,unit.y*ry,unit.z*rz))*wav
            n0=noise.noise_vector(pos*9)[0]; col=mix((.65,.57,.42),(.82,.74,.59),max(0,min(1,.5+n0)))
            if n0>.35:col=mix(col,(.62,.34,.34),.55)
            row.append(b.vertex(pos,col))
        rows.append(row)
    for j in range(6):
        for k in range(n):b.face(rows[j][k],rows[j][(k+1)%n],rows[j+1][(k+1)%n],rows[j+1][k])
    b.face(*reversed(rows[0]));b.face(*rows[-1])
b.save('limestone_rubble')
