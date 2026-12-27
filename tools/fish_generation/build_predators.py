"""Normalize and color the original user-provided predator STL geometry.
Run: blender -b --factory-startup --python tools/fish_generation/build_predators.py
STLs have no color payload, so vertex colors are authored here.
"""
import bpy, bmesh, math
from mathutils import Vector
from pathlib import Path
OUT=Path.cwd()/"assets/models/fish"
OUT.mkdir(parents=True,exist_ok=True)

def srgb(c):
    return tuple(v/12.92 if v<=.04045 else ((v+.055)/1.055)**2.4 for v in c)+(1.,)
def lerp(a,b,t):
    return tuple(x+(y-x)*t for x,y in zip(a,b))
def smooth(a,b,x):
    t=max(0.,min(1.,(x-a)/(b-a)));return t*t*(3-2*t)

def build(source,name,shark):
    bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
    bpy.ops.wm.stl_import(filepath=str(Path.cwd()/source))
    obj=bpy.context.object;obj.name=name
    mesh=obj.data
    length=max(v.co.x for v in mesh.vertices)-min(v.co.x for v in mesh.vertices)
    mid=(max(v.co.x for v in mesh.vertices)+min(v.co.x for v in mesh.vertices))/2
    for v in mesh.vertices:
        x,y,z=v.co
        v.co=Vector((-y/length,(x-mid)/length,z/length))
    bm=bmesh.new();bm.from_mesh(mesh);bmesh.ops.remove_doubles(bm,verts=bm.verts,dist=.0001)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces);bm.to_mesh(mesh);bm.free()
    col=mesh.color_attributes.new(name="Skin",type='BYTE_COLOR',domain='POINT')
    mesh.color_attributes.active_color=col
    for v in mesh.vertices:
        x,y,z=v.co
        back=smooth(-.015,.09,z)
        belly=smooth(-.065,-.012,z)
        if shark:
            c=lerp((.82,.86,.82),(.36,.46,.49),belly)
            c=lerp(c,(.23,.32,.37),back)
            # Natural dark fin edging and restrained gill slits.
            tip=smooth(.085,.14,abs(x))*.58+smooth(.10,.155,abs(z))*.42
            c=lerp(c,(.16,.22,.25),min(1.,tip))
            gill=0.
            for offset in [.22,.235,.25,.265,.28]:
                gill=max(gill,math.exp(-((y-offset+z*.2)/.006)**2))
            c=lerp(c,(.18,.25,.27),gill*smooth(.028,.075,abs(x))*.65)
        else:
            c=lerp((.84,.89,.88),(.55,.66,.66),belly)
            c=lerp(c,(.29,.39,.36),back)
            band=smooth(.50,.95,math.sin(y*67+abs(z)*25))*smooth(-.03,.075,z)*(1-smooth(.28,.44,abs(y)))
            c=lerp(c,(.20,.30,.30),band*.68)
        mottling=.96+.04*math.sin(y*211+z*98+x*121)
        col.data[v.index].color=srgb(tuple(max(0.,min(1.,a*mottling)) for a in c))
    mat=bpy.data.materials.new(name+" skin");mat.use_nodes=True;nodes=mat.node_tree.nodes
    vc=nodes.new("ShaderNodeVertexColor");vc.layer_name="Skin"
    mat.node_tree.links.new(vc.outputs["Color"],nodes.get("Principled BSDF").inputs["Base Color"])
    mesh.materials.append(mat)
    for f in mesh.polygons:f.use_smooth=True
    # Eye positions derived from actual source surface near the head.
    target_y=.365 if shark else .40
    target_z=.021 if shark else .027
    candidates=[v.co.copy() for v in mesh.vertices if abs(v.co.y-target_y)<.055 and abs(v.co.z-target_z)<.04]
    if candidates:
        eye=max(candidates,key=lambda p:abs(p.x)-.7*abs(p.y-target_y)-.5*abs(p.z-target_z))
        for side in [-1,1]:
            bpy.ops.mesh.primitive_uv_sphere_add(segments=12,ring_count=8,radius=.012 if shark else .009,location=(side*abs(eye.x),eye.y,eye.z))
            e=bpy.context.object;e.scale=(.50,1.0,.87)
            bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
            ec=e.data.color_attributes.new(name="Skin",type="BYTE_COLOR",domain="POINT");e.data.color_attributes.active_color=ec
            for val in ec.data:val.color=srgb((.025,.04,.045))
            e.data.materials.append(mat)
            for f in e.data.polygons:f.use_smooth=True
            e.select_set(True);obj.select_set(True);bpy.context.view_layer.objects.active=obj
            bpy.ops.object.join()
    bpy.context.view_layer.objects.active=obj;obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+".glb")),export_format="GLB",use_selection=True,export_vertex_color="MATERIAL",export_yup=True)
    print(name,len(obj.data.polygons),"faces",flush=True)

build("Meshy_AI_Silver_Reef_Shark_20261227_texture.stl","silver_reef_shark",True)
build("Meshy_AI_Silver_Barracuda_20261227_texture.stl","silver_barracuda",False)
