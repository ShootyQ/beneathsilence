"""Depth-aware, camera-local underwater color attenuation after tone mapping."""
import unreal

def create():
    folder="/Game/Assets/Seabed"
    name="M_ShelfOptics583"
    assets=unreal.EditorAssetLibrary
    path=folder+"/"+name
    mat=assets.load_asset(path) if assets.does_asset_exist(path) else unreal.AssetToolsHelpers.get_asset_tools().create_asset(name,folder,unreal.Material,unreal.MaterialFactoryNew())
    if not mat: raise RuntimeError("Cannot create water optics material")
    mat.set_editor_property("material_domain",unreal.MaterialDomain.MD_POST_PROCESS)
    mat.set_editor_property("blendable_location",unreal.BlendableLocation.BL_SCENE_COLOR_AFTER_TONEMAPPING)
    edit=unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)
    def node(cls,x,y):
        n=edit.create_material_expression(mat,cls,x,y)
        if not n: raise RuntimeError("Can't create "+cls.__name__)
        return n
    def param(name,value,y):
        n=node(unreal.MaterialExpressionScalarParameter,-900,y)
        n.set_editor_property("parameter_name",name)
        n.set_editor_property("default_value",value)
        return n
    scene=node(unreal.MaterialExpressionSceneTexture,-900,0)
    scene.set_editor_property("scene_texture_id",unreal.SceneTextureId.PPI_POST_PROCESS_INPUT0)
    depth=node(unreal.MaterialExpressionSceneTexture,-900,220)
    depth.set_editor_property("scene_texture_id",unreal.SceneTextureId.PPI_SCENE_DEPTH)
    strength=param("WaterStrength",0.,440)
    day=param("WaterDaylight",1.,580)
    dive=param("WaterDepth",0.,720)
    # Convert world centimetres to a wrapped float3 before entering Custom.
    # First wrap boundary is 1024m from the centre, beyond the archipelago.
    world=node(unreal.MaterialExpressionWorldPosition,-1840,970)
    scale=node(unreal.MaterialExpressionMultiply,-1620,970)
    scale.set_editor_property("const_b",1.0/204800.0)
    shift=node(unreal.MaterialExpressionAdd,-1400,970)
    shift.set_editor_property("const_b",0.5)
    packed=node(unreal.MaterialExpressionFrac,-1180,970)
    for src,dst,pin in ((world,scale,"A"),(scale,shift,"A"),(shift,packed,"")):
        if not edit.connect_material_expressions(src,"",dst,pin):
            raise RuntimeError("Cannot create world-space caustic coordinates")
    clock=node(unreal.MaterialExpressionTime,-900,1130)
    sun=node(unreal.MaterialExpressionVectorParameter,-900,1320)
    sun.set_editor_property("parameter_name","SunProjection")
    sun.set_editor_property("default_value",unreal.LinearColor(.3,-.2,.15,1))
    gain=param("CausticGain",1.,1530)
    code=node(unreal.MaterialExpressionCustom,-460,180)
    code.set_editor_property("output_type",unreal.CustomMaterialOutputType.CMOT_FLOAT3)
    pairs=[(scene,"Color","SceneRGB"),(depth,"Color","DepthCm"),(strength,"","Strength"),(day,"","Day"),(dive,"","DiveDepth")]
    pairs.extend([(packed,"","WrappedPos"),(clock,"","WaveClock"),(sun,"","SunSlope"),(gain,"","RippleGain")])
    inputs=[]
    for _,_,name in pairs:
        a=unreal.CustomInput()
        a.set_editor_property("input_name",name)
        inputs.append(a)
    code.set_editor_property("inputs",inputs)
    code.set_editor_property("code", """
// The first 2.8 metres are untouched: the cockpit is not submerged.
// Attenuation is bounded in the post-tonemap buffer, not extra light/exposure.
float metres=clamp((DepthCm.r-280.0)*0.01,0.0,200.0);
float deep=smoothstep(18.0,95.0,DiveDepth);
// More transparent tropical water: keep warm colors on nearby reefs,
// with stronger blue absorption/scattering only as distance/depth increases.
float3 extinction=lerp(float3(.032,.014,.009),float3(.16,.10,.075),deep);
float3 transmission=exp(-extinction*metres);
float daylight=saturate(Day)*(1.0-deep*0.97);
float3 scatter=lerp(float3(.018,.047,.064),float3(.105,.56,.73),daylight);
float3 original=max(SceneRGB.rgb,0.0);
float3 lifted=pow(original,0.87);
float luma=dot(lifted,float3(.2126,.7152,.0722));
lifted=max(0.0,lerp(luma.xxx,lifted,1.14));
float tropical=smoothstep(0.0,2.0,metres)*daylight;
float3 lit=lerp(original,lifted,tropical*.72);
// A common projected irradiance pattern for visible depth-writing geometry.
float3 worldM=(WrappedPos.xyz-.5)*2048.0;
float waterZ=-worldM.z;
float rangeMask=1.0-smoothstep(27.0,62.0,metres);
float sunMask=smoothstep(.45,1.65,waterZ)*(1.0-smoothstep(22.0,46.0,waterZ));
float sunlit=smoothstep(.25,.78,Day)*(1.0-smoothstep(22.0,52.0,DiveDepth));
float weight=saturate(Strength)*sunlit*rangeMask*sunMask*smoothstep(.0,1.4,metres);
weight*=smoothstep(.045,.27,luma)*clamp(RippleGain,0.0,2.0);
float2 q=worldM.xy-waterZ*SunSlope.xy;
float chop=saturate(SunSlope.z);
float t=WaveClock;
float2 warped=q+(.18+.08*chop)*sin(q.yx*2.17+float2(t*.67,-t*.49))
               +.10*cos(q.xy*3.16+q.yx*1.31+float2(-t*.43,t*.58));
float3 waves=sin(float3(dot(warped,float2(4.8,1.2)),dot(warped,float2(-1.7,5.1)),
                        dot(warped,float2(3.1,-3.7)))+t*float3(.73,-.51,.37));
float3 seams=abs(waves.xyz-waves.yzx);
float edge=min(seams.x,min(seams.y,seams.z));
float width=.145+.045*chop;
float aa=min(.55,fwidth(edge));
float network=(1.0-smoothstep(.01,width+aa,edge))*(1.0-smoothstep(.24,.55,aa));
// Retain broad moving pools of light even when fine seams are subpixel.
float pools=sin(dot(q,float2(.68,.37))+t*.42+.55*waves.x)
           *cos(dot(q,float2(-.35,.71))-t*.31);
float glint=network*(.87-.27*chop)-.09+.17*pools;
lit+=clamp(weight*glint,-.65,.98)*float3(1.0,.98,.84)*lit*(1.0-saturate(lit));
float3 underwater=lit*transmission+scatter*(1.0-transmission);
return lerp(SceneRGB.rgb,underwater,saturate(Strength));
""")
    for src,out,inp in pairs:
        if not edit.connect_material_expressions(src,out,code,inp):
            raise RuntimeError("Cannot connect water optics "+inp)
    if not edit.connect_material_property(code,"",unreal.MaterialProperty.MP_EMISSIVE_COLOR):
        raise RuntimeError("Cannot connect water optics output")
    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat): raise RuntimeError("Cannot save "+path)
    return mat
