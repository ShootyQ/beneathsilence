"""Explicit base-color materials for the textured Meshy reef kit.

Do not rely on Interchange's embedded GLB material graph or automatic
material-usage detection for runtime HISM batches.
"""
import unreal
from setup_phase3_seabed import import_asset

DEST="/Game/Assets/CoralColonies/ExplicitMaterials"

def source_for(raw, phrase):
    matches=[p for p in raw.glob("*/**/*.obj") if phrase.lower() in p.stem.lower()]
    if len(matches)!=1:
        raise RuntimeError("Expected one textured OBJ for "+phrase+", found "+str(len(matches)))
    return matches[0]

def diffuse_path(obj):
    # The ten committed Meshy exports all have an adjacent single-material MTL.
    mtl=obj.with_suffix(".mtl")
    if not mtl.is_file():
        raise RuntimeError("Missing material file: "+str(mtl))
    for line in mtl.read_text(encoding="utf-8-sig").splitlines():
        parts=line.strip().split(None,1)
        if len(parts)==2 and parts[0].lower()=="map_kd":
            image=mtl.parent/parts[1]
            if not image.is_file():
                raise RuntimeError("Missing original color texture: "+str(image))
            return image
    raise RuntimeError("No map_Kd in "+str(mtl))

def enable_distance_fade(mat):
    # Masked temporal dither preserves original opaque color close up.
    mat.set_editor_property("blend_mode",unreal.BlendMode.BLEND_MASKED)
    mat.set_editor_property("dither_opacity_mask",True)
    mat.set_editor_property("dithered_lod_transition",True)
    edit=unreal.MaterialEditingLibrary
    fade=edit.create_material_expression(mat,unreal.MaterialExpressionPerInstanceFadeAmount,-400,600)
    if not edit.connect_material_property(fade,"",unreal.MaterialProperty.MP_OPACITY_MASK):
        raise RuntimeError("Could not connect coral distance fade: "+mat.get_name())
    edit.recompile_material(mat)
    if not unreal.EditorAssetLibrary.save_loaded_asset(mat):
        raise RuntimeError("Could not save distance fade: "+mat.get_name())

def make_material(name, obj):
    image=diffuse_path(obj)
    assets=unreal.EditorAssetLibrary
    folder=DEST+"/"+name
    tex=import_asset(image,folder,unreal.Texture2D)
    tex.set_editor_property("srgb",True)
    tex.set_editor_property("compression_settings",unreal.TextureCompressionSettings.TC_DEFAULT)
    if not assets.save_loaded_asset(tex):
        raise RuntimeError("Could not save "+image.name)
    asset_name="M_"+name+"_Textured"
    path=folder+"/"+asset_name
    mat=assets.load_asset(path) if assets.does_asset_exist(path) else unreal.AssetToolsHelpers.get_asset_tools().create_asset(asset_name,folder,unreal.Material,unreal.MaterialFactoryNew())
    if not mat:
        raise RuntimeError("Material creation failed: "+path)
    mat.set_editor_property("blend_mode",unreal.BlendMode.BLEND_OPAQUE)
    mat.set_editor_property("shading_model",unreal.MaterialShadingModel.MSM_DEFAULT_LIT)
    mat.set_editor_property("two_sided",True)
    # Critical for dynamically created HierarchicalInstancedStaticMeshComponents;
    # precompile the proper shader permutations before Play, not on first draw.
    try:
        mat.set_editor_property("used_with_instanced_static_meshes",True)
    except Exception:
        unreal.MaterialEditingLibrary.set_material_usage(mat,unreal.MaterialUsage.MATUSAGE_INSTANCED_STATIC_MESHES)
    if not mat.get_editor_property("used_with_instanced_static_meshes"):
        raise RuntimeError("Instanced-mesh usage could not be enabled: "+path)
    edit=unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)
    sample=edit.create_material_expression(mat,unreal.MaterialExpressionTextureSample,-550,0)
    if not sample:
        raise RuntimeError("Texture sample creation failed: "+name)
    sample.set_editor_property("texture",tex)
    sample.set_editor_property("sampler_type",unreal.MaterialSamplerType.SAMPLERTYPE_COLOR)
    uv=edit.create_material_expression(mat,unreal.MaterialExpressionTextureCoordinate,-850,0)
    uv.set_editor_property("coordinate_index",0)
    if not edit.connect_material_expressions(uv,"",sample,"UVs"):
        raise RuntimeError("UV0 connection failed: "+name)
    rough=edit.create_material_expression(mat,unreal.MaterialExpressionConstant,-400,250)
    rough.set_editor_property("r",.78)
    if not edit.connect_material_property(sample,"RGB",unreal.MaterialProperty.MP_BASE_COLOR):
        raise RuntimeError("Base color connection failed: "+name)
    if not edit.connect_material_property(rough,"",unreal.MaterialProperty.MP_ROUGHNESS):
        raise RuntimeError("Roughness connection failed: "+name)
    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat):
        raise RuntimeError("Could not save "+path)
    unreal.log("[CoralTexture] "+name+" uses "+tex.get_path_name()+" (UV0, instanced shader enabled)")
    enable_distance_fade(mat)
    return mat

def bind_material(mesh,mat):
    if not mesh:
        raise RuntimeError("Missing imported coral mesh")
    slots=mesh.get_editor_property("static_materials")
    if not slots:
        raise RuntimeError("Mesh has no material slots: "+mesh.get_name())
    editor=unreal.get_editor_subsystem(unreal.StaticMeshEditorSubsystem)
    num_uv=editor.get_num_uv_channels(mesh,0)
    if num_uv<1:
        raise RuntimeError("Mesh has no UV channel: "+mesh.get_name())
    for index in range(len(slots)):
        mesh.set_material(index,mat)
    for index in range(len(slots)):
        if mesh.get_material(index)!=mat:
            raise RuntimeError("Material assignment failed: "+mesh.get_name())
    if not unreal.EditorAssetLibrary.save_loaded_asset(mesh):
        raise RuntimeError("Could not save mesh: "+mesh.get_name())
    unreal.log("[CoralTexture] Bound "+mat.get_name()+" to "+mesh.get_name()+" ("+str(len(slots))+" slots, "+str(num_uv)+" UV channels)")
