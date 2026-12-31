"""Original fish colors, native-node GPU tail bend and a color-only fallback."""
import unreal
from fish_sources import color_source
from setup_phase3_seabed import import_asset
from coral_materials import bind_material

DEST="/Game/Assets/ShelfLife/SwimMaterials584"
MOTION=((2.1,.12),(1.8,.12),(3.0,.15),(2.3,.12),(2.8,.10),(1.35,.08),(.65,.14),(1.1,.10))

def material_for(name,mesh,source,folder,index,animate=True,assign=True):
    assets=unreal.EditorAssetLibrary
    mat_folder=DEST+"/"+name
    mat_name="M_"+name+("_TropicalSwim584" if animate else "_ColorOnly584")
    path=mat_folder+"/"+mat_name
    mat=assets.load_asset(path) if assets.does_asset_exist(path) else unreal.AssetToolsHelpers.get_asset_tools().create_asset(mat_name,mat_folder,unreal.Material,unreal.MaterialFactoryNew())
    if not mat: raise RuntimeError("Cannot create "+path)
    mat.set_editor_property("blend_mode",unreal.BlendMode.BLEND_OPAQUE)
    mat.set_editor_property("shading_model",unreal.MaterialShadingModel.MSM_DEFAULT_LIT)
    mat.set_editor_property("two_sided",True)
    mat.set_editor_property("used_with_instanced_static_meshes",True)
    edit=unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)
    def node(cls,x,y):
        n=edit.create_material_expression(mat,cls,x,y)
        if not n: raise RuntimeError("Can't create "+cls.__name__)
        return n
    def wire(a,out,b,inp):
        if not edit.connect_material_expressions(a,out,b,inp): raise RuntimeError("Cannot connect "+inp)
    def output(a,out,prop):
        if not edit.connect_material_property(a,out,prop): raise RuntimeError("Cannot connect "+str(prop))
    def constant(v,x,y):
        n=node(unreal.MaterialExpressionConstant,x,y)
        n.set_editor_property("r",v)
        return n
    def mul(a,b,x,y):
        n=node(unreal.MaterialExpressionMultiply,x,y)
        wire(a,"",n,"A")
        if isinstance(b,(int,float)): n.set_editor_property("const_b",float(b))
        else: wire(b,"",n,"B")
        return n
    def add(a,b,x,y):
        n=node(unreal.MaterialExpressionAdd,x,y)
        wire(a,"",n,"A")
        if isinstance(b,(int,float)): n.set_editor_property("const_b",float(b))
        else: wire(b,"",n,"B")
        return n
    def mask(a,axis,x,y):
        n=node(unreal.MaterialExpressionComponentMask,x,y)
        for k in ("r","g","b","a"): n.set_editor_property(k,k==axis)
        wire(a,"",n,"")
        return n
    def sat(a,x,y):
        n=node(unreal.MaterialExpressionSaturate,x,y)
        wire(a,"",n,"")
        return n

    color=color_source(source,folder)
    uv=node(unreal.MaterialExpressionTextureCoordinate,-1450,0)
    uv.set_editor_property("coordinate_index",0)
    if color:
        # Independent explicit PNG, never rely on the importer material.
        texture_path=mat_folder+"/"+color.stem
        texture=assets.load_asset(texture_path) if not animate and assets.does_asset_exist(texture_path) else import_asset(color,mat_folder,unreal.Texture2D)
        texture.set_editor_property("srgb",True)
        texture.set_editor_property("compression_settings",unreal.TextureCompressionSettings.TC_DEFAULT)
        if not assets.save_loaded_asset(texture): raise RuntimeError("Cannot save fish color")
        sample=node(unreal.MaterialExpressionTextureSample,-1200,0)
        sample.set_editor_property("texture",texture)
        sample.set_editor_property("sampler_type",unreal.MaterialSamplerType.SAMPLERTYPE_COLOR)
        wire(uv,"",sample,"UVs")
    else:
        sample=node(unreal.MaterialExpressionVertexColor,-1200,0)
    output(sample,"RGB",unreal.MaterialProperty.MP_BASE_COLOR)
    output(constant(.71,-700,200),"",unreal.MaterialProperty.MP_ROUGHNESS)
    output(constant(.16,-700,300),"",unreal.MaterialProperty.MP_SPECULAR)
    # A small ambient color contribution is controlled by real daytime/depth
    # at runtime; no emission at night/depth, no glow independent of albedo.
    fill=node(unreal.MaterialExpressionScalarParameter,-1250,250)
    fill.set_editor_property("parameter_name","FishColorFill")
    fill.set_editor_property("default_value",0.0)
    ambient=node(unreal.MaterialExpressionMultiply,-900,130)
    wire(sample,"RGB",ambient,"A")
    wire(fill,"",ambient,"B")
    output(ambient,"",unreal.MaterialProperty.MP_EMISSIVE_COLOR)

    if animate:
        pos=node(unreal.MaterialExpressionPreSkinnedLocalPosition,-1450,560)
        time=node(unreal.MaterialExpressionTime,-1450,1000)
        seed=node(unreal.MaterialExpressionPerInstanceRandom,-1450,1150)
        box=mesh.get_bounding_box()
        size=box.max-box.min
        axis="x" if size.x>=size.y else "y"
        extent=float(getattr(size,axis))
        if extent<.01: raise RuntimeError("Invalid fish bounds: "+name)
        if color:
            tail=node(unreal.MaterialExpressionOneMinus,-1100,480)
            wire(mask(uv,"r",-1300,420),"",tail,"")
        else:
            # Original predator colors have no coherent tail UV. Use the long axis.
            along=mask(pos,"r" if axis=="x" else "g",-1250,500)
            tail=sat(add(mul(along,-1.0/extent,-1060,500),float(getattr(box.max,axis))/extent,-860,500),-660,500)
        weight=sat(mul(add(tail,-.2,-920,630),1.25,-740,630),-560,630)
        weight=mul(weight,weight,-380,630)
        hz,amplitude=MOTION[index]
        phase=add(mul(time,hz,-1250,950),seed,-1050,950)
        phase=add(phase,mul(tail,-.8,-850,800),-650,950)
        sine=node(unreal.MaterialExpressionSine,-450,950)
        sine.set_editor_property("period",1.0)
        wire(phase,"",sine,"")
        displacement=mul(mul(sine,weight,-260,800),extent*amplitude,-80,800)
        lateral=node(unreal.MaterialExpressionConstant3Vector,-300,1100)
        lateral.set_editor_property("constant",unreal.LinearColor(0,1,0,1) if axis=="x" else unreal.LinearColor(1,0,0,1))
        offset=mul(lateral,displacement,80,850)
        deformed=add(pos,offset,260,750)
        # Entire bend uses stock material nodes, not a custom HLSL function.
        transforms=[]
        for i,src in enumerate((pos,deformed)):
            t=node(unreal.MaterialExpressionTransformPosition,440,500+i*220)
            t.set_editor_property("transform_source_type",unreal.MaterialPositionTransformSource.TRANSFORMPOSSOURCE_INSTANCE)
            t.set_editor_property("transform_type",unreal.MaterialPositionTransformSource.TRANSFORMPOSSOURCE_TRANSLATED_WORLD)
            wire(src,"",t,"")
            transforms.append(t)
        delta=node(unreal.MaterialExpressionSubtract,660,650)
        wire(transforms[1],"",delta,"A")
        wire(transforms[0],"",delta,"B")
        output(delta,"",unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET)
    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat): raise RuntimeError("Cannot save "+path)
    if assign: bind_material(mesh,mat)
    unreal.log("[FishVisual] "+name+" "+("PNG" if color else "vertex colors")+" "+("native-node swim" if animate else "color-only fallback"))
    return mat
