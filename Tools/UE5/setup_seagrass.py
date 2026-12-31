"""Import the SeaFloor seagrass GLBs, build GPU-swaying instanced materials,
and place the ASeagrassMeadows manager in L_OceanShowcase.

Run once outside Play in L_OceanShowcase after building the C++ editor target:
Tools -> Execute Python Script -> Tools/UE5/setup_seagrass.py
"""
import json
import struct
import sys
from pathlib import Path
import unreal

PROJECT = Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0, str(PROJECT / "Tools" / "UE5"))
from setup_phase3_seabed import import_asset, MAP

DEST = "/Game/Assets/SeaFloor"
MAT_ROOT = DEST + "/Materials"
TAG = "BeneathSeagrass"
EDIT = unreal.MaterialEditingLibrary
ASSETS = unreal.EditorAssetLibrary

# (asset_name, glb_filename, tip_sway_cm, angular_rate, nominal_height_cm)
SPECIES = (
    ("green_seagrass", "greenseagrass.glb", 16.0, 1.35, 112.0),
    ("red_seagrass", "redseagrass.glb", 13.0, 1.25, 94.0),
    ("teal_seagrass", "tealseagrass.glb", 11.0, 1.45, 88.0),
)

# Root-anchored underwater current sway:
# - RootZ comes from PerInstanceCustomData[0] (exact sand Z set by ASeagrassMeadows)
# - bend^2 keeps roots locked in the sand while tips sweep gracefully
# - WorldPos phase creates a traveling ocean swell across the whole meadow
# - PerInstanceRandom breaks up uniformity between neighboring tufts
# - Slight -Z dip preserves blade length when leaning
SWAY_HLSL = """
float h = saturate((WorldPos.z - RootZ) / max(Height, 10.0));
float bend = smoothstep(0.06, 1.0, h);
bend *= bend;
float phase = Seed * 6.2831853;
float waveCoord = WorldPos.x * 0.0022 + WorldPos.y * 0.0015;
float t = Seconds * Rate * (0.90 + 0.20 * Seed);
float surge = 0.58 * sin(Seconds * 0.92 - waveCoord - h * 0.65)
            + 0.28 * sin(t + phase - h * 1.15)
            + 0.14 * sin(t * 2.13 + phase * 1.3 - h * 1.85);
float crossFlow = 0.26 * sin(t * 0.81 + phase * 0.7 - waveCoord * 0.6 - h * 0.75);
float d = bend * Amplitude * Gain;
return float3(0.82 * surge - 0.57 * crossFlow,
              0.57 * surge + 0.82 * crossFlow,
             -0.12 * surge * surge) * d;
"""


def log(msg):
    unreal.log("[Seagrass] " + str(msg))


def extract_glb_textures(glb_path, out_dir, prefix):
    """Extract embedded baseColor and normal textures from a GLB into out_dir."""
    out_dir.mkdir(parents=True, exist_ok=True)
    with open(glb_path, "rb") as f:
        magic, version, total_len = struct.unpack("<4sII", f.read(12))
        if magic != b"glTF":
            raise RuntimeError("Not a valid GLB file: " + str(glb_path))
        json_len, json_type = struct.unpack("<I4s", f.read(8))
        gltf = json.loads(f.read(json_len).decode("utf-8"))
        bin_data = b""
        while f.tell() < total_len:
            hdr = f.read(8)
            if len(hdr) < 8:
                break
            c_len, c_type = struct.unpack("<I4s", hdr)
            payload = f.read(c_len)
            if c_type == b"BIN\x00":
                bin_data = payload
                break

    materials = gltf.get("materials", [])
    textures = gltf.get("textures", [])
    images = gltf.get("images", [])
    views = gltf.get("bufferViews", [])
    if not materials:
        return None, None

    def dump_tex(tex_info, suffix):
        if not tex_info:
            return None
        tex_idx = tex_info.get("index")
        if tex_idx is None or tex_idx >= len(textures):
            return None
        img_idx = textures[tex_idx].get("source")
        if img_idx is None or img_idx >= len(images):
            return None
        img = images[img_idx]
        bv_idx = img.get("bufferView")
        if bv_idx is None or bv_idx >= len(views):
            return None
        bv = views[bv_idx]
        offset = bv.get("byteOffset", 0)
        length = bv["byteLength"]
        mime = img.get("mimeType", "image/png")
        ext = ".jpg" if "jpeg" in mime or "jpg" in mime else ".png"
        out_path = out_dir / (prefix + "_" + suffix + ext)
        out_path.write_bytes(bin_data[offset:offset + length])
        return out_path

    mat0 = materials[0]
    pbr = mat0.get("pbrMetallicRoughness", {})
    base_path = dump_tex(pbr.get("baseColorTexture"), "basecolor")
    norm_path = dump_tex(mat0.get("normalTexture"), "normal")
    return base_path, norm_path


