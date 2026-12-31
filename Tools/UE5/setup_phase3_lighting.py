"""Phase 3.2: replace only the existing shelf's material, and remove the
stock ocean underwater post-process overlay. No terrain reimport or map rebuild.
Run inside Unreal Editor with L_OceanShowcase open, outside Play mode.
"""
from pathlib import Path
import os
import sys
import unreal

PROJECT = unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir())
sys.path.insert(0, os.path.join(PROJECT, "Tools", "UE5"))
import seabed_geometry
from setup_phase3_seabed import import_asset, MAP, DEST, TAG

def log(message):
    unreal.log("[ShelfLight] " + str(message))

def create_shelf_material(folder, name="M_SunlitSand_TransmittedDaylight", archipelago=False, natural=False, shared_caustics=False):
    # Independent asset; the original PBR material is preserved for rollback.
    color = import_asset(folder / ("natural_sand_color.png" if natural else "shelf_sand_color.png"), DEST+"/LightTextures", unreal.Texture2D)
    normal = import_asset(folder / ("natural_sand_normal.png" if natural else "shelf_sand_normal.png"), DEST+"/LightTextures", unreal.Texture2D)
    normal.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_NORMALMAP)
    normal.set_editor_property("srgb", False)
    normal.set_editor_property("flip_green_channel", True)
    unreal.EditorAssetLibrary.save_loaded_asset(normal)

    path = DEST+"/"+name
    assets = unreal.EditorAssetLibrary
    mat = assets.load_asset(path) if assets.does_asset_exist(path) else None
    if not mat:
        mat = unreal.AssetToolsHelpers.get_asset_tools().create_asset(name, DEST, unreal.Material, unreal.MaterialFactoryNew())
    if not mat:
        raise RuntimeError("Failed to create "+path)

    edit = unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)

    def node(cls,x,y):
        result = edit.create_material_expression(mat,cls,x,y)
        if result is None:
            raise RuntimeError("Unable to create "+cls.__name__)
        return result
    def wire(source,output,target,input_name):
        if not edit.connect_material_expressions(source,output,target,input_name):
            raise RuntimeError("Failed connection: "+str(input_name))
    def output(source,out,prop):
        if not edit.connect_material_property(source,out,prop):
            raise RuntimeError("Failed material output: "+str(prop))

    base = node(unreal.MaterialExpressionTextureSample,-1000,0)
    base.set_editor_property("texture",color)
    normal_node = node(unreal.MaterialExpressionTextureSample,-1000,500)
    normal_node.set_editor_property("texture",normal)
    normal_node.set_editor_property("sampler_type",unreal.MaterialSamplerType.SAMPLERTYPE_NORMAL)
    rough = node(unreal.MaterialExpressionConstant,-500,550)
    rough.set_editor_property("r",0.87)
    world = node(unreal.MaterialExpressionWorldPosition,-1260,-420)

    # Existing tile UVs cover 2.8m; the new irregular sand bitmap spans 12m.
    if natural:
        uv=node(unreal.MaterialExpressionTextureCoordinate,-1350,250)
        uv.set_editor_property("u_tiling",2.8/12.0)
        uv.set_editor_property("v_tiling",2.8/12.0)
        wire(uv,"",base,"UVs")
        wire(uv,"",normal_node,"UVs")
        macro_uv=node(unreal.MaterialExpressionTextureCoordinate,-1350,720)
        macro_uv.set_editor_property("u_tiling",2.8/45.0)
        macro_uv.set_editor_property("v_tiling",2.8/45.0)
        macro=node(unreal.MaterialExpressionTextureSample,-1100,800)
        macro.set_editor_property("texture",color)
        wire(macro_uv,"",macro,"UVs")
        macro_strength=node(unreal.MaterialExpressionMultiply,-870,850)
        macro_strength.set_editor_property("const_b",0.65)
        wire(macro,"R",macro_strength,"A")
        macro_offset=node(unreal.MaterialExpressionAdd,-660,850)
        macro_offset.set_editor_property("const_b",0.62)
        wire(macro_strength,"",macro_offset,"A")
        macro_color=node(unreal.MaterialExpressionMultiply,-440,120)
        wire(base,"RGB",macro_color,"A")
        wire(macro_offset,"",macro_color,"B")

    # Use ordinary material nodes (no custom HLSL compiler dependency).
    # Two counter-moving caustic textures break up the obvious repeating pattern.
    color_source = macro_color if natural else base
    color_output = "" if natural else "RGB"
    if not shared_caustics:
        try:
            raw_caustics=Path(PROJECT)/"RawAssets"/"Textures"/"Seafloor"/"caustics.png"
            caustics=import_asset(raw_caustics, DEST+"/LightTextures", unreal.Texture2D)
            caustics.set_editor_property("srgb",False)
            unreal.EditorAssetLibrary.save_loaded_asset(caustics)
            samplers=[]
            for i,(sx,sy) in enumerate(((0.035,0.017),(-0.023,0.028))):
                panner=node(unreal.MaterialExpressionPanner,-1500,-350-i*300)
                panner.set_editor_property("speed_x",sx)
                panner.set_editor_property("speed_y",sy)
                if natural:
                    pattern=node(unreal.MaterialExpressionTextureCoordinate,-1750,-350-i*300)
                    pattern.set_editor_property("u_tiling",(0.71,1.13)[i])
                    pattern.set_editor_property("v_tiling",(0.71,1.13)[i])
                    wire(pattern,"",panner,"Coordinate")
                tex=node(unreal.MaterialExpressionTextureSample,-1250,-350-i*300)
                tex.set_editor_property("texture",caustics)
                tex.set_editor_property("sampler_type",unreal.MaterialSamplerType.SAMPLERTYPE_LINEAR_COLOR)
                wire(panner,"",tex,"UVs")
                samplers.append(tex)
            blend=node(unreal.MaterialExpressionAdd,-950,-380)
            wire(samplers[0],"R",blend,"A")
            wire(samplers[1],"R",blend,"B")
            amplitude=node(unreal.MaterialExpressionMultiply,-730,-380)
            amplitude.set_editor_property("const_b",0.55 if natural else 0.23)
            wire(blend,"",amplitude,"A")
            offset=node(unreal.MaterialExpressionAdd,-530,-380)
            offset.set_editor_property("const_b",0.82 if natural else 0.92)
            wire(amplitude,"",offset,"A")
            caustic_mul=node(unreal.MaterialExpressionMultiply,-270,-180)
            wire(color_source,color_output,caustic_mul,"A")
            wire(offset,"",caustic_mul,"B")
            if natural:
                wet_mask=node(unreal.MaterialExpressionComponentMask,-900,-1200)
                for channel in ("r","g","b","a"):
                    wet_mask.set_editor_property(channel,channel=="b")
                wire(world,"",wet_mask,"")
                wet_scale=node(unreal.MaterialExpressionMultiply,-690,-1200)
                wet_scale.set_editor_property("const_b",-0.01)
                wire(wet_mask,"",wet_scale,"A")
                wet_sat=node(unreal.MaterialExpressionSaturate,-470,-1200)
                wire(wet_scale,"",wet_sat,"")
                wet_mix=node(unreal.MaterialExpressionLinearInterpolate,-120,-180)
                wire(color_source,color_output,wet_mix,"A")
                wire(caustic_mul,"",wet_mix,"B")
                wire(wet_sat,"",wet_mix,"Alpha")
                color_source=wet_mix
            else:
                color_source=caustic_mul
            color_output=""
        except Exception as exc:
            unreal.log_warning("[ShelfLight] Caustic graph unavailable, using plain sand: "+str(exc))

    # The strength is controlled by the submarine at runtime; zero in the
    # editor/on recovery/night. World depth also fades the contribution:
    # full at Z >= -25m, zero at Z <= -75m.
    ambient=node(unreal.MaterialExpressionScalarParameter,-1000,240)
    ambient.set_editor_property("parameter_name","ShelfDaylight")
    ambient.set_editor_property("default_value",0.0)
    mask=node(unreal.MaterialExpressionComponentMask,-1000,-850)
    for channel in ("r","g","b","a"):
        mask.set_editor_property(channel,channel=="b")
    wire(world,"",mask,"")
    add=node(unreal.MaterialExpressionAdd,-760,-850)
    add.set_editor_property("const_b",7500.0)
    wire(mask,"",add,"A")
    scale=node(unreal.MaterialExpressionMultiply,-530,-850)
    scale.set_editor_property("const_b",0.0002)
    wire(add,"",scale,"A")
    sat=node(unreal.MaterialExpressionSaturate,-330,-850)
    wire(scale,"",sat,"")
    strength=node(unreal.MaterialExpressionMultiply,-130,-580)
    wire(ambient,"",strength,"A")
    wire(sat,"",strength,"B")
    emissive=node(unreal.MaterialExpressionMultiply,100,-300)
    wire(color_source,color_output,emissive,"A")
    wire(strength,"",emissive,"B")

    if archipelago:
        # Color0 is white underwater and shifts to muted dry ground at the beaches.
        tint=node(unreal.MaterialExpressionVertexColor,-750,820)
        tinted=node(unreal.MaterialExpressionMultiply,50,500)
        wire(color_source,color_output,tinted,"A")
        wire(tint,"RGB",tinted,"B")
        color_source,color_output=tinted,""
        # Prevent sub daylight from illuminating exposed island ground.
        below=node(unreal.MaterialExpressionMultiply,-300,-1100)
        below.set_editor_property("const_b",-0.01)
        wire(mask,"",below,"A")
        below_clamped=node(unreal.MaterialExpressionSaturate,-70,-1100)
        wire(below,"",below_clamped,"")
        wet_emissive=node(unreal.MaterialExpressionMultiply,350,-300)
        wire(emissive,"",wet_emissive,"A")
        wire(below_clamped,"",wet_emissive,"B")
        emissive=wet_emissive

    output(color_source,color_output,unreal.MaterialProperty.MP_BASE_COLOR)
    output(normal_node,"RGB",unreal.MaterialProperty.MP_NORMAL)
    output(rough,"",unreal.MaterialProperty.MP_ROUGHNESS)
    output(emissive,"",unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat):
        raise RuntimeError("Material save failed")
    return mat

