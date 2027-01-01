"""Import mgladon.glb (rigged SkeletalMesh OR static StaticMesh with GPU swim shader)
and install one peaceful roaming Megalodon in L_OceanShowcase.

Run once outside Play in L_OceanShowcase after building C++:
Tools -> Execute Python Script -> Tools/UE5/setup_megalodon.py
"""
from pathlib import Path
import json
import struct
import sys
import unreal

PROJECT = Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0, str(PROJECT / "Tools" / "UE5"))
from setup_phase3_seabed import import_asset

DEST = "/Game/Assets/Wildlife/Megalodon"
MAT_ROOT = DEST + "/Materials"
TAG = "BeneathMegalodon"
MAP = "/Game/Maps/L_OceanShowcase"
EDIT = unreal.MaterialEditingLibrary
ASSETS = unreal.EditorAssetLibrary

# Travelling S-curve tail undulation driven by SharkOrigin & SharkForward params from AMegalodonRoamer::Tick.
SWIM_HLSL = """
float3 rel = WorldPos - SharkOrigin.xyz;
float3 fwd = normalize(SharkForward.xyz + float3(0.0001, 0.0, 0.0));
float3 right = normalize(cross(float3(0.0, 0.0, 1.0), fwd));
float along = clamp(-dot(rel, fwd) / max(HalfLength, 100.0), -1.0, 1.0);
float tailMask = smoothstep(-0.25, 1.0, along);
tailMask *= tailMask;
float wave = sin(Seconds * 2.7 - along * 3.2);
return right * (wave * tailMask * SwimAmplitude);
"""


def log(msg):
    unreal.log("[Megalodon] " + str(msg))


def extract_glb_textures(glb_path, out_dir):
    out_dir.mkdir(parents=True, exist_ok=True)
    with glb_path.open("rb") as f:
        magic, version, total_len = struct.unpack("<4sII", f.read(12))
        if magic != b"glTF" or version != 2:
            raise RuntimeError("Not a valid GLB v2: " + str(glb_path))
        jlen, jtype = struct.unpack("<I4s", f.read(8))
        gltf = json.loads(f.read(jlen).decode("utf-8"))
        bin_data = b""
        while f.tell() < total_len:
            hdr = f.read(8)
            if len(hdr) < 8:
                break
            clen, ctype = struct.unpack("<I4s", hdr)
            payload = f.read(clen)
            if ctype == b"BIN\x00":
                bin_data = payload
                break

    materials = gltf.get("materials", [])
    textures = gltf.get("textures", [])
    images = gltf.get("images", [])
    views = gltf.get("bufferViews", [])
    if not materials:
        return gltf, None, None

    def dump_tex(tex_info, suffix):
        if not tex_info:
            return None
        tidx = tex_info.get("index")
        if tidx is None or tidx >= len(textures):
            return None
        iidx = textures[tidx].get("source")
        if iidx is None or iidx >= len(images):
            return None
        img = images[iidx]
        bv_idx = img.get("bufferView")
        if bv_idx is None or bv_idx >= len(views):
            return None
        bv = views[bv_idx]
        off = bv.get("byteOffset", 0)
        ln = bv["byteLength"]
        mime = img.get("mimeType", "image/png")
        ext = ".jpg" if "jpeg" in mime or "jpg" in mime else ".png"
        out_path = out_dir / ("megalodon_" + suffix + ext)
        out_path.write_bytes(bin_data[off:off + ln])
        return out_path

    mat0 = materials[0]
    pbr = mat0.get("pbrMetallicRoughness", {})
    return gltf, dump_tex(pbr.get("baseColorTexture"), "basecolor"), dump_tex(mat0.get("normalTexture"), "normal")


def node(mat, cls, x, y):
    expr = EDIT.create_material_expression(mat, cls, x, y)
    if not expr:
        raise RuntimeError("Cannot create material expression " + cls.__name__)
    return expr


def connect(src, dst, dst_pin="", src_pin=""):
    if not EDIT.connect_material_expressions(src, src_pin, dst, dst_pin):
        raise RuntimeError("Connection failed: %s -> %s.%s" % (src, dst, dst_pin))


