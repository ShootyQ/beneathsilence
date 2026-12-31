"""Run once outside Play in L_OceanShowcase after the 5.8.7 editor build."""
import unreal

ROOT="/Game/Assets/ShelfLife/ReefMotion587"
EDIT=unreal.MaterialEditingLibrary
ASSETS=unreal.EditorAssetLibrary
# Index in setup_coral.SPECIES, name, max displacement cm, angular rate.
SOFT=((1,"bubble_coral",1.35,.80),(2,"pink_coral",2.0,.93),
      (3,"sea_fan",8.0,1.05),(5,"golden_kelp",11.0,1.19))

SWAY="""
float h=saturate((LocalPos.z-BaseZ)/max(Height,.001));
float weight=smoothstep(.12,1.,h);
float phase=Seed*6.2831853;
float t=Seconds*Rate*(.93+.14*Seed);
float surge=.52*sin(Seconds*.78-h*.48)+.32*sin(t+phase-h*.86)
           +.16*sin(t*1.91+phase*.7-h*1.4);
float crossFlow=.22*sin(t*.74+phase-h*.5);
float d=weight*Amplitude*Gain;
return float3(.82*surge-.57*crossFlow,.57*surge+.82*crossFlow,-.07*surge*surge)*d;
"""

def node(mat,cls,x,y):
    result=EDIT.create_material_expression(mat,cls,x,y)
    if not result:
        raise RuntimeError("Cannot create "+cls.__name__)
    return result

def connect(a,b,pin=""):
    if not EDIT.connect_material_expressions(a,"",b,pin):
        raise RuntimeError("Connection failed: "+str(b)+" "+pin)

def finish(mat,output,prop):
    if not EDIT.connect_material_property(output,"",prop):
        raise RuntimeError("Unable to wire "+mat.get_name())
    mat.set_editor_property("used_with_instanced_static_meshes",True)
    EDIT.recompile_material(mat)
    if not ASSETS.save_loaded_asset(mat):
        raise RuntimeError("Save failed: "+mat.get_name())
    return mat

def animated(mesh,name,amount,rate):
    original=mesh.get_material(0)
    if not isinstance(original,unreal.Material) or not original.get_path_name().startswith(
            "/Game/Assets/CoralColonies/ExplicitMaterials/"+name+"/"):
        raise RuntimeError("Unexpected material on "+name+". Original mesh left intact.")
    path=ROOT+"/M_Sway_"+name
    if ASSETS.does_asset_exist(path):
        mat=ASSETS.load_asset(path)
        if mat and ASSETS.get_metadata_tag(mat,"BTSMotion")=="587":
            return mat
        raise RuntimeError("Incomplete sway material: "+path)
    box=mesh.get_bounding_box()
    height=box.max.z-box.min.z
    if height<=.001:
        raise RuntimeError("Invalid bounds on "+name)
    # Duplicate the installed textured graph, retaining its UVs, fade and shading.
    mat=ASSETS.duplicate_asset(original.get_path_name().split(".")[0],path)
    if not mat:
        raise RuntimeError("Could not copy "+name)
    gain=node(mat,unreal.MaterialExpressionScalarParameter,-1200,1320)
    gain.set_editor_property("parameter_name","SwayGain")
    gain.set_editor_property("default_value",1.)
    pairs=[("LocalPos",node(mat,unreal.MaterialExpressionPreSkinnedLocalPosition,-1200,820)),
           ("Seed",node(mat,unreal.MaterialExpressionPerInstanceRandom,-1200,980)),
           ("Seconds",node(mat,unreal.MaterialExpressionTime,-1200,1140)),("Gain",gain)]
    for key,value in (("BaseZ",box.min.z),("Height",height),("Amplitude",amount),("Rate",rate)):
        c=node(mat,unreal.MaterialExpressionConstant,-1200,800+len(pairs)*160)
        c.set_editor_property("r",float(value))
        pairs.append((key,c))
    custom=node(mat,unreal.MaterialExpressionCustom,-520,970)
    custom.set_editor_property("output_type",unreal.CustomMaterialOutputType.CMOT_FLOAT3)
    inputs=[]
    for key,_ in pairs:
        pin=unreal.CustomInput()
        pin.set_editor_property("input_name",key)
        inputs.append(pin)
    custom.set_editor_property("inputs",inputs)
    custom.set_editor_property("code",SWAY)
    for key,source in pairs:
        connect(source,custom,key)
    ASSETS.set_metadata_tag(mat,"BTSMotion","587")
    return finish(mat,custom,unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET)

def plankton():
    name="M_SunlitDrift"
    path=ROOT+"/"+name
    mat=ASSETS.load_asset(path) if ASSETS.does_asset_exist(path) else unreal.AssetToolsHelpers.get_asset_tools().create_asset(name,ROOT,unreal.Material,unreal.MaterialFactoryNew())
    if not mat:
        raise RuntimeError("Cannot create suspended particle material")
    EDIT.delete_all_material_expressions(mat)
    mat.set_editor_property("shading_model",unreal.MaterialShadingModel.MSM_DEFAULT_LIT)
    base=node(mat,unreal.MaterialExpressionConstant3Vector,-400,0)
    base.set_editor_property("constant",unreal.LinearColor(.19,.26,.25,1))
    if not EDIT.connect_material_property(base,"",unreal.MaterialProperty.MP_BASE_COLOR):
        raise RuntimeError("Cannot connect particle base color")
    data=node(mat,unreal.MaterialExpressionPerInstanceCustomData,-1000,320)
    # First per-instance custom float (index zero by default).
    interp=node(mat,unreal.MaterialExpressionVertexInterpolator,-740,320)
    connect(data,interp)
    tint=node(mat,unreal.MaterialExpressionConstant3Vector,-740,510)
    tint.set_editor_property("constant",unreal.LinearColor(.82,.94,.89,1))
    glow=node(mat,unreal.MaterialExpressionMultiply,-400,310)
    connect(interp,glow,"A")
    connect(tint,glow,"B")
    return finish(mat,glow,unreal.MaterialProperty.MP_EMISSIVE_COLOR)

def install():
    editor=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world=editor.get_editor_world()
    if editor.get_game_world() or not world or world.get_name()!="L_OceanShowcase":
        raise RuntimeError("Open L_OceanShowcase and stop Play first.")
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    def manager(tag):
        found=[a for a in actors if tag in map(str,a.tags)]
        if len(found)!=1:
            raise RuntimeError("Expected one "+tag+" actor")
        return found[0]
    coral=manager("BeneathCoralColonies")
    life=manager("BeneathShelfLife")
    meshes=list(coral.get_editor_property("coral_meshes"))
    overrides=[None]*len(meshes)
    for i,name,amount,rate in SOFT:
        overrides[i]=animated(meshes[i],name,amount,rate)
    particles=plankton()
    coral.set_editor_property("sway_materials",overrides)
    life.set_editor_property("plankton_material",particles)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Could not save L_OceanShowcase.")
    unreal.log("[BTS587] Four animated coral overrides and sunlit drift saved. Wait for shaders before Play.")

if __name__=="__main__":
    install()
