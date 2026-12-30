"""Build the sand shelf in the EXISTING L_OceanShowcase map.
Run from Tools > Execute Python Script. No coral, fish, or cockpit changes.
Generated inputs live in Saved/; imported assets and the map are saved to Content/.
"""
import os
import sys
import unreal

PROJECT = unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir())
sys.path.insert(0, os.path.join(PROJECT, "Tools", "UE5"))
import seabed_geometry

MAP = "/Game/Maps/L_OceanShowcase"
DEST = "/Game/Assets/Seabed"
TAG = "BeneathSeabed"

def log(s):
    unreal.log("[BeneathSeabed] " + str(s))

def import_asset(filename, dest, cls):
    task = unreal.AssetImportTask()
    task.filename = str(filename)
    task.destination_path = dest
    task.automated = True
    task.replace_existing = True
    task.save = True
    unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks([task])
    for path in task.imported_object_paths:
        obj = unreal.EditorAssetLibrary.load_asset(path)
        if isinstance(obj, cls):
            return obj
    raise RuntimeError("Import did not return " + cls.__name__ + ": " + str(filename))

def make_live_material(folder):
    """Optional animated caustic modulation; never emit light in darkness."""
    color = import_asset(folder / "shelf_sand_color.png", DEST+"/Textures", unreal.Texture2D)
    normal = import_asset(folder / "shelf_sand_normal.png", DEST+"/Textures", unreal.Texture2D)
    normal.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_NORMALMAP)
    normal.set_editor_property("srgb", False)
    normal.set_editor_property("flip_green_channel", True)
    unreal.EditorAssetLibrary.save_loaded_asset(normal)
    name = "M_SunlitSand"
    path = DEST+"/"+name
    mat = unreal.EditorAssetLibrary.load_asset(path) if unreal.EditorAssetLibrary.does_asset_exist(path) else None
    if not mat:
        mat = unreal.AssetToolsHelpers.get_asset_tools().create_asset(name, DEST, unreal.Material, unreal.MaterialFactoryNew())
    if not mat:
        raise RuntimeError("Could not create sand material")
    edit = unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)
    def node(cls,x,y):
        result=edit.create_material_expression(mat,cls,x,y)
        if result is None:
            raise RuntimeError("Unable to create material expression")
        return result
    base=node(unreal.MaterialExpressionTextureSample,-900,-100)
    base.set_editor_property("texture",color)
    bump=node(unreal.MaterialExpressionTextureSample,-900,350)
    bump.set_editor_property("texture",normal)
    bump.set_editor_property("sampler_type",unreal.MaterialSamplerType.SAMPLERTYPE_NORMAL)
    world=node(unreal.MaterialExpressionWorldPosition,-900,-450)
    time=node(unreal.MaterialExpressionTime,-900,-650)
    custom=node(unreal.MaterialExpressionCustom,-560,-450)
    custom.set_editor_property("output_type",unreal.CustomMaterialOutputType.CMOT_FLOAT1)
    inputs=[]
    for name in ("WP","Seconds"):
        item=unreal.CustomInput()
        item.set_editor_property("input_name",name)
        inputs.append(item)
    custom.set_editor_property("inputs",inputs)
    custom.set_editor_property("code", """
float2 p = WP.xy * 0.013;
float t = Seconds * 0.42;
float2 a = p + float2(sin(p.y*1.6+t), cos(p.x*1.3-t))*0.9;
float u = sin(a.x*2.5 + sin(a.y*2.3+t)*1.2 - t);
float v = sin(a.y*2.7 + cos(a.x*2.1-t)*1.1 + t*0.8);
float c = pow(saturate(1.0 - abs(u*v)*2.3), 6.0);
float d = saturate(1.0 - max(0.0,-WP.z) / 4200.0);
float macro = 0.035*sin(WP.x*0.0007+WP.y*0.0013) + 0.025*cos(WP.y*0.0018-WP.x*0.0006);
return 1.0 + macro + (c-0.18)*0.30*d*d;
""")
    mul=node(unreal.MaterialExpressionMultiply,-230,-100)
    rough=node(unreal.MaterialExpressionConstant,-240,180)
    rough.set_editor_property("r",.87)
    checks=[
        edit.connect_material_expressions(world,"",custom,"WP"),
        edit.connect_material_expressions(time,"",custom,"Seconds"),
        edit.connect_material_expressions(base,"RGB",mul,"A"),
        edit.connect_material_expressions(custom,"",mul,"B"),
        edit.connect_material_property(mul,"",unreal.MaterialProperty.MP_BASE_COLOR),
        edit.connect_material_property(bump,"RGB",unreal.MaterialProperty.MP_NORMAL),
        edit.connect_material_property(rough,"",unreal.MaterialProperty.MP_ROUGHNESS),
    ]
    if not all(checks):
        raise RuntimeError("Material graph connection failed")
    edit.recompile_material(mat)
    unreal.EditorAssetLibrary.save_loaded_asset(mat)
    return mat

def build_seabed():
    from pathlib import Path
    editor = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world = editor.get_editor_world()
    current = world.get_path_name().split(".")[0] if world else ""
    if current != MAP:
        raise RuntimeError("Open L_OceanShowcase before running this script; current map: "+current)
    folder = Path(PROJECT)/"Saved"/"SeabedBuild"
    mesh_file = seabed_geometry.generate(folder)
    mesh = import_asset(mesh_file,DEST+"/Mesh",unreal.StaticMesh)
    bounds=mesh.get_bounding_box()
    size=bounds.max-bounds.min
    # Catch importer scale/axis/pivot mismatches before touching the existing level.
    if not (49500 < size.x < 50500 and 49500 < size.y < 50500 and
            -12100 < bounds.min.z < -11800 and -2000 < bounds.max.z < -300):
        raise RuntimeError("Unexpected shelf mesh bounds: "+str(bounds))
    body=mesh.get_editor_property("body_setup")
    if body is None:
        raise RuntimeError("Imported shelf has no BodySetup")
    body.set_editor_property("collision_trace_flag",unreal.CollisionTraceFlag.CTF_USE_COMPLEX_AS_SIMPLE)
    body.set_editor_property("double_sided_geometry",True)
    unreal.EditorAssetLibrary.save_loaded_asset(mesh)
    material=None
    try:
        material=make_live_material(folder)
    except Exception as exc:
        unreal.log_warning("[BeneathSeabed] Animated material unavailable; using embedded PBR sand: "+str(exc))
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    old=[a for a in actors.get_all_level_actors() if TAG in [str(t) for t in a.tags]]
    actor=actors.spawn_actor_from_class(unreal.StaticMeshActor,unreal.Vector(0,0,0),unreal.Rotator(0,0,0))
    if not actor:
        raise RuntimeError("Could not spawn shelf")
    try:
        actor.set_actor_label("Sunlit Shelf - Sand and Bare Reef Banks")
        actor.set_editor_property("tags",[TAG])
        comp=actor.static_mesh_component
        comp.set_static_mesh(mesh)
        comp.set_collision_profile_name("BlockAll")
        comp.set_collision_enabled(unreal.CollisionEnabled.QUERY_ONLY)
        if material:
            comp.set_material(0,material)
    except Exception:
        actors.destroy_actor(actor)
        raise
    # Original deep backdrop remains; our outer edge sits 2 cm above it.
    for previous in old:
        actors.destroy_actor(previous)
    level=unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)
    if not level.save_current_level():
        raise RuntimeError("Map save failed; save L_OceanShowcase manually")
    log("500 x 500 m shelf saved. Launch the submarine near the original spawn and dive 10–25 m. No coral placed.")

if __name__=="__main__":
    build_seabed()