def build_swim_material(base_img, norm_img):
    base_tex = import_asset(base_img, MAT_ROOT, unreal.Texture2D)
    base_tex.set_editor_property("srgb", True)
    base_tex.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_DEFAULT)
    ASSETS.save_loaded_asset(base_tex)

    norm_tex = None
    if norm_img is not None:
        norm_tex = import_asset(norm_img, MAT_ROOT, unreal.Texture2D)
        norm_tex.set_editor_property("srgb", False)
        norm_tex.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_NORMALMAP)
        norm_tex.set_editor_property("flip_green_channel", True)
        ASSETS.save_loaded_asset(norm_tex)

    mat_name = "M_Megalodon_Swim"
    mat_path = MAT_ROOT + "/" + mat_name
    mat = (
        ASSETS.load_asset(mat_path)
        if ASSETS.does_asset_exist(mat_path)
        else unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            mat_name, MAT_ROOT, unreal.Material, unreal.MaterialFactoryNew()
        )
    )
    if not mat:
        raise RuntimeError("Failed to create material: " + mat_path)

    mat.set_editor_property("blend_mode", unreal.BlendMode.BLEND_OPAQUE)
    mat.set_editor_property("shading_model", unreal.MaterialShadingModel.MSM_DEFAULT_LIT)
    mat.set_editor_property("two_sided", False)
    try:
        mat.set_editor_property("used_with_nanite", True)
    except Exception:
        try:
            EDIT.set_material_usage(mat, unreal.MaterialUsage.MATUSAGE_NANITE)
        except Exception:
            pass

    EDIT.delete_all_material_expressions(mat)

    uv = node(mat, unreal.MaterialExpressionTextureCoordinate, -900, 0)
    uv.set_editor_property("coordinate_index", 0)

    base_sample = node(mat, unreal.MaterialExpressionTextureSample, -560, -80)
    base_sample.set_editor_property("texture", base_tex)
    base_sample.set_editor_property("sampler_type", unreal.MaterialSamplerType.SAMPLERTYPE_COLOR)
    connect(uv, base_sample, "UVs")
    if not EDIT.connect_material_property(base_sample, "RGB", unreal.MaterialProperty.MP_BASE_COLOR):
        raise RuntimeError("Base color wire failed for " + mat_name)

    rough = node(mat, unreal.MaterialExpressionConstant, -420, 180)
    rough.set_editor_property("r", 0.38)
    if not EDIT.connect_material_property(rough, "", unreal.MaterialProperty.MP_ROUGHNESS):
        raise RuntimeError("Roughness wire failed for " + mat_name)

    if norm_tex is not None:
        norm_sample = node(mat, unreal.MaterialExpressionTextureSample, -560, 320)
        norm_sample.set_editor_property("texture", norm_tex)
        norm_sample.set_editor_property("sampler_type", unreal.MaterialSamplerType.SAMPLERTYPE_NORMAL)
        connect(uv, norm_sample, "UVs")
        if not EDIT.connect_material_property(norm_sample, "RGB", unreal.MaterialProperty.MP_NORMAL):
            raise RuntimeError("Normal wire failed for " + mat_name)

    world_pos = node(mat, unreal.MaterialExpressionWorldPosition, -1200, 700)
    try:
        world_pos.set_editor_property(
            "world_position_shader_offset",
            unreal.WorldPositionIncludedOffsets.WPT_EXCLUDE_ALL_SHADER_OFFSETS,
        )
    except Exception:
        pass

    origin_param = node(mat, unreal.MaterialExpressionVectorParameter, -1200, 860)
    origin_param.set_editor_property("parameter_name", "SharkOrigin")
    origin_param.set_editor_property("default_value", unreal.LinearColor(0.0, 0.0, -1000.0, 1.0))

    fwd_param = node(mat, unreal.MaterialExpressionVectorParameter, -1200, 1060)
    fwd_param.set_editor_property("parameter_name", "SharkForward")
    fwd_param.set_editor_property("default_value", unreal.LinearColor(1.0, 0.0, 0.0, 0.0))

    half_len = node(mat, unreal.MaterialExpressionScalarParameter, -1200, 1260)
    half_len.set_editor_property("parameter_name", "HalfLength")
    half_len.set_editor_property("default_value", 900.0)

    amp = node(mat, unreal.MaterialExpressionScalarParameter, -1200, 1400)
    amp.set_editor_property("parameter_name", "SwimAmplitude")
    amp.set_editor_property("default_value", 115.0)

    pairs = [
        ("WorldPos", world_pos),
        ("SharkOrigin", origin_param),
        ("SharkForward", fwd_param),
        ("HalfLength", half_len),
        ("SwimAmplitude", amp),
        ("Seconds", node(mat, unreal.MaterialExpressionTime, -1200, 1540)),
    ]

    custom = node(mat, unreal.MaterialExpressionCustom, -520, 960)
    custom.set_editor_property("output_type", unreal.CustomMaterialOutputType.CMOT_FLOAT3)
    inputs = []
    for key, _ in pairs:
        pin = unreal.CustomInput()
        pin.set_editor_property("input_name", key)
        inputs.append(pin)
    custom.set_editor_property("inputs", inputs)
    custom.set_editor_property("code", SWIM_HLSL)
    for key, src in pairs:
        connect(src, custom, key)

    if not EDIT.connect_material_property(custom, "", unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET):
        raise RuntimeError("WPO swim wire failed for " + mat_name)

    EDIT.recompile_material(mat)
    stats = EDIT.get_statistics(mat)
    if stats.num_pixel_shader_instructions <= 0:
        raise RuntimeError("Material failed to compile: " + mat_name)
    if not ASSETS.save_loaded_asset(mat):
        raise RuntimeError("Save failed: " + mat_path)
    log("Built %s (PS=%d)" % (mat_name, stats.num_pixel_shader_instructions))
    return mat


