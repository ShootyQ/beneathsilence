"""Create the soft sediment material only. Run once in Unreal Editor, outside PIE."""
from pathlib import Path
import math
import struct
import zlib

def make_mask(path):
    """Tile-free irregular cloud, feathered to zero at every edge."""
    n = 128
    data = bytearray()
    for y in range(n):
        data.append(0)
        for x in range(n):
            u, v = (x+0.5)/n*2-1, (y+0.5)/n*2-1
            r = math.hypot(u,v)
            edge = max(0., min(1., (1-r)*1.8))
            edge = edge*edge*(3-2*edge)
            noise = (0.60+0.15*math.sin(u*13+v*7)
                     +0.11*math.sin(v*21-u*9+1.4)
                     +0.08*math.cos(u*39+v*27)
                     +0.04*math.cos(v*71-u*52))
            a = round(255*max(0.,min(1.,edge*noise)))
            data.extend((a,a,a))
    def chunk(kind, payload):
        return struct.pack(">I",len(payload))+kind+payload+struct.pack(">I",zlib.crc32(kind+payload)&0xffffffff)
    path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack(">IIBBBBB",n,n,8,2,0,0,0))
                     +chunk(b'IDAT',zlib.compress(data))+chunk(b'IEND',b''))

def setup():
    import unreal
    import sys
    project=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
    sys.path.insert(0,str(project/'Tools'/'UE5'))
    from setup_phase3_seabed import import_asset
    dest="/Game/Assets/Seabed/Sediment"
    folder=project/'Saved'/'SedimentBuild'
    folder.mkdir(parents=True,exist_ok=True)
    source=folder/'T_SedimentSoft.png'
    make_mask(source)
    tex=import_asset(source,dest,unreal.Texture2D)
    tex.set_editor_property("srgb",False)
    unreal.EditorAssetLibrary.save_loaded_asset(tex)
    name="M_SedimentPuff"
    path=dest+"/"+name
    assets=unreal.EditorAssetLibrary
    mat=assets.load_asset(path) if assets.does_asset_exist(path) else unreal.AssetToolsHelpers.get_asset_tools().create_asset(name,dest,unreal.Material,unreal.MaterialFactoryNew())
    if not mat:
        raise RuntimeError("Unable to create sediment material")
    mat.set_editor_property("blend_mode",unreal.BlendMode.BLEND_TRANSLUCENT)
    mat.set_editor_property("shading_model",unreal.MaterialShadingModel.MSM_UNLIT)
    mat.set_editor_property("two_sided",True)
    edit=unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)
    def node(cls,x,y):
        result=edit.create_material_expression(mat,cls,x,y)
        if not result:
            raise RuntimeError("Unable to create "+cls.__name__)
        return result
    def wire(a,out,b,inp):
        if not edit.connect_material_expressions(a,out,b,inp):
            raise RuntimeError("Unable to connect "+inp)
    sample=node(unreal.MaterialExpressionTextureSample,-800,0)
    sample.set_editor_property("texture",tex)
    sample.set_editor_property("sampler_type",unreal.MaterialSamplerType.SAMPLERTYPE_LINEAR_COLOR)
    opacity=node(unreal.MaterialExpressionScalarParameter,-800,250)
    opacity.set_editor_property("parameter_name","PuffOpacity")
    opacity.set_editor_property("default_value",0.)
    mult=node(unreal.MaterialExpressionMultiply,-500,0)
    wire(sample,"R",mult,"A")
    wire(opacity,"",mult,"B")
    fade=node(unreal.MaterialExpressionDepthFade,-250,0)
    fade.set_editor_property("fade_distance_default",90.)
    wire(mult,"",fade,"Opacity")
    tint=node(unreal.MaterialExpressionVectorParameter,-500,-250)
    tint.set_editor_property("parameter_name","PuffTint")
    tint.set_editor_property("default_value",unreal.LinearColor(.23,.18,.12,1.))
    if not edit.connect_material_property(fade,"",unreal.MaterialProperty.MP_OPACITY):
        raise RuntimeError("Opacity output failed")
    if not edit.connect_material_property(tint,"",unreal.MaterialProperty.MP_EMISSIVE_COLOR):
        raise RuntimeError("Tint output failed")
    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat):
        raise RuntimeError("Sediment material save failed")
    unreal.log("[Sediment] Ready; no map or terrain changes. Launch and approach the sand.")

if __name__ == "__main__":
    setup()
