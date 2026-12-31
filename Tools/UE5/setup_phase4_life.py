"""Install fish schools and soft sunlight shafts into the EXISTING shelf map.
Run from Tools > Execute Python Script with the C++ editor module rebuilt.
No coral, terrain regeneration, native volumetric fog, or config changes.
"""
from pathlib import Path
import math
import sys
import unreal

PROJECT = Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
from setup_phase3_seabed import import_asset, MAP, TAG
from seabed_geometry import png
from fish_visuals import material_for
from water_optics import create as create_water_optics

DEST="/Game/Assets/ShelfLife"
LIFE_TAG="BeneathShelfLife"
NAMES=(
    "electric_coral_tang", "moorish_idol", "coral_clownfish",
    "threadfin_butterflyfish", "mandarin_dragonet", "reef_lionfish",
    "silver_reef_shark", "silver_barracuda"
)

def log(s):
    unreal.log("[ShelfLife] "+str(s))

def beam_texture(folder):
    """A non-repeating soft sheet: feathered sides, fading start and end."""
    n=256
    pixels=bytearray()
    for j in range(n):
        v=j/(n-1)
        end=math.sin(math.pi*v)**0.60
        for i in range(n):
            u=i/(n-1)
            width=0.16+0.25*v
            center=0.5+0.035*math.sin(v*8)
            x=(u-center)/width
            side=math.exp(-x*x*2.0)
            # Force exactly black borders and break up an otherwise uniform shaft.
            edge=min(1.0, u*14,(1-u)*14)
            breakup=0.84+0.16*math.sin(u*32+v*7)**2
            value=round(255*end*side*edge*breakup)
            pixels.extend((value,value,value))
    path=folder/"T_SunRayFeather.png"
    png(path,n,bytes(pixels))
    return path

def sun_material(folder):
    tex=import_asset(beam_texture(folder),DEST+"/Lighting",unreal.Texture2D)
    tex.set_editor_property("srgb",False)
    unreal.EditorAssetLibrary.save_loaded_asset(tex)
    name="M_TropicalSunRay"
    path=DEST+"/Lighting/"+name
    assets=unreal.EditorAssetLibrary
    mat=assets.load_asset(path) if assets.does_asset_exist(path) else None
    if not mat:
        mat=unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            name,DEST+"/Lighting",unreal.Material,unreal.MaterialFactoryNew())
    if not mat:
        raise RuntimeError("Could not create shaft material")
    mat.set_editor_property("blend_mode",unreal.BlendMode.BLEND_ADDITIVE)
    mat.set_editor_property("shading_model",unreal.MaterialShadingModel.MSM_UNLIT)
    mat.set_editor_property("two_sided",True)
    mat.set_editor_property("used_with_instanced_static_meshes",True)
    edit=unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)
    def node(cls,x,y):
        result=edit.create_material_expression(mat,cls,x,y)
        if result is None: raise RuntimeError("Cannot create "+cls.__name__)
        return result
    def wire(a,output,b,input_name):
        if not edit.connect_material_expressions(a,output,b,input_name):
            raise RuntimeError("Cannot connect ray graph "+input_name)
    sample=node(unreal.MaterialExpressionTextureSample,-900,0)
    sample.set_editor_property("texture",tex)
    sample.set_editor_property("sampler_type",unreal.MaterialSamplerType.SAMPLERTYPE_LINEAR_COLOR)
    strength=node(unreal.MaterialExpressionScalarParameter,-900,300)
    strength.set_editor_property("parameter_name","RayStrength")
    strength.set_editor_property("default_value",0.0)
    mult=node(unreal.MaterialExpressionMultiply,-600,0)
    wire(sample,"R",mult,"A")
    wire(strength,"",mult,"B")
    tint=node(unreal.MaterialExpressionConstant3Vector,-600,300)
    tint.set_editor_property("constant",unreal.LinearColor(0.82,0.97,1.0,1.0))
    pixel_depth=node(unreal.MaterialExpressionPixelDepth,-1250,550)
    distance=node(unreal.MaterialExpressionCustom,-900,550)
    distance.set_editor_property("output_type",unreal.CustomMaterialOutputType.CMOT_FLOAT1)
    arg=unreal.CustomInput()
    arg.set_editor_property("input_name","D")
    distance.set_editor_property("inputs",[arg])
    distance.set_editor_property("code","return smoothstep(120.0,450.0,D)*(1.0-smoothstep(1900.0,3200.0,D));")
    wire(pixel_depth,"",distance,"D")
    feather=node(unreal.MaterialExpressionMultiply,-430,100)
    wire(mult,"",feather,"A")
    wire(distance,"",feather,"B")
    tinted=node(unreal.MaterialExpressionMultiply,-300,0)
    wire(feather,"",tinted,"A")
    wire(tint,"",tinted,"B")
    opacity=node(unreal.MaterialExpressionConstant,-300,300)
    opacity.set_editor_property("r",1.0)
    if not edit.connect_material_property(tinted,"",unreal.MaterialProperty.MP_EMISSIVE_COLOR):
        raise RuntimeError("Cannot connect ray emissive")
    if not edit.connect_material_property(opacity,"",unreal.MaterialProperty.MP_OPACITY):
        raise RuntimeError("Cannot connect ray opacity")
    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat):
        raise RuntimeError("Cannot save ray material")
    return mat

