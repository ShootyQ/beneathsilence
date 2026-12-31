"""Explicit instanced-safe fish materials modeled directly on the proven
coral_materials.py pipeline, with built-in shader compilation diagnostics.

Avoids unverified WPO nodes (PreSkinnedLocalPosition / TransformPosition
Instance->TranslatedWorld) that can silently fail SM6 compilation and fall
back to flat grey WorldGridMaterial on InstancedStaticMeshComponents.
"""
import unreal
from fish_sources import color_source
from setup_phase3_seabed import import_asset
from coral_materials import bind_material

DEST = "/Game/Assets/ShelfLife/Materials586"


def _log_material_stats(tag, name, mat, tex_info):
    stats_str = "stats=unavailable"
    try:
        stats = unreal.MaterialEditingLibrary.get_statistics(mat)
        ps = stats.get_editor_property("num_pixel_shader_instructions")
        vs = stats.get_editor_property("num_vertex_shader_instructions")
        samplers = stats.get_editor_property("num_samplers")
        uvs = stats.get_editor_property("num_uv_scalars")
        stats_str = f"ps={ps} vs={vs} samplers={samplers} uv_scalars={uvs}"
    except Exception as exc:
        stats_str = f"stats_err={exc}"
    ism = False
    try:
        ism = bool(mat.get_editor_property("used_with_instanced_static_meshes"))
    except Exception:
        pass
    unreal.log(f"[{tag}] {name}: mat={mat.get_name()} ism={ism} {tex_info} {stats_str}")


def material_for(name, mesh, source, folder, index=0, animate=False, assign=True):
    """Build and optionally bind a verified, ISM-ready textured material for a fish mesh.

    The `animate` parameter is kept for call-site compatibility with existing
    setup scripts, but always emits the clean proven lit textured graph so fish
    never fall back to WorldGridMaterial.
    """
    assets = unreal.EditorAssetLibrary
    mat_folder = DEST + "/" + name
    mat_name = "M_" + name + "_Textured586"
    path = mat_folder + "/" + mat_name
    if assets.does_asset_exist(path):
        mat = assets.load_asset(path)
    else:
        mat = unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            mat_name, mat_folder, unreal.Material, unreal.MaterialFactoryNew()
        )
    if not mat:
        raise RuntimeError("Cannot create fish material: " + path)

    mat.set_editor_property("blend_mode", unreal.BlendMode.BLEND_OPAQUE)
    mat.set_editor_property("shading_model", unreal.MaterialShadingModel.MSM_DEFAULT_LIT)
    mat.set_editor_property("two_sided", True)

    # Enable InstancedStaticMesh shader permutations via BOTH property and
    # MaterialEditingLibrary (matches proven coral_materials.py workflow).
    try:
        mat.set_editor_property("used_with_instanced_static_meshes", True)
    except Exception:
        pass
    try:
        unreal.MaterialEditingLibrary.set_material_usage(
            mat, unreal.MaterialUsage.MATUSAGE_INSTANCED_STATIC_MESHES
        )
    except Exception:
        pass
    if not mat.get_editor_property("used_with_instanced_static_meshes"):
        raise RuntimeError("Instanced-mesh usage could not be enabled: " + path)

    edit = unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)

    def node(cls, x, y):
        n = edit.create_material_expression(mat, cls, x, y)
        if not n:
            raise RuntimeError("Cannot create " + cls.__name__)
        return n

    def wire(a, out, b, inp):
        if not edit.connect_material_expressions(a, out, b, inp):
            raise RuntimeError(f"Cannot connect {a.get_class().get_name()}.{out} -> {b.get_class().get_name()}.{inp}")

    def output(a, out, prop):
        if not edit.connect_material_property(a, out, prop):
            raise RuntimeError(f"Cannot connect {a.get_class().get_name()}.{out} -> {prop}")

    def constant(v, x, y):
        n = node(unreal.MaterialExpressionConstant, x, y)
        n.set_editor_property("r", float(v))
        return n

    color = color_source(source, folder)
    tex_info = "vertex_color"
    if color:
        # Import the exact extracted PNG explicitly into this material's folder.
        texture = import_asset(color, mat_folder, unreal.Texture2D)
        texture.set_editor_property("srgb", True)
        texture.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_DEFAULT)
        if not assets.save_loaded_asset(texture):
            raise RuntimeError("Cannot save fish color texture: " + color.name)

        uv = node(unreal.MaterialExpressionTextureCoordinate, -900, 0)
        uv.set_editor_property("coordinate_index", 0)

        sample = node(unreal.MaterialExpressionTextureSample, -620, 0)
        sample.set_editor_property("texture", texture)
        sample.set_editor_property("sampler_type", unreal.MaterialSamplerType.SAMPLERTYPE_COLOR)
        wire(uv, "", sample, "UVs")
        rgb_pin = "RGB"

        try:
            tw = texture.blueprint_get_size_x()
            th = texture.blueprint_get_size_y()
            tex_info = f"tex={texture.get_name()}({tw}x{th},sRGB={texture.get_editor_property('srgb')})"
        except Exception:
            tex_info = f"tex={texture.get_name()}"
    else:
        sample = node(unreal.MaterialExpressionVertexColor, -620, 0)
        rgb_pin = ""

    output(sample, rgb_pin, unreal.MaterialProperty.MP_BASE_COLOR)
    output(constant(0.62, -320, 200), "", unreal.MaterialProperty.MP_ROUGHNESS)
    output(constant(0.20, -320, 300), "", unreal.MaterialProperty.MP_SPECULAR)

    # Daylight-only albedo fill controlled at runtime by AShelfLife::UpdateLight.
    # Default 0.0 keeps fish completely unlit/natural at night and in deep water.
    fill = node(unreal.MaterialExpressionScalarParameter, -620, 240)
    fill.set_editor_property("parameter_name", "FishColorFill")
    fill.set_editor_property("default_value", 0.0)
    ambient = node(unreal.MaterialExpressionMultiply, -320, 110)
    wire(sample, rgb_pin, ambient, "A")
    wire(fill, "", ambient, "B")
    output(ambient, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)

    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat):
        raise RuntimeError("Cannot save fish material: " + path)
    if assign and mesh is not None:
        bind_material(mesh, mat)
    _log_material_stats("FishFix586", name, mat, tex_info)
    return mat
