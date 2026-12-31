"""Install dynamic submarine cabin water-surface cutout on MainOcean.

Run inside Unreal Engine 5.9 Editor (outside Play) via:
    Tools -> Execute Python Script... -> Tools/UE5/setup_sub_water_mask.py

What this does (without modifying any Engine /Water/ assets):
  1. Creates /Game/Assets/Ocean/MPC_SubmarineWaterMask driven every tick by
     ASubmarinePawn::UpdateSubmarineWaterMask().
  2. Duplicates MainOcean's Water_Material (and MaterialInstance if used) into
     /Game/Assets/Ocean/ so every wave, foam, reflection, and SingleLayerWater
     setting is preserved verbatim.
  3. Switches the project copy to BLEND_MASKED and injects a 100% native-node
     oriented 3D cockpit hull cutout into OpacityMask (zero Custom HLSL, full
     UE 5.9 LWC compatibility).
  4. Verifies shader compilation stats BEFORE assigning to MainOcean — if the
     material cannot compile cleanly, MainOcean is left completely untouched.
"""
import unreal

MAP = "/Game/Maps/L_OceanShowcase"
DEST = "/Game/Assets/Ocean"
MPC_NAME = "MPC_SubmarineWaterMask"
MPC_PATH = DEST + "/" + MPC_NAME
MASKED_MAT_NAME = "M_OceanWater_SubMasked"
MASKED_MAT_PATH = DEST + "/" + MASKED_MAT_NAME
MASKED_MI_NAME = "MI_OceanWater_SubMasked"
MASKED_MI_PATH = DEST + "/" + MASKED_MI_NAME


def log(msg):
    unreal.log("[SubWaterMask] " + str(msg))


def warn(msg):
    unreal.log_warning("[SubWaterMask] " + str(msg))


def make_guid(a, b, c, d):
    """Build an unreal.Guid from 4 unsigned 32-bit hex words without int32 overflow."""
    hex_str = f"{a:08X}{b:08X}{c:08X}{d:08X}"
    try:
        if hasattr(unreal, "GuidLibrary") and hasattr(unreal.GuidLibrary, "parse_string_to_guid"):
            res = unreal.GuidLibrary.parse_string_to_guid(hex_str)
            if isinstance(res, tuple) and len(res) >= 2 and res[1]:
                return res[0]
            if isinstance(res, unreal.Guid):
                return res
    except Exception:
        pass

    def to_i32(v):
        return v - 0x100000000 if v >= 0x80000000 else v

    g = unreal.Guid()
    g.set_editor_property("a", to_i32(a))
    g.set_editor_property("b", to_i32(b))
    g.set_editor_property("c", to_i32(c))
    g.set_editor_property("d", to_i32(d))
    return g


def ensure_mpc():
    assets = unreal.EditorAssetLibrary
    if assets.does_asset_exist(MPC_PATH):
        mpc = assets.load_asset(MPC_PATH)
    else:
        mpc = unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            MPC_NAME,
            DEST,
            unreal.MaterialParameterCollection,
            unreal.MaterialParameterCollectionFactoryNew(),
        )
    if not mpc:
        raise RuntimeError("Could not create " + MPC_PATH)

    desired = [
        ("SubHullCenterRadius", unreal.LinearColor(0.0, 0.0, 0.0, 0.0)),
        ("SubHullForward", unreal.LinearColor(1.0, 0.0, 0.0, 0.0)),
        ("SubHullRight", unreal.LinearColor(0.0, 1.0, 0.0, 142.0)),
        ("SubHullUp", unreal.LinearColor(0.0, 0.0, 1.0, 102.0)),
    ]

    existing = list(mpc.get_editor_property("vector_parameters"))
    by_name = {str(p.get_editor_property("parameter_name")): p for p in existing}

    updated = []
    for pname, default_val in desired:
        if pname in by_name:
            param = by_name[pname]
            param.set_editor_property("default_value", default_val)
            updated.append(param)
        else:
            param = unreal.CollectionVectorParameter()
            param.set_editor_property("parameter_name", pname)
            param.set_editor_property("default_value", default_val)
            try:
                if hasattr(unreal, "GuidLibrary") and hasattr(unreal.GuidLibrary, "new_guid"):
                    param.set_editor_property("id", unreal.GuidLibrary.new_guid())
            except Exception:
                pass
            updated.append(param)

    mpc.set_editor_property("vector_parameters", updated)
    if not assets.save_loaded_asset(mpc):
        raise RuntimeError("Could not save " + MPC_PATH)

    # Read back saved parameter IDs so CollectionParameter nodes bind cleanly.
    param_ids = {}
    for p in mpc.get_editor_property("vector_parameters"):
        pname = str(p.get_editor_property("parameter_name"))
        try:
            param_ids[pname] = p.get_editor_property("id")
        except Exception:
            param_ids[pname] = None
    log("MPC ready: " + MPC_PATH + " (" + ", ".join(param_ids.keys()) + ")")
    return mpc, param_ids