def update_lighting():
    editor=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world=editor.get_editor_world()
    current=world.get_path_name().split(".")[0] if world else ""
    if current != MAP:
        raise RuntimeError("Open L_OceanShowcase first, not "+current)
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    shelves=[a for a in actors if TAG in [str(t) for t in a.tags]]
    if len(shelves)!=1:
        raise RuntimeError("Phase 3 lighting repair is for the original shelf only. For the archipelago rerun Phase 5.1.")
    folder=Path(PROJECT)/"Saved"/"SeabedBuild"
    folder.mkdir(parents=True,exist_ok=True)
    if not all((folder/name).is_file() for name in ("shelf_sand_color.png","shelf_sand_normal.png")):
        seabed_geometry.make_sand_maps(folder)
    material=create_shelf_material(folder)
    shelves[0].static_mesh_component.set_material(0, material)
    log("New daylight-adjustable sand material assigned to "+shelves[0].get_actor_label())

    # Stop stacking Epic's default underwater fullscreen effect with the
    # submarine's depth-dependent fog. Leave the water surface/waves alone.
    ocean_cls=getattr(unreal,"WaterBodyOcean",None)
    disabled=0
    if ocean_cls is not None:
        for actor in actors:
            if not isinstance(actor,ocean_cls):
                continue
            try:
                comp=actor.get_water_body_component()
                settings=comp.get_editor_property("underwater_post_process_settings")
                settings.set_editor_property("enabled",False)
                comp.set_editor_property("underwater_post_process_settings",settings)
                disabled+=1
                log("Disabled stock underwater post-process on "+actor.get_actor_label())
            except Exception as exc:
                unreal.log_warning("[ShelfLight] Could not disable stock water post-process: "+str(exc))
    if not disabled:
        unreal.log_warning("[ShelfLight] No ocean overlay changed. If still blue, select MainOcean -> Underwater Post Process Settings -> Enabled off manually.")
    level=unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)
    if not level.save_current_level():
        raise RuntimeError("Level save failed; save current map manually.")
    log("Saved. Play, launch the sub, choose Morning/Noon and adjust Shelf Daylight (0-6).")

if __name__=="__main__":
    update_lighting()