def install():
    editor = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world = editor.get_editor_world()
    if editor.get_game_world() or not world or world.get_path_name().split(".")[0] != MAP:
        raise RuntimeError("Open L_OceanShowcase outside Play first.")

    source = PROJECT / "mgladon.glb"
    if not source.is_file():
        raise RuntimeError("Missing root mgladon.glb; pull main-unrealengine.")

    cls = unreal.load_class(None, "/Script/BeneathTheSilence.MegalodonRoamer")
    if not cls:
        raise RuntimeError("MegalodonRoamer class missing; close Unreal, rebuild C++, restart.")

    gltf, base_img, norm_img = extract_glb_textures(source, PROJECT / "Saved" / "MegalodonBuild")
    has_rig = bool(gltf.get("skins"))
    log("Source: %d skins, clips: %s" % (
        len(gltf.get("skins", [])), [a.get("name", "unnamed") for a in gltf.get("animations", [])]))

    skel_mesh = None
    swim_clip = None
    static_mesh = None

    if has_rig:
        task = unreal.AssetImportTask()
        task.filename = str(source)
        task.destination_path = DEST
        task.automated = True
        task.replace_existing = True
        task.save = True
        unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks([task])
        paths = set(str(p) for p in task.imported_object_paths)
        paths.update(ASSETS.list_assets(DEST, recursive=True, include_folder=False))
        imports = [ASSETS.load_asset(p) for p in sorted(paths)]
        meshes = [a for a in imports if isinstance(a, unreal.SkeletalMesh)]
        if not meshes:
            raise RuntimeError("Rigged GLB import returned no SkeletalMesh.")
        skel_mesh = meshes[0]
        skeleton = skel_mesh.get_editor_property("skeleton")
        clips = [a for a in imports if isinstance(a, unreal.AnimSequence) and a.get_editor_property("skeleton") == skeleton]
        swim_clip = next((a for a in clips if "swim" in a.get_name().lower()), clips[0] if len(clips) == 1 else None)
        for asset in [skel_mesh, skeleton] + clips:
            if asset:
                ASSETS.save_loaded_asset(asset)
    else:
        static_mesh = import_asset(source, DEST, unreal.StaticMesh)
        if base_img is not None:
            mat = build_swim_material(base_img, norm_img)
            slots = static_mesh.get_editor_property("static_materials")
            for i in range(len(slots)):
                static_mesh.set_material(i, mat)
        if not ASSETS.save_loaded_asset(static_mesh):
            raise RuntimeError("Could not save Megalodon StaticMesh.")

    actor_sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    previous = [a for a in actor_sub.get_all_level_actors() if TAG in [str(t) for t in a.tags]]
    actor = actor_sub.spawn_actor_from_class(cls, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
    if not actor:
        raise RuntimeError("Could not spawn Megalodon.")
    try:
        actor.set_actor_label("Megalodon - Peaceful Roamer")
        actor.set_editor_property("tags", [TAG])
        actor.set_editor_property("shark_mesh", skel_mesh)
        actor.set_editor_property("static_shark_mesh", static_mesh)
        actor.set_editor_property("swim_animation", swim_clip)
    except Exception:
        actor_sub.destroy_actor(actor)
        raise

    for old in previous:
        actor_sub.destroy_actor(old)

    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Map save failed; save manually.")

    mode = "skeletal (%s)" % (swim_clip.get_name() if swim_clip else "procedural") if skel_mesh else "static mesh + GPU swim"
    log("Installed Megalodon (%s) in L_OceanShowcase! Wait for shaders, then press Play." % mode)


if __name__ == "__main__":
    install()
