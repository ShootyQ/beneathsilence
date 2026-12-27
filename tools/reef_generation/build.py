"""Build the shipped Godot-compatible reef meshes from the user's original Meshy STL files.

Run from the repository root:
blender --background --factory-startup --python tools/reef_generation/build.py
"""
import bpy
import math
from pathlib import Path
from mathutils import Vector, noise

ROOT = Path.cwd()
OUT = ROOT / "assets/models/reef"
OUT.mkdir(parents=True, exist_ok=True)
# Sized in metres; colors are sRGB, then converted to linear vertex colors.
SPECS = [
    ("Blossom_Reef_Rock", "blossom_reef_rock", 2.0, (0.24,0.19,0.15), (0.69,0.29,0.31), (1.0,0.65,0.31)),
    ("Blushing_Bubble_Coral", "bubble_coral", 0.85, (0.49,0.17,0.24), (0.95,0.47,0.57), (1.0,0.79,0.70)),
    ("Blushing_Coral_Bloom", "pink_coral", 1.30, (0.39,0.10,0.22), (0.90,0.28,0.44), (1.0,0.70,0.58)),
    ("Crimson_Sponge_Vase", "crimson_sponge", 1.15, (0.30,0.08,0.055), (0.76,0.13,0.12), (0.96,0.39,0.18)),
    ("Golden_Kelp_Coral", "golden_kelp", 2.10, (0.30,0.21,0.045), (0.74,0.52,0.075), (0.92,0.79,0.25)),
    ("Golden_Tube_Sponge_Cluster", "golden_tubes", 1.35, (0.35,0.17,0.025), (0.94,0.62,0.07), (1.0,0.85,0.34)),
    ("Maze_Coral", "maze_coral", 0.92, (0.33,0.29,0.10), (0.68,0.67,0.29), (0.87,0.84,0.49)),
    ("Turquoise_Coral_Bloom", "turquoise_coral", 1.20, (0.045,0.26,0.28), (0.075,0.67,0.62), (0.51,0.91,0.79)),
    ("Violet_Coral_Bloom", "violet_coral", 1.25, (0.18,0.09,0.33), (0.49,0.20,0.72), (0.81,0.60,0.92)),
]

def lin(x):
    return x/12.92 if x <= .04045 else ((x+.055)/1.055)**2.4

def lerp(a,b,t):
    return tuple(x+(y-x)*t for x,y in zip(a,b))

for source, name, height, dark, body, tip in SPECS:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    src = ROOT / f"Meshy_AI_{source}_20261227_texture.stl"
    bpy.ops.wm.stl_import(filepath=str(src))
    ob = bpy.context.object
    ob.name = name
    mesh = ob.data
    # Meshy exports various STL units and origins. Normalize to a plausible colony height
    # and place the base at the origin before exporting Blender Z-up -> glTF Y-up.
    low = Vector(tuple(min(v.co[i] for v in mesh.vertices) for i in range(3)))
    high = Vector(tuple(max(v.co[i] for v in mesh.vertices) for i in range(3)))
    origin = Vector(((low.x+high.x)/2,(low.y+high.y)/2,low.z))
    factor = height/(high.z-low.z)
    for v in mesh.vertices:
        v.co = (v.co-origin)*factor
    mesh.update()
    # Merge duplicate STL corners. Keep more triangles for complex branching colonies.
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.00008)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    target = 2600 if name in ("pink_coral","violet_coral","golden_kelp","blossom_reef_rock") else 1700
    dec = ob.modifiers.new("Reef performance", "DECIMATE")
    dec.ratio = min(1,target/max(1,len(mesh.polygons)))
    bpy.ops.object.modifier_apply(modifier=dec.name)
    mesh = ob.data
    colors = mesh.color_attributes.new(name="Col",type="BYTE_COLOR",domain="POINT")
    for v in mesh.vertices:
        p = v.co/height
        z = max(0,min(1,p.z))
        n = noise.fractal(p*5.5, 1.0, 2.0, 3)
        n2 = noise.noise_vector(p*16.0)[0]
        t = max(0,min(1,z*.82+.12+n*.18))
        c = lerp(dark,body,min(1,t*1.65))
        c = lerp(c,tip,max(0,(t-.43)/.57)*.76)
        if name == "blossom_reef_rock":
            # Exposed dark stone at the base, clustered coral growth above it.
            c = lerp(dark,c,max(0,min(1,(z-.15)*3.8+n*.5)))
        factor = .90 + .13*n + .09*n2
        # Darker hollows and lighter upward ridges for brain coral and sponge mouths.
        factor *= .90 + .10*max(0,v.normal.z)
        if name == "maze_coral":
            factor *= .80+.25*max(0,v.normal.z)
        colors.data[v.index].color = tuple(lin(max(0,min(1,x*factor))) for x in c)+(1.0,)
    mesh.color_attributes.active_color = colors
    mat = bpy.data.materials.new(name+" organic")
    mat.use_nodes=True
    nodes=mat.node_tree.nodes
    bsdf=nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value=.86
    bsdf.inputs["Metallic"].default_value=0
    col=nodes.new("ShaderNodeVertexColor")
    col.layer_name="Col"
    mat.node_tree.links.new(col.outputs["Color"],bsdf.inputs["Base Color"])
    mesh.materials.clear()
    mesh.materials.append(mat)
    for p in mesh.polygons:
        p.use_smooth=True
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+".glb")),export_format="GLB",use_selection=True,export_vertex_color="MATERIAL",export_materials="EXPORT",export_yup=True)
    print(name,len(mesh.polygons),height,flush=True)