def find_main_ocean():
    actors = unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    for actor in actors:
        cls_name = actor.get_class().get_name()
        if "WaterBodyOcean" in cls_name or actor.get_actor_label() == "MainOcean":
            comp = None
            try:
                comp = actor.get_water_body_component()
            except Exception:
                pass
            if not comp and hasattr(unreal, "WaterBodyComponent"):
                comp = actor.get_component_by_class(unreal.WaterBodyComponent)
            if comp:
                return actor, comp
    raise RuntimeError("Could not find MainOcean (WaterBodyOcean) in L_OceanShowcase.")


def resolve_base_material(mat_iface):
    """Walk MaterialInstance parent chain to find the root UMaterial."""
    cur = mat_iface
    seen = set()
    while isinstance(cur, unreal.MaterialInstance):
        path = cur.get_path_name()
        if path in seen:
            break
        seen.add(path)
        cur = cur.get_editor_property("parent")
    if isinstance(cur, unreal.Material):
        return cur
    return None


def build_cutout_mask_nodes(mat, mpc, param_ids):
    """Build 100% native-node oriented 3D cockpit hull OpacityMask expression.
    Returns an expression outputting 0.0 inside the cockpit box (when Active=1)
    and 1.0 everywhere outside (or whenever Active=0)."""
    edit = unreal.MaterialEditingLibrary
    base_x = -2200
    base_y = 2600

    def node(cls, dx, dy):
        n = edit.create_material_expression(mat, cls, base_x + dx, base_y + dy)
        if not n:
            raise RuntimeError("Could not create " + cls.__name__)
        return n

    def wire(a, out_pin, b, in_pin):
        if not edit.connect_material_expressions(a, out_pin, b, in_pin):
            raise RuntimeError(f"Wire failed: {a.get_class().get_name()}.{out_pin} -> {b.get_class().get_name()}.{in_pin}")

    def mpc_param(pname, dx, dy):
        n = node(unreal.MaterialExpressionCollectionParameter, dx, dy)
        n.set_editor_property("collection", mpc)
        n.set_editor_property("parameter_name", pname)
        pid = param_ids.get(pname)
        if pid is not None:
            try:
                n.set_editor_property("parameter_id", pid)
            except Exception:
                pass
        return n

    def mask_channels(src, r, g, b, a, dx, dy):
        m = node(unreal.MaterialExpressionComponentMask, dx, dy)
        m.set_editor_property("r", r)
        m.set_editor_property("g", g)
        m.set_editor_property("b", b)
        m.set_editor_property("a", a)
        wire(src, "", m, "")
        return m

    def sub(a, b, dx, dy):
        n = node(unreal.MaterialExpressionSubtract, dx, dy)
        wire(a, "", n, "A")
        if isinstance(b, (int, float)):
            n.set_editor_property("const_b", float(b))
        else:
            wire(b, "", n, "B")
        return n

    def add_const(a, c, dx, dy):
        n = node(unreal.MaterialExpressionAdd, dx, dy)
        wire(a, "", n, "A")
        n.set_editor_property("const_b", float(c))
        return n

    def dot(a, b, dx, dy):
        n = node(unreal.MaterialExpressionDotProduct, dx, dy)
        wire(a, "", n, "A")
        wire(b, "", n, "B")
        return n

    def abs_node(a, dx, dy):
        n = node(unreal.MaterialExpressionAbs, dx, dy)
        wire(a, "", n, "")
        return n

    def max_node(a, b, dx, dy):
        n = node(unreal.MaterialExpressionMax, dx, dy)
        wire(a, "", n, "A")
        wire(b, "", n, "B")
        return n

    world_pos = node(unreal.MaterialExpressionWorldPosition, 0, 0)
    p_center = mpc_param("SubHullCenterRadius", 0, 180)
    p_fwd = mpc_param("SubHullForward", 0, 360)
    p_right = mpc_param("SubHullRight", 0, 540)
    p_up = mpc_param("SubHullUp", 0, 720)

    center_rgb = mask_channels(p_center, True, True, True, False, 240, 180)
    fwd_rgb = mask_channels(p_fwd, True, True, True, False, 240, 340)
    active_a = mask_channels(p_fwd, False, False, False, True, 240, 440)
    right_rgb = mask_channels(p_right, True, True, True, False, 240, 540)
    right_ext = mask_channels(p_right, False, False, False, True, 240, 620)
    up_rgb = mask_channels(p_up, True, True, True, False, 240, 720)
    up_ext = mask_channels(p_up, False, False, False, True, 240, 800)

    # Native Subtract handles UE 5.9 LWC WorldPosition - float3 automatically.
    delta = sub(world_pos, center_rgb, 480, 60)

    # Oriented box SDF along submarine Forward (134cm), Right (142cm), Up (102cm)
    out_x = sub(abs_node(dot(delta, fwd_rgb, 720, 180), 920, 180), 134.0, 1100, 180)
    out_y = sub(abs_node(dot(delta, right_rgb, 720, 420), 920, 420), right_ext, 1100, 420)
    out_z = sub(abs_node(dot(delta, up_rgb, 720, 660), 920, 660), up_ext, 1100, 660)

    box_signed = max_node(max_node(out_x, out_y, 1300, 280), out_z, 1500, 420)
    outside_box = node(unreal.MaterialExpressionSaturate, 1700, 420)
    wire(add_const(box_signed, 0.5, 1600, 420), "", outside_box, "")

    inactive = node(unreal.MaterialExpressionOneMinus, 1500, 700)
    wire(active_a, "", inactive, "")

    final_mask = max_node(outside_box, inactive, 1900, 480)
    return final_mask