def generate_lods(mesh):
    try:
        editor = unreal.get_editor_subsystem(unreal.StaticMeshEditorSubsystem)
        settings = [
            unreal.StaticMeshReductionSettings(percent_triangles=p, screen_size=s)
            for p, s in ((1.0, 1.0), (0.30, 0.22), (0.10, 0.08), (0.035, 0.03))
        ]
        options = unreal.StaticMeshReductionOptions(
            auto_compute_lod_screen_size=False,
            reduction_settings=settings,
        )
        result = editor.set_lods(mesh, options)
        if result < 0:
            raise RuntimeError("LOD generation returned " + str(result))
        log("Generated %d LODs for %s" % (result, mesh.get_name()))
        return True
    except Exception as exc:
        unreal.log_warning("[Seagrass] LOD reduction unavailable for %s: %s" % (mesh.get_name(), exc))
        return False


def node(mat, cls, x, y):
    expr = EDIT.create_material_expression(mat, cls, x, y)
    if not expr:
        raise RuntimeError("Cannot create material expression " + cls.__name__)
    return expr


def connect(src, dst, dst_pin="", src_pin=""):
    if not EDIT.connect_material_expressions(src, src_pin, dst, dst_pin):
        raise RuntimeError("Connection failed: %s.%s -> %s.%s" % (src, src_pin, dst, dst_pin))


def build_sway_material(name, mesh, base_img, norm_img, amplitude, rate, nominal_height):
    folder = MAT_ROOT + "/" + name
    base_tex = import_asset(base_img, folder, unreal.Texture2D)
    base_tex.set_editor_property("srgb", True)
    base_tex.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_DEFAULT)
    ASSETS.save_loaded_asset(base_tex)

    norm_tex = None
    if norm_img is not None:
        norm_tex = import_asset(norm_img, folder, unreal.Texture2D)
        norm_tex.set_editor_property("srgb", False)
        norm_tex.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_NORMALMAP)
        norm_tex.set_editor_property("flip_green_channel", True)
        ASSETS.save_loaded_asset(norm_tex)

    mat_name = "M_Seagrass_" + name
    mat_path = folder + "/" + mat_name
    mat = (
        ASSETS.load_asset(mat_path)
        if ASSETS.does_asset_exist(mat_path)
        else unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            mat_name, folder, unreal.Material, unreal.MaterialFactoryNew()
        )
    )
    if not mat:
        raise RuntimeError("Failed to create material: " + mat_path)

    mat.set_editor_property("blend_mode", unreal.BlendMode.BLEND_MASKED)
    mat.set_editor_property("shading_model", unreal.MaterialShadingModel.MSM_DEFAULT_LIT)
    mat.set_editor_property("two_sided", True)
    mat.set_editor_property("dither_opacity_mask", True)
    mat.set_editor_property("dithered_lod_transition", True)
    try:
        mat.set_editor_property("used_with_instanced_static_meshes", True)
    except Exception:
        EDIT.set_material_usage(mat, unreal.MaterialUsage.MATUSAGE_INSTANCED_STATIC_MESHES)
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
    rough.set_editor_property("r", 0.72)
    if not EDIT.connect_material_property(rough, "", unreal.MaterialProperty.MP_ROUGHNESS):
        raise RuntimeError("Roughness wire failed for " + mat_name)

    if norm_tex is not None:
        norm_sample = node(mat, unreal.MaterialExpressionTextureSample, -560, 320)
        norm_sample.set_editor_property("texture", norm_tex)
        norm_sample.set_editor_property("sampler_type", unreal.MaterialSamplerType.SAMPLERTYPE_NORMAL)
        connect(uv, norm_sample, "UVs")
        if not EDIT.connect_material_property(norm_sample, "RGB", unreal.MaterialProperty.MP_NORMAL):
            raise RuntimeError("Normal wire failed for " + mat_name)

    # Smooth dithered distance cull fade matching coral colonies.
    fade = node(mat, unreal.MaterialExpressionPerInstanceFadeAmount, -420, 560)
    if not EDIT.connect_material_property(fade, "", unreal.MaterialProperty.MP_OPACITY_MASK):
        raise RuntimeError("OpacityMask fade wire failed for " + mat_name)

    # GPU World Position Offset sway using 100% UE 5.9 verified material expressions.
    gain = node(mat, unreal.MaterialExpressionScalarParameter, -1200, 1240)
    gain.set_editor_property("parameter_name", "SwayGain")
    gain.set_editor_property("default_value", 1.0)

    world_pos = node(mat, unreal.MaterialExpressionWorldPosition, -1200, 920)
    try:
        world_pos.set_editor_property(
            "world_position_shader_offset",
            unreal.WorldPositionIncludedOffsets.WPT_EXCLUDE_ALL_SHADER_OFFSETS,
        )
    except Exception:
        pass

    # PerInstanceCustomData[0] is populated with each tuft's exact sand RootZ in ASeagrassMeadows.
    root_z = node(mat, unreal.MaterialExpressionPerInstanceCustomData, -1200, 760)

    pairs = [
        ("RootZ", root_z),
        ("WorldPos", world_pos),
        ("Seed", node(mat, unreal.MaterialExpressionPerInstanceRandom, -1200, 1080)),
        ("Seconds", node(mat, unreal.MaterialExpressionTime, -1200, 1400)),
        ("Gain", gain),
    ]
    for key, val in (
        ("Height", float(nominal_height)),
        ("Amplitude", float(amplitude)),
        ("Rate", float(rate)),
    ):
        c = node(mat, unreal.MaterialExpressionConstant, -1200, 760 + len(pairs) * 150)
        c.set_editor_property("r", val)
        pairs.append((key, c))

    custom = node(mat, unreal.MaterialExpressionCustom, -520, 960)
    custom.set_editor_property("output_type", unreal.CustomMaterialOutputType.CMOT_FLOAT3)
    inputs = []
    for key, _ in pairs:
        pin = unreal.CustomInput()
        pin.set_editor_property("input_name", key)
        inputs.append(pin)
    custom.set_editor_property("inputs", inputs)
    custom.set_editor_property("code", SWAY_HLSL)
    for key, src in pairs:
        connect(src, custom, key)

    if not EDIT.connect_material_property(custom, "", unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET):
        raise RuntimeError("WPO sway wire failed for " + mat_name)

    EDIT.recompile_material(mat)
    stats = EDIT.get_statistics(mat)
    if stats.num_pixel_shader_instructions <= 0:
        raise RuntimeError("Material failed to compile (0 PS instructions): " + mat_name)

    if not ASSETS.save_loaded_asset(mat):
        raise RuntimeError("Save failed: " + mat_path)

    log("Built %s (PS=%d, height=%.0fcm, sway=%.1fcm)" % (
        mat_name, stats.num_pixel_shader_instructions, nominal_height, amplitude))
    return mat


