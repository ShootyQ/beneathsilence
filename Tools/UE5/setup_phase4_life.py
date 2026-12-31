"""Install fish schools and soft sunlight shafts into the EXISTING shelf map.
Run from Tools > Execute Python Script with the C++ editor module rebuilt.
No coral, terrain regeneration, native volumetric fog, or config changes.
"""
from pathlib import Path
import sys
import unreal

PROJECT = Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
from setup_phase3_seabed import import_asset, MAP, TAG
from fish_visuals import material_for
from fish_sources import outward_copy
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

def sun_material(folder):
    # Shader-generated feathering keeps all animation independent of CPU tick rate.
    name="M_ShelfRays583"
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
    def param(name,y):
        n=node(unreal.MaterialExpressionScalarParameter,-1100,y)
        n.set_editor_property("parameter_name",name)
        n.set_editor_property("default_value",0.0)
        return n
    sources=[
        ("BeamUV",node(unreal.MaterialExpressionTextureCoordinate,-1100,-200)),
        ("BeamDepth",node(unreal.MaterialExpressionPixelDepth,-1100,0)),
        ("BeamTime",node(unreal.MaterialExpressionTime,-1100,180)),
        ("BeamSeed",node(unreal.MaterialExpressionPerInstanceRandom,-1100,350)),
        ("BeamGain",param("RayStrength",520)),
        ("BeamChop",param("RayChop",720))]
    tinted=node(unreal.MaterialExpressionCustom,-500,20)
    args=[]
    for name,src in sources:
        arg=unreal.CustomInput()
        arg.set_editor_property("input_name",name)
        args.append(arg)
    tinted.set_editor_property("inputs",args)
    tinted.set_editor_property("output_type",unreal.CustomMaterialOutputType.CMOT_FLOAT3)
    tinted.set_editor_property("code","""
float v=saturate(BeamUV.y);
float chop=saturate(BeamChop);
float phase=BeamSeed*6.2831853;
float t=BeamTime*(.47+.29*BeamSeed)+phase;
float drift=sin(t+v*3.1)*.038+sin(1.83*t-v*5.7)*(.012+.017*chop);
float width=(.15+.1*v)*(.94+.14*sin(t*.82+phase+v*2.2));
float x=(BeamUV.x-.5-drift)/width;
float core=exp(-2.8*x*x);
float haze=exp(-.83*x*x);
float streaks=.84+.16*sin(15.0*x+v*3.0+t*1.4);
float pulse=.82+.13*sin(t*1.14)+.05*sin(2.31*t+phase);
float border=smoothstep(0.0,.10,min(BeamUV.x,1.0-BeamUV.x));
float ends=smoothstep(0.0,.085,v)*(1.0-smoothstep(.80,1.0,v));
float rangeFade=smoothstep(160.0,420.0,BeamDepth)*(1.0-smoothstep(1850.0,3000.0,BeamDepth));
float strength=1.65*BeamGain*pulse*ends*border*rangeFade*(1.0-.44*chop);
return strength*(.72*core*streaks+.28*haze)*float3(.89,.99,1.0);
""")
    for name,src in sources:
        wire(src,"",tinted,name)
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
        geometry=outward_copy(path,PROJECT/"Saved"/"FishSwimBuild")
        mesh=import_asset(geometry,DEST+("/Fish584/" if geometry!=path else "/Fish/")+name,unreal.StaticMesh)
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
