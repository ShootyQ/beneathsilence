"""Install R/V Savvy real-ship visual overhaul in Unreal Engine 5.9.

Run inside Unreal Engine 5.9 Editor (outside Play) via:
    Tools -> Execute Python Script... -> Tools/UE5/setup_ship_overhaul.py

What this does (without touching any Engine /Water/ assets):
  1. Ensures MainOcean is on Epic's original Water_Material_Ocean (auto-restores
     if a broken masked copy was previously assigned).
  2. Generates & imports two organic procedural 256x256 textures under
     /Game/Assets/Ship/:
       - T_OceanFoamPatch (R: seamless lacy sea-foam cells, G: organic radial
         feather mask so wake patches never show square borders)
       - T_SeaSprayPuff   (billowy droplet-edged sea-spray & diesel exhaust cloud)
  3. Builds two verified 100% native-node ISM translucent materials under
     /Game/Assets/Ship/:
       - M_ShipWakeFoam   (dual counter-scrolling lacy sea foam with organic
         age-based filament dissolve driven by PerInstanceCustomData[0])
       - M_ShipSprayPlume (sun-tinted translucent spray & funnel exhaust cloud)
  4. Updates the placed ResearchShip actor in L_OceanShowcase to the heavier
     +225 cm waterline trim and saves L_OceanShowcase.
"""
import math
import os
import struct
import zlib

MAP = "/Game/Maps/L_OceanShowcase"
DEST = "/Game/Assets/Ship"