def bind_material(mesh, mat):
    slots = mesh.get_editor_property("static_materials")
    if not slots:
        raise RuntimeError("Mesh has no material slots: " + mesh.get_name())
    for i in range(len(slots)):
        mesh.set_material(i, mat)
    if not ASSETS.save_loaded_asset(mesh):
        raise RuntimeError("Could not save mesh: " + mesh.get_name())


def install():
    editor = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world = editor.get_editor_world()
    current = world.get_path_name().split(".")[0] if world else ""
    if editor.get_game_world() or current != MAP:
        raise RuntimeError("Open L_OceanShowcase outside Play before running setup_seagrass.py.")

    cls = unreal.load_class(None, "/Script/BeneathTheSilence.SeagrassMeadows")
    if not cls:
        raise RuntimeError("Rebuild BeneathTheSilenceEditor C++ target and restart Unreal first.")

    raw_dir = PROJECT / "RawAssets" / "Models" / "SeaFloor"
    work_dir = PROJECT / "Saved" / "SeagrassBuild"

    meshes = []
    materials = []
    lods_ok = True

    for name, filename, amplitude, rate, nominal_height in SPECIES:
        glb = raw_dir / filename
        if not glb.is_file():
            raise RuntimeError("Missing seagrass GLB: " + str(glb))
        base_img, norm_img = extract_glb_textures(glb, work_dir, name)
        if not base_img:
            raise RuntimeError("No embedded baseColor texture found in " + str(glb))
        mesh = import_asset(glb, DEST + "/" + name, unreal.StaticMesh)
        if not generate_lods(mesh):
            lods_ok = False
        mat = build_sway_material(name, mesh, base_img, norm_img, amplitude, rate, nominal_height)
        bind_material(mesh, mat)
        meshes.append(mesh)
        materials.append(mat)

    actors_sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    existing = actors_sub.get_all_level_actors()

    actor = actors_sub.spawn_actor_from_class(cls, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
    if not actor:
        raise RuntimeError("Could not spawn ASeagrassMeadows actor.")
    try:
        actor.set_actor_label("Seagrass - Shallow Reef Meadows")
        actor.set_editor_property("tags", [TAG])
        actor.set_editor_property("grass_meshes", meshes)
        actor.set_editor_property("sway_materials", materials)
        if not lods_ok:
            actor.set_editor_property("max_instances", 2600)
            unreal.log_warning("[Seagrass] Lowered max_instances to 2600 because LOD reduction was unavailable.")
    except Exception:
        actors_sub.destroy_actor(actor)
        raise

    for old in existing:
        if TAG in [str(t) for t in old.tags]:
            actors_sub.destroy_actor(old)

    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Map save failed; please save L_OceanShowcase manually.")

    log("Installed 3 swaying seagrass species and SeagrassMeadows actor in L_OceanShowcase. Wait for shaders, then press Play!")


if __name__ == "__main__":
    install()