def install_life():
    editor=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world=editor.get_editor_world()
    current=world.get_path_name().split(".")[0] if world else ""
    if current!=MAP:
        raise RuntimeError("Open L_OceanShowcase first, not "+current)
    actor_sub=unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    actors=actor_sub.get_all_level_actors()
    shelves=[a for a in actors if TAG in [str(t) for t in a.tags]]
    if not shelves:
        raise RuntimeError("No tagged seabed: run Phase 3 first.")
    cls=unreal.load_class(None,"/Script/BeneathTheSilence.ShelfLife")
    if not cls:
        raise RuntimeError("ShelfLife C++ class unavailable. Close Unreal and rebuild the editor first.")
    meshes=[]
    fallbacks=[]
    for index,name in enumerate(NAMES):
        path=PROJECT/"RawAssets"/"Models"/"Fish"/(name+".glb")
        mesh=import_asset(path,DEST+"/Fish/"+name,unreal.StaticMesh)
        log("Imported "+name+" bounds "+str(mesh.get_bounding_box()))
        material_for(name,mesh,path,PROJECT/"Saved"/"FishSwimBuild",index)
        fallbacks.append(material_for(name,mesh,path,PROJECT/"Saved"/"FishSwimBuild",index,animate=False,assign=False))
        meshes.append(mesh)
    folder=PROJECT/"Saved"/"ShelfLifeBuild"
    folder.mkdir(parents=True,exist_ok=True)
    rays=None
    try:
        rays=sun_material(folder)
    except Exception as exc:
        unreal.log_warning("[ShelfLife] sunlight material not created; fish will still work: "+str(exc))
    create_water_optics()
    previous=[a for a in actors if LIFE_TAG in [str(t) for t in a.tags]]
    actor=actor_sub.spawn_actor_from_class(cls,unreal.Vector(0,0,0),unreal.Rotator(0,0,0))
    if not actor:
        raise RuntimeError("Could not spawn ShelfLife manager")
    try:
        actor.set_actor_label("Shelf Life - Fish Schools and Sunlight")
        actor.set_editor_property("tags",[LIFE_TAG])
        actor.set_editor_property("fish_meshes",meshes)
        actor.set_editor_property("ray_strength",.34)
        actor.set_editor_property("fish_color_fallbacks",fallbacks)
        if rays:
            actor.set_editor_property("sun_ray_material",rays)
    except Exception:
        actor_sub.destroy_actor(actor)
        raise
    for old in previous:
        actor_sub.destroy_actor(old)
    level=unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)
    if not level.save_current_level():
        raise RuntimeError("Map save failed; save manually.")
    log("ShelfLife installed. Play and launch the submarine. Fish and shafts are created in Play, not the editor viewport.")
    if not rays:
        log("Fish installed; check the ray material warning and rerun to enable sunlight.")

if __name__=="__main__":
    install_life()