def _write_png_rgba(path, width, height, rgba_bytes):
    """Write an uncompressed-filtered RGBA PNG using Python stdlib only."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        start = y * stride
        raw.extend(rgba_bytes[start : start + stride])

    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b"")
    with open(path, "wb") as fh:
        fh.write(png)


def _hash2(ix, iy, period):
    x = ix % period
    y = iy % period
    n = (x * 374761393 + y * 668265263) ^ ((x * 1274126177) >> 3)
    n = (n ^ (n >> 13)) * 1274126177
    n = n ^ (n >> 16)
    return (n & 0xFFFF) / 65535.0


def _tile_noise(u, v, period):
    fx = u * period
    fy = v * period
    ix = int(math.floor(fx))
    iy = int(math.floor(fy))
    tx = fx - ix
    ty = fy - iy
    sx = tx * tx * (3.0 - 2.0 * tx)
    sy = ty * ty * (3.0 - 2.0 * ty)
    n00 = _hash2(ix, iy, period)
    n10 = _hash2(ix + 1, iy, period)
    n01 = _hash2(ix, iy + 1, period)
    n11 = _hash2(ix + 1, iy + 1, period)
    nx0 = n00 + (n10 - n00) * sx
    nx1 = n01 + (n11 - n01) * sx
    return nx0 + (nx1 - nx0) * sy


def _tile_fbm(u, v, base_period=4, octaves=4):
    val = 0.0
    amp = 0.52
    norm = 0.0
    p = base_period
    for _ in range(octaves):
        val += amp * _tile_noise(u, v, p)
        norm += amp
        amp *= 0.52
        p *= 2
    return val / norm


def _smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def generate_foam_patch_png(out_path, size=256):
    """R = seamless lacy cellular sea foam; G = soft organic circular feather mask."""
    buf = bytearray(size * size * 4)
    inv = 1.0 / size
    idx = 0
    for y in range(size):
        v = y * inv
        dy = v * 2.0 - 1.0
        for x in range(size):
            u = x * inv
            dx = u * 2.0 - 1.0

            # Domain-warped ridged fBM produces authentic frothy oceanic foam webs.
            wx = _tile_fbm(u + 0.17, v + 0.31, 4, 3) - 0.5
            wy = _tile_fbm(u + 0.63, v + 0.11, 4, 3) - 0.5
            n1 = _tile_fbm(u + wx * 0.16, v + wy * 0.16, 6, 4)
            n2 = _tile_fbm(u * 2.0 - wy * 0.12, v * 2.0 + wx * 0.12, 8, 3)
            # Cellular webbing: bright ridges + frothy bubbles
            ridge = 1.0 - abs(n1 * 2.0 - 1.0)
            ridge = ridge * ridge
            froth = max(0.0, min(1.0, ridge * 0.68 + n2 * 0.45 - 0.10))
            foam_r = int(max(0.0, min(1.0, froth)) * 255.0)

            # Organic feathered circular mask (guaranteed 0 at edges so planes never clip visibly)
            r = math.sqrt(dx * dx + dy * dy)
            edge_wobble = (_tile_fbm(u, v, 4, 3) - 0.5) * 0.28
            mask = 1.0 - _smoothstep(0.18, 0.94, r + edge_wobble)
            mask *= 1.0 - _smoothstep(0.76, 0.99, r)
            mask_g = int(max(0.0, min(1.0, mask)) * 255.0)

            buf[idx] = foam_r
            buf[idx + 1] = mask_g
            buf[idx + 2] = foam_r
            buf[idx + 3] = 255
            idx += 4

    _write_png_rgba(out_path, size, size, buf)
    return out_path


def generate_spray_puff_png(out_path, size=256):
    """Billowy sea-spray / mist / exhaust puff with fine droplet breakup at edges."""
    buf = bytearray(size * size * 4)
    inv = 1.0 / size
    idx = 0
    for y in range(size):
        v = y * inv
        dy = v * 2.0 - 1.0
        for x in range(size):
            u = x * inv
            dx = u * 2.0 - 1.0
            r = math.sqrt(dx * dx + dy * dy)

            billow = _tile_fbm(u + 0.13, v + 0.47, 4, 4)
            droplets = _tile_fbm(u + 0.71, v + 0.29, 10, 3)
            radial = 1.0 - _smoothstep(0.10, 0.95, r + (billow - 0.5) * 0.34)
            radial *= 1.0 - _smoothstep(0.72, 0.99, r)
            density = radial * (0.48 + 0.52 * billow) * (0.68 + 0.45 * droplets)
            val = int(max(0.0, min(1.0, density * 1.18)) * 255.0)

            buf[idx] = val
            buf[idx + 1] = val
            buf[idx + 2] = val
            buf[idx + 3] = 255
            idx += 4

    _write_png_rgba(out_path, size, size, buf)
    return out_path


def _run_in_unreal():
    import unreal
    import sys

    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    try:
        import restore_ocean_surface
    except Exception:
        restore_ocean_surface = None

    def log(msg):
        unreal.log("[ShipOverhaul] " + str(msg))

    editor = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world = editor.get_editor_world()
    if not world or world.get_path_name().split(".")[0] != MAP or editor.get_game_world():
        raise RuntimeError("Open L_OceanShowcase outside Play first.")

    # 1. Guarantee MainOcean is on Epic's original Water_Material_Ocean surface.
    if restore_ocean_surface is not None:
        try:
            _, wcomp = restore_ocean_surface.find_main_ocean()
            cur_mat = wcomp.get_editor_property("water_material")
            if not cur_mat or "SubMasked" in cur_mat.get_path_name():
                log("Detected missing/masked MainOcean material — restoring original Water_Material_Ocean first...")
                restore_ocean_surface.restore()
        except Exception as exc:
            unreal.log_warning("[ShipOverhaul] Ocean check warning: " + str(exc))

    # 2. Generate & import procedural foam and spray textures into /Game/Assets/Ship/
    proj_dir = unreal.Paths.project_dir()
    temp_dir = os.path.join(proj_dir, "Saved", "ShipOverhaulTemp")
    foam_png = generate_foam_patch_png(os.path.join(temp_dir, "T_OceanFoamPatch.png"), 256)
    spray_png = generate_spray_puff_png(os.path.join(temp_dir, "T_SeaSprayPuff.png"), 256)
    log("Generated procedural foam & spray PNGs in " + temp_dir)

    asset_tools = unreal.AssetToolsHelpers.get_asset_tools()
    assets = unreal.EditorAssetLibrary

    def import_texture(src_file, asset_name):
        task = unreal.AssetImportTask()
        task.filename = src_file
        task.destination_path = DEST
        task.destination_name = asset_name
        task.automated = True
        task.replace_existing = True
        task.replace_existing_settings = True
        task.save = True
        asset_tools.import_asset_tasks([task])
        tex = assets.load_asset(DEST + "/" + asset_name)
        if not tex:
            raise RuntimeError("Failed to import texture " + asset_name)
        try:
            tex.set_editor_property("srgb", False)
            tex.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_DEFAULT)
        except Exception:
            pass
        assets.save_loaded_asset(tex)
        return tex

    foam_tex = import_texture(foam_png, "T_OceanFoamPatch")
    spray_tex = import_texture(spray_png, "T_SeaSprayPuff")
    log("Imported textures: T_OceanFoamPatch, T_SeaSprayPuff")

    edit = unreal.MaterialEditingLibrary

    def make_or_load_mat(name):
        path = DEST + "/" + name
        if assets.does_asset_exist(path):
            mat = assets.load_asset(path)
        else:
            mat = asset_tools.create_asset(name, DEST, unreal.Material, unreal.MaterialFactoryNew())
        if not mat:
            raise RuntimeError("Could not create material " + path)
        edit.delete_all_material_expressions(mat)
        mat.set_editor_property("blend_mode", unreal.BlendMode.BLEND_TRANSLUCENT)
        mat.set_editor_property("shading_model", unreal.MaterialShadingModel.MSM_UNLIT)
        mat.set_editor_property("two_sided", True)
        mat.set_editor_property("used_with_instanced_static_meshes", True)
        return mat

    def node(mat, cls, x, y):
        n = edit.create_material_expression(mat, cls, x, y)
        if not n:
            raise RuntimeError("Could not create " + cls.__name__)
        return n

    def wire(a, out_pin, b, in_pin):
        if not edit.connect_material_expressions(a, out_pin, b, in_pin):
            raise RuntimeError(f"Wire failed: {a.get_class().get_name()}.{out_pin} -> {b.get_class().get_name()}.{in_pin}")

    def compile_and_verify(mat):
        edit.recompile_material(mat)
        stats = edit.get_statistics(mat)
        ps = int(stats.get_editor_property("num_pixel_shader_instructions"))
        vs = int(stats.get_editor_property("num_vertex_shader_instructions"))
        log(f"Compiled {mat.get_name()}: ps={ps} vs={vs}")
        if ps <= 0:
            raise RuntimeError(mat.get_name() + " reported 0 PS instructions!")
        if not assets.save_loaded_asset(mat):
            raise RuntimeError("Could not save " + mat.get_path_name())

    # 3A. Build M_ShipWakeFoam (dual counter-scrolling lacy sea foam + age filament erosion)
    foam_mat = make_or_load_mat("M_ShipWakeFoam")

    tint = node(foam_mat, unreal.MaterialExpressionVectorParameter, -320, -220)
    tint.set_editor_property("parameter_name", "TintColor")
    tint.set_editor_property("default_value", unreal.LinearColor(0.94, 0.97, 1.0, 1.0))
    if not edit.connect_material_property(tint, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR):
        raise RuntimeError("Failed to connect M_ShipWakeFoam EmissiveColor")

    uv_base = node(foam_mat, unreal.MaterialExpressionTextureCoordinate, -1650, 0)
    t_now = node(foam_mat, unreal.MaterialExpressionTime, -1650, 220)

    rand_raw = node(foam_mat, unreal.MaterialExpressionPerInstanceRandom, -1650, 380)
    rand_interp = node(foam_mat, unreal.MaterialExpressionVertexInterpolator, -1420, 380)
    wire(rand_raw, "", rand_interp, "")

    alpha_raw = node(foam_mat, unreal.MaterialExpressionPerInstanceCustomData, -1420, 560)
    alpha_interp = node(foam_mat, unreal.MaterialExpressionVertexInterpolator, -1160, 560)
    wire(alpha_raw, "", alpha_interp, "")

    # Layer A: anchored radial organic edge mask (G channel)
    samp_mask = node(foam_mat, unreal.MaterialExpressionTextureSample, -900, -100)
    samp_mask.set_editor_property("texture", foam_tex)
    wire(uv_base, "", samp_mask, "UVs")

    # Layer B: slow-scrolling frothy cellular foam web (R channel)
    uv_b_scale = node(foam_mat, unreal.MaterialExpressionMultiply, -1380, 100)
    uv_b_scale.set_editor_property("const_b", 1.45)
    wire(uv_base, "", uv_b_scale, "A")
    t_b = node(foam_mat, unreal.MaterialExpressionMultiply, -1380, 220)
    t_b.set_editor_property("const_b", 0.042)
    wire(t_now, "", t_b, "A")
    off_b = node(foam_mat, unreal.MaterialExpressionAdd, -1180, 220)
    wire(t_b, "", off_b, "A")
    wire(rand_interp, "", off_b, "B")
    uv_b = node(foam_mat, unreal.MaterialExpressionAdd, -1040, 120)
    wire(uv_b_scale, "", uv_b, "A")
    wire(off_b, "", uv_b, "B")
    samp_foam1 = node(foam_mat, unreal.MaterialExpressionTextureSample, -860, 120)
    samp_foam1.set_editor_property("texture", foam_tex)
    wire(uv_b, "", samp_foam1, "UVs")

    # Layer C: counter-scrolling finer froth detail (R channel)
    uv_c_scale = node(foam_mat, unreal.MaterialExpressionMultiply, -1380, 300)
    uv_c_scale.set_editor_property("const_b", 2.35)
    wire(uv_base, "", uv_c_scale, "A")
    t_c = node(foam_mat, unreal.MaterialExpressionMultiply, -1380, 460)
    t_c.set_editor_property("const_b", -0.031)
    wire(t_now, "", t_c, "A")
    off_c = node(foam_mat, unreal.MaterialExpressionAdd, -1180, 420)
    wire(t_c, "", off_c, "A")
    wire(rand_interp, "", off_c, "B")
    uv_c = node(foam_mat, unreal.MaterialExpressionAdd, -1040, 320)
    wire(uv_c_scale, "", uv_c, "A")
    wire(off_c, "", uv_c, "B")
    samp_foam2 = node(foam_mat, unreal.MaterialExpressionTextureSample, -860, 320)
    samp_foam2.set_editor_property("texture", foam_tex)
    wire(uv_c, "", samp_foam2, "UVs")

    # Combine foam web layers: foam_web = saturate(foam1 * 0.68 + foam2 * 0.56)
    f1_w = node(foam_mat, unreal.MaterialExpressionMultiply, -640, 120)
    f1_w.set_editor_property("const_b", 0.68)
    wire(samp_foam1, "R", f1_w, "A")
    f2_w = node(foam_mat, unreal.MaterialExpressionMultiply, -640, 300)
    f2_w.set_editor_property("const_b", 0.56)
    wire(samp_foam2, "R", f2_w, "A")
    f_sum = node(foam_mat, unreal.MaterialExpressionAdd, -480, 200)
    wire(f1_w, "", f_sum, "A")
    wire(f2_w, "", f_sum, "B")
    f_sat = node(foam_mat, unreal.MaterialExpressionSaturate, -340, 200)
    wire(f_sum, "", f_sat, "")

    # Shape = EdgeMaskG * (0.42 + 0.65 * f_sat)
    f_lift_m = node(foam_mat, unreal.MaterialExpressionMultiply, -200, 200)
    f_lift_m.set_editor_property("const_b", 0.65)
    wire(f_sat, "", f_lift_m, "A")
    f_lift = node(foam_mat, unreal.MaterialExpressionAdd, -60, 200)
    f_lift.set_editor_property("const_b", 0.42)
    wire(f_lift_m, "", f_lift, "A")
    foam_shape = node(foam_mat, unreal.MaterialExpressionMultiply, 80, 80)
    wire(samp_mask, "G", foam_shape, "A")
    wire(f_lift, "", foam_shape, "B")

    # Organic lacy erosion as wake ages: erode = saturate((foam_shape - (1 - alpha)*0.45) * 1.75)
    inv_a = node(foam_mat, unreal.MaterialExpressionOneMinus, -200, 520)
    wire(alpha_interp, "", inv_a, "")
    erode_cut = node(foam_mat, unreal.MaterialExpressionMultiply, -40, 520)
    erode_cut.set_editor_property("const_b", 0.45)
    wire(inv_a, "", erode_cut, "A")
    erode_sub = node(foam_mat, unreal.MaterialExpressionSubtract, 220, 220)
    wire(foam_shape, "", erode_sub, "A")
    wire(erode_cut, "", erode_sub, "B")
    erode_gain = node(foam_mat, unreal.MaterialExpressionMultiply, 360, 220)
    erode_gain.set_editor_property("const_b", 1.75)
    wire(erode_sub, "", erode_gain, "A")
    erode_sat = node(foam_mat, unreal.MaterialExpressionSaturate, 500, 220)
    wire(erode_gain, "", erode_sat, "")

    final_op = node(foam_mat, unreal.MaterialExpressionMultiply, 660, 340)
    wire(erode_sat, "", final_op, "A")
    wire(alpha_interp, "", final_op, "B")
    final_sat = node(foam_mat, unreal.MaterialExpressionSaturate, 800, 340)
    wire(final_op, "", final_sat, "")

    if not edit.connect_material_property(final_sat, "", unreal.MaterialProperty.MP_OPACITY):
        raise RuntimeError("Failed to connect M_ShipWakeFoam Opacity")
    compile_and_verify(foam_mat)

    # 3B. Build M_ShipSprayPlume (bow-slam sea spray & funnel diesel exhaust wisps)
    spray_mat = make_or_load_mat("M_ShipSprayPlume")

    s_tint = node(spray_mat, unreal.MaterialExpressionVectorParameter, -260, -140)
    s_tint.set_editor_property("parameter_name", "TintColor")
    s_tint.set_editor_property("default_value", unreal.LinearColor(0.94, 0.97, 1.0, 1.0))
    if not edit.connect_material_property(s_tint, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR):
        raise RuntimeError("Failed to connect M_ShipSprayPlume EmissiveColor")

    s_uv = node(spray_mat, unreal.MaterialExpressionTextureCoordinate, -820, 60)
    s_samp = node(spray_mat, unreal.MaterialExpressionTextureSample, -560, 60)
    s_samp.set_editor_property("texture", spray_tex)
    wire(s_uv, "", s_samp, "UVs")

    s_alpha_raw = node(spray_mat, unreal.MaterialExpressionPerInstanceCustomData, -820, 280)
    s_alpha = node(spray_mat, unreal.MaterialExpressionVertexInterpolator, -560, 280)
    wire(s_alpha_raw, "", s_alpha, "")

    s_op = node(spray_mat, unreal.MaterialExpressionMultiply, -280, 140)
    wire(s_samp, "R", s_op, "A")
    wire(s_alpha, "", s_op, "B")
    s_sat = node(spray_mat, unreal.MaterialExpressionSaturate, -120, 140)
    wire(s_op, "", s_sat, "")

    if not edit.connect_material_property(s_sat, "", unreal.MaterialProperty.MP_OPACITY):
        raise RuntimeError("Failed to connect M_ShipSprayPlume Opacity")
    compile_and_verify(spray_mat)

    # 4. Sync placed ResearchShip actor in L_OceanShowcase to the deeper +225 cm waterline trim.
    actors = unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    updated_ships = 0
    for actor in actors:
        if "ResearchShip" in actor.get_class().get_name():
            try:
                actor.modify()
                actor.set_editor_property("waterline_offset_cm", 225.0)
                updated_ships += 1
            except Exception as exc:
                unreal.log_warning("[ShipOverhaul] Could not update ship trim: " + str(exc))
    log(f"Updated waterline_offset_cm=225 on {updated_ships} ResearchShip actor(s)")

    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Could not save L_OceanShowcase")

    log("DONE! Ship overhaul assets ready (M_ShipWakeFoam, M_ShipSprayPlume, T_OceanFoamPatch, T_SeaSprayPuff). Wait for shaders, then Play!")


if __name__ == "__main__":
    _run_in_unreal()