def install():
    editor = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world = editor.get_editor_world()
    if not world or world.get_path_name().split(".")[0] != MAP or editor.get_game_world():
        raise RuntimeError("Open L_OceanShowcase outside Play first.")

    mpc, param_ids = ensure_mpc()
    ocean_actor, water_comp = find_main_ocean()
    current_mat = water_comp.get_editor_property("water_material")
    if not current_mat:
        current_mat = unreal.EditorAssetLibrary.load_asset("/Water/Materials/Water_Material_Ocean.Water_Material_Ocean")
    if not current_mat:
        raise RuntimeError("MainOcean has no water_material assigned.")

    log("Current MainOcean material: " + current_mat.get_path_name())

    # If already using our masked material, rebuild cleanly from Epic's original
    # so re-running never nests duplicate nodes.
    source_mi = current_mat
    if current_mat.get_path_name().startswith(DEST + "/"):
        engine_ocean = unreal.EditorAssetLibrary.load_asset("/Water/Materials/Water_Material_Ocean.Water_Material_Ocean")
        if engine_ocean:
            source_mi = engine_ocean

    source_base = resolve_base_material(source_mi)
    if not source_base:
        raise RuntimeError("Could not resolve base UMaterial from " + source_mi.get_path_name())

    assets = unreal.EditorAssetLibrary
    asset_editor = unreal.get_editor_subsystem(unreal.AssetEditorSubsystem)

    # Fresh project-local copy of the base water material (never touch /Water/).
    if assets.does_asset_exist(MASKED_MAT_PATH):
        existing_mat = assets.load_asset(MASKED_MAT_PATH)
        if existing_mat:
            asset_editor.close_all_editors_for_asset(existing_mat)
        assets.delete_asset(MASKED_MAT_PATH)

    if not assets.duplicate_asset(source_base.get_path_name().split(".")[0], MASKED_MAT_PATH):
        raise RuntimeError("Failed to duplicate base ocean material to " + MASKED_MAT_PATH)
    masked_mat = assets.load_asset(MASKED_MAT_PATH)
    if not isinstance(masked_mat, unreal.Material):
        raise RuntimeError("Duplicated asset is not a UMaterial: " + MASKED_MAT_PATH)

    edit = unreal.MaterialEditingLibrary
    use_attrs = bool(masked_mat.get_editor_property("use_material_attributes"))
    log(f"Base water material cloned: {masked_mat.get_name()} (use_material_attributes={use_attrs})")

    final_mask = build_cutout_mask_nodes(masked_mat, mpc, param_ids)
    masked_mat.set_editor_property("blend_mode", unreal.BlendMode.BLEND_MASKED)

    if use_attrs:
        prev_attr_node = edit.get_material_property_input_node(masked_mat, unreal.MaterialProperty.MP_MATERIAL_ATTRIBUTES)
        if not prev_attr_node:
            warn("Water material uses MaterialAttributes but MP_MATERIAL_ATTRIBUTES input could not be read; leaving MainOcean untouched.")
            return
        # Break existing attributes and override OpacityMask cleanly via SetMaterialAttributes.
        setter = edit.create_material_expression(masked_mat, unreal.MaterialExpressionSetMaterialAttributes, -100, 2600)
        if not setter:
            raise RuntimeError("Could not create SetMaterialAttributes expression.")
        # Official Unreal MaterialShared.cpp attribute GUID for MP_OpacityMask:
        # FGuid(0x679FFB17, 0x2BB5422C, 0xAD520483, 0x166E0C75)
        prev_out_name = ""
        try:
            prev_out_name = edit.get_material_property_input_node_output_name(masked_mat, unreal.MaterialProperty.MP_MATERIAL_ATTRIBUTES)
        except Exception:
            prev_out_name = ""
        opacity_guid = make_guid(0x679FFB17, 0x2BB5422C, 0xAD520483, 0x166E0C75)
        setter.set_editor_property("attribute_set_types", [opacity_guid])
        in_names = [str(n) for n in edit.get_material_expression_input_names(setter)]
        log("SetMaterialAttributes inputs: " + str(in_names))
        base_in_pin = in_names[0] if in_names else ""
        if not edit.connect_material_expressions(prev_attr_node, prev_out_name, setter, base_in_pin):
            if not (base_in_pin != "" and edit.connect_material_expressions(prev_attr_node, prev_out_name, setter, "")):
                raise RuntimeError("Could not wire previous MaterialAttributes into SetMaterialAttributes.")
        opacity_pin = next((n for n in in_names if "opacity" in n.lower() and "mask" in n.lower()), None)
        if not opacity_pin:
            warn("OpacityMask pin not exposed on SetMaterialAttributes; leaving MainOcean untouched. Inputs=" + str(in_names))
            return
        if not edit.connect_material_expressions(final_mask, "", setter, opacity_pin):
            raise RuntimeError("Could not wire cutout mask into SetMaterialAttributes." + str(opacity_pin))
        if not edit.connect_material_property(setter, "", unreal.MaterialProperty.MP_MATERIAL_ATTRIBUTES):
            raise RuntimeError("Could not connect SetMaterialAttributes to MP_MATERIAL_ATTRIBUTES.")
    else:
        prev_mask = edit.get_material_property_input_node(masked_mat, unreal.MaterialProperty.MP_OPACITY_MASK)
        out_expr = final_mask
        if prev_mask:
            prev_out = ""
            try:
                prev_out = edit.get_material_property_input_node_output_name(masked_mat, unreal.MaterialProperty.MP_OPACITY_MASK)
            except Exception:
                prev_out = ""
            mul = edit.create_material_expression(masked_mat, unreal.MaterialExpressionMultiply, -150, 2600)
            edit.connect_material_expressions(prev_mask, prev_out, mul, "A")
            edit.connect_material_expressions(final_mask, "", mul, "B")
            out_expr = mul
        if not edit.connect_material_property(out_expr, "", unreal.MaterialProperty.MP_OPACITY_MASK):
            raise RuntimeError("Could not connect cutout mask to MP_OPACITY_MASK.")

    edit.recompile_material(masked_mat)

    # Verify the masked ocean shader actually compiled before touching MainOcean!
    ps_inst = 0
    vs_inst = 0
    try:
        stats = edit.get_statistics(masked_mat)
        ps_inst = int(stats.get_editor_property("num_pixel_shader_instructions"))
        vs_inst = int(stats.get_editor_property("num_vertex_shader_instructions"))
    except Exception as exc:
        warn("Could not read ocean material stats: " + str(exc))
    log(f"Compiled {masked_mat.get_name()}: ps={ps_inst} vs={vs_inst}")
    if ps_inst <= 0:
        warn("Masked ocean material reported 0 PS instructions (compile issue); leaving MainOcean untouched!")
        return

    if not assets.save_loaded_asset(masked_mat):
        raise RuntimeError("Could not save " + MASKED_MAT_PATH)

    # Create/reparent MaterialInstance copy if MainOcean used a MaterialInstance (e.g. Water_Material_Ocean).
    target_ocean_mat = masked_mat
    if isinstance(source_mi, unreal.MaterialInstance):
        if assets.does_asset_exist(MASKED_MI_PATH):
            old_mi = assets.load_asset(MASKED_MI_PATH)
            if old_mi:
                asset_editor.close_all_editors_for_asset(old_mi)
            assets.delete_asset(MASKED_MI_PATH)
        if not assets.duplicate_asset(source_mi.get_path_name().split(".")[0], MASKED_MI_PATH):
            raise RuntimeError("Failed to duplicate ocean MI to " + MASKED_MI_PATH)
        masked_mi = assets.load_asset(MASKED_MI_PATH)
        edit.set_material_instance_parent(masked_mi, masked_mat)
        try:
            bpo = masked_mi.get_editor_property("base_property_overrides")
            if bpo.get_editor_property("override_blend_mode"):
                bpo.set_editor_property("blend_mode", unreal.BlendMode.BLEND_MASKED)
                masked_mi.set_editor_property("base_property_overrides", bpo)
        except Exception:
            pass
        if not assets.save_loaded_asset(masked_mi):
            raise RuntimeError("Could not save " + MASKED_MI_PATH)
        target_ocean_mat = masked_mi

    water_comp.set_editor_property("water_material", target_ocean_mat)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Could not save L_OceanShowcase")
    log("DONE! MainOcean now uses " + target_ocean_mat.get_path_name() + " with live submarine cabin cutout. Wait for shaders, then Play!")


if __name__ == "__main__":
    install()
