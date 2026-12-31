"""Explicit original fish colors and per-instance GPU tail deformation."""
import unreal
from fish_sources import color_source
from setup_phase3_seabed import import_asset
from coral_materials import bind_material

DEST="/Game/Assets/ShelfLife/SwimMaterials"
# Tail beats per second and max lateral displacement as a fraction of length.
MOTION=((2.1,.12),(1.8,.12),(3.0,.15),(2.3,.12),(2.8,.10),(1.35,.08),(.65,.14),(1.1,.10))

def material_for(name,mesh,source,folder,index):
    assets=unreal.EditorAssetLibrary
    mat_folder=DEST+"/"+name
    mat_name="M_"+name+"_Swim"
    path=mat_folder+"/"+mat_name
    mat=assets.load_asset(path) if assets.does_asset_exist(path) else unreal.AssetToolsHelpers.get_asset_tools().create_asset(mat_name,mat_folder,unreal.Material,unreal.MaterialFactoryNew())
    if not mat:
        raise RuntimeError("Cannot create "+path)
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
    color=color_source(source,folder)
    if color:
        texture=import_asset(color,mat_folder,unreal.Texture2D)
        texture.set_editor_property("srgb",True)
        texture.set_editor_property("compression_settings",unreal.TextureCompressionSettings.TC_DEFAULT)
        if not assets.save_loaded_asset(texture): raise RuntimeError("Cannot save fish color")
        sample=node(unreal.MaterialExpressionTextureSample,-900,0)
        sample.set_editor_property("texture",texture)
        sample.set_editor_property("sampler_type",unreal.MaterialSamplerType.SAMPLERTYPE_COLOR)
    else:
        # Shark and barracuda use original COLOR_0, not a missing PNG.
        sample=node(unreal.MaterialExpressionVertexColor,-900,0)
    output(sample,"RGB",unreal.MaterialProperty.MP_BASE_COLOR)
    rough=node(unreal.MaterialExpressionConstant,-900,200)
    rough.set_editor_property("r",.48)
    output(rough,"",unreal.MaterialProperty.MP_ROUGHNESS)

    pos=node(unreal.MaterialExpressionPreSkinnedLocalPosition,-1300,450)
    uv=node(unreal.MaterialExpressionTextureCoordinate,-1300,610)
    time=node(unreal.MaterialExpressionTime,-1300,770)
    seed=node(unreal.MaterialExpressionPerInstanceRandom,-1300,930)
    code=node(unreal.MaterialExpressionCustom,-950,500)
    code.set_editor_property("output_type",unreal.CustomMaterialOutputType.CMOT_FLOAT3)
    inputs=[]
    for arg in ("P","UV","Seconds","Seed"):
        item=unreal.CustomInput()
        item.set_editor_property("input_name",arg)
        inputs.append(item)
    code.set_editor_property("inputs",inputs)
    box=mesh.get_bounding_box()
    size=box.max-box.min
    axis="x" if size.x>=size.y else "y"
    lateral="y" if axis=="x" else "x"
    extent=float(getattr(size,axis))
    if extent<.01: raise RuntimeError("Invalid fish bounds: "+name)
    peak=float(getattr(box.max,axis))
    # Six authored textures use U=0 at the tail, U=1 at the nose.
    # Vertex-color predators instead use position along the imported long axis.
    tail="saturate(1.0-UV.x)" if color else f"saturate(({peak:.6f}-P.{axis})/{extent:.6f})"
    hz,amplitude=MOTION[index]
    code.set_editor_property("code",f"""
float tail={tail};
float w=smoothstep(0.22,1.0,tail);
float phase=Seconds*{hz*6.2831853:.6f}+Seed*6.2831853-tail*5.0;
float3 deformed=P;
deformed.{lateral}+=sin(phase)*w*w*{extent*amplitude:.6f};
return deformed;
""")
    for a,arg in ((pos,"P"),(uv,"UV"),(time,"Seconds"),(seed,"Seed")):
        wire(a,"",code,arg)
    # Difference of two positions transformed through the *instance* matrix:
    # preserves both heading and per-fish scale, unlike a world-axis wiggle.
    transforms=[]
    for i,src in enumerate((pos,code)):
        t=node(unreal.MaterialExpressionTransformPosition,-500,500+i*220)
        t.set_editor_property("transform_source_type",unreal.MaterialPositionTransformSource.TRANSFORMPOSSOURCE_INSTANCE)
        t.set_editor_property("transform_type",unreal.MaterialPositionTransformSource.TRANSFORMPOSSOURCE_TRANSLATED_WORLD)
        wire(src,"",t,"")
        transforms.append(t)
    delta=node(unreal.MaterialExpressionSubtract,-200,600)
    wire(transforms[1],"",delta,"A")
    wire(transforms[0],"",delta,"B")
    output(delta,"",unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET)
    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat): raise RuntimeError("Cannot save "+path)
    bind_material(mesh,mat)
    unreal.log("[FishVisual] "+name+" original "+("PNG" if color else "vertex colors")+" and tail animation")
    return mat
