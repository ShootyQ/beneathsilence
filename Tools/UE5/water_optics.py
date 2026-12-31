"""Depth-aware, camera-local underwater color attenuation after tone mapping."""
import unreal

def create():
    folder="/Game/Assets/Seabed"
    name="M_ShelfOptics586"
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
    # Use the camera rather than the sub centre so bobbing and the seat slider
    # cannot drag the overhead pattern around. Same centred 2048 m tile as world.
    eye=node(unreal.MaterialExpressionCameraPositionWS,-1840,1190)
    eye_scale=node(unreal.MaterialExpressionMultiply,-1620,1190)
    eye_scale.set_editor_property("const_b",1.0/204800.0)
    eye_shift=node(unreal.MaterialExpressionAdd,-1400,1190)
    eye_shift.set_editor_property("const_b",.5)
    eye_pack=node(unreal.MaterialExpressionFrac,-1180,1190)
    for src,dst,pin in ((eye,eye_scale,"A"),(eye_scale,eye_shift,"A"),(eye_shift,eye_pack,"")):
        if not edit.connect_material_expressions(src,"",dst,pin):
            raise RuntimeError("Cannot create camera coordinates for wave underside")
    clock=node(unreal.MaterialExpressionTime,-900,1130)
    sun=node(unreal.MaterialExpressionVectorParameter,-900,1320)
    sun.set_editor_property("parameter_name","SunProjection")
    sun.set_editor_property("default_value",unreal.LinearColor(.3,-.2,.15,1))
    gain=param("CausticGain",1.,1530)
    code=node(unreal.MaterialExpressionCustom,-460,180)
    code.set_editor_property("output_type",unreal.CustomMaterialOutputType.CMOT_FLOAT3)
    pairs=[(scene,"Color","SceneRGB"),(depth,"Color","DepthCm"),(strength,"","Strength"),(day,"","Day"),(dive,"","DiveDepth")]
    pairs.extend([(packed,"","WrappedPos"),(clock,"","WaveClock"),(sun,"","SunSlope"),(gain,"","RippleGain")])
    pairs.append((eye_pack,"","PackedEye"))
    pairs.append((node(unreal.MaterialExpressionCameraVectorWS,-900,1680),"","ToEye"))
    pairs.append((param("LivingSurface",0.,1820),"","Live"))
    for i,key in enumerate(("EntryClock","SwellWeather","WaveSouth","WaveCentre","WaveNorth","DepthScatter","DepthProfile","LampAxis")):
        v=node(unreal.MaterialExpressionVectorParameter,-900,2020+i*200)
        v.set_editor_property("parameter_name",key)
        v.set_editor_property("default_value",unreal.LinearColor(0,0,0,1))
        pairs.append((v,"",key))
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
// Profile is evaluated once per frame in DepthAtmosphere.h.
float deep=saturate(DepthProfile.z);
float ambient=saturate(DepthProfile.y);
float3 ray=-normalize(ToEye.xyz);
float exterior=smoothstep(0.,1.8,metres);
float beam=smoothstep(.809,.961,dot(ray,LampAxis.xyz))*(1.-smoothstep(6.,36.,metres));
// More transparent tropical water: keep warm colors on nearby reefs,
// with stronger blue absorption/scattering only as distance/depth increases.
float3 extinction=lerp(float3(.032,.014,.009),float3(.16,.10,.075),deep);
float chop=saturate(SunSlope.z);
float storm=saturate(SwellWeather.z);
float rough=max(chop,storm);
float activeWave=Live*(1.0-smoothstep(44.,64.,DiveDepth));
extinction*=lerp(1.,lerp(.77,1.8,rough),Live*(1.-deep));
// Preserve close-range color in the real bow light cones. Never add light.
float3 transmission=exp(-extinction*metres*(1.-.57*beam*deep));
float daylight=saturate(Day)*ambient;
float3 scatter=lerp(float3(.018,.047,.064)*ambient,DepthScatter.xyz,saturate(Day));
float3 original=max(SceneRGB.rgb,0.0);
float3 lifted=pow(original,0.87);
float luma=dot(lifted,float3(.2126,.7152,.0722));
lifted=max(0.0,lerp(luma.xxx,lifted,1.14));
float tropical=smoothstep(0.0,2.0,metres)*daylight;
float3 lit=lerp(original,lifted,tropical*.72);
lit*=lerp(1.,lerp(ambient,1.,beam),exterior);
// A common projected irradiance pattern for visible depth-writing geometry.
float3 worldM=(WrappedPos.xyz-.5)*2048.0;
float waterZ=-worldM.z;
float rangeMask=1.0-smoothstep(27.0,62.0,metres);
float sunMask=smoothstep(.45,1.65,waterZ)*(1.0-smoothstep(22.0,46.0,waterZ));
float sunlit=smoothstep(.25,.78,Day)*DepthProfile.x*(1.-smoothstep(52.,64.,DiveDepth));
float weight=saturate(Strength)*sunlit*rangeMask*sunMask*smoothstep(.0,1.4,metres);
weight*=smoothstep(.045,.27,luma)*clamp(RippleGain,0.0,2.0);
float2 q=worldM.xy-waterZ*SunSlope.xy;
// Quadratic patch of measured heights, in metres, around the sun entry point.
float2 localUV=saturate(.5+(q-EntryClock.xy)/18.);
float2 invUV=1.-localUV;
float3 bx=float3(invUV.x*invUV.x,2.*localUV.x*invUV.x,localUV.x*localUV.x);
float3 by=float3(invUV.y*invUV.y,2.*localUV.y*invUV.y,localUV.y*localUV.y);
float3 rows=float3(dot(WaveSouth.xyz,bx),dot(WaveCentre.xyz,bx),dot(WaveNorth.xyz,bx));
float swell=dot(rows,by);
float2 tilt=clamp(float2(WaveCentre.z-WaveCentre.x,WaveNorth.y-WaveSouth.y)/18.,-.18,.18);
float2 wind=SwellWeather.xy;
float t=activeWave>0. ? EntryClock.z : WaveClock;
float2 flow=float2(dot(q,wind),dot(q,float2(-wind.y,wind.x)));
float shadow=sin(flow.x*.56+.21*flow.y-t*1.07+swell*1.9)
            *cos(flow.y*.34-t*.37+swell);
float cloud=clamp(.14*shadow+.12*swell,-.27,.21);
float daylightMask=activeWave*sunlit*saturate(RippleGain)*(1.-storm);
lit*=1.+cloud*daylightMask*rangeMask*sunMask*smoothstep(0.,2.,metres);
q+=activeWave*(tilt*min(waterZ,22.)*.34+wind*swell*.18);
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
// Camera-ray intersection with the mean sea plane. Screen depth alone is
// unreliable here because the native ocean can be invisible from below.
float3 eyeM=(PackedEye.xyz-.5)*2048.;
float travel=max(.05,-eyeM.z)/max(.045,ray.z);
float clearPath=DepthCm.r>90000. ? 1. : smoothstep(-.55-1.8*chop,.04,worldM.z);
float surface=activeWave*clearPath*smoothstep(.035,.18,ray.z)*smoothstep(0.,1.5,metres)
            *(1.-smoothstep(72.,162.,travel))*smoothstep(.05,1.2,-eyeM.z);
float2 entry=eyeM.xy+travel*ray.xy;
float2 uvSea=float2(dot(entry,wind),dot(entry,float2(-wind.y,wind.x)));
// Fade short ripples at grazing angles before they can alias.
float footprint=length(fwidth(uvSea));
[branch] if (surface>.0001)
{
    float fine=1.-smoothstep(.09,.48,footprint);
    float medium=1.-smoothstep(.42,1.6,footprint);
    float2 phase=uvSea+.48*sin(uvSea.yx*float2(.51,.34)+t*float2(.67,-.54));
    float2 swellSlope=sin(float2(dot(phase,float2(.66,.19))-t*1.53,
                                  dot(phase,float2(.32,-.89))-t*1.19));
    float2 folds=sin(phase*float2(1.87,2.34)+phase.yx*float2(.68,-.47)
                     +swellSlope*1.46-t*float2(2.26,-1.95));
    float2 lace=sin(phase.yx*float2(6.7,8.3)+phase*float2(3.4,-2.1)
                    +folds*1.68-t*float2(3.2,-3.85));
    float2 wavesXY=(.53*swellSlope+.32*medium*folds+.15*fine*lace)*(.17+.24*chop);
    float2 slopeXY=tilt*.64+wind*wavesXY.x+float2(-wind.y,wind.x)*wavesXY.y;
    float3 normalUp=normalize(float3(-slopeXY,1.));
    float incidence=saturate(dot(ray,normalUp));
    // Total internal reflection outside the refracted sky window.
    float skyWindow=smoothstep(.626,.697,incidence);
    float2 baseUV=GetDefaultSceneTextureUV(Parameters,14);
    float2 warpedUV=ClampSceneTextureUV(baseUV+slopeXY*.048,14);
    float tapDepth=SceneTextureLookup(warpedUV,1,false).r;
    float3 sampleRGB=SceneTextureLookup(warpedUV,14,false).rgb;
    float safeTap=smoothstep(280.,400.,tapDepth)*(1.-smoothstep(.015,.065,abs(tapDepth-DepthCm.r)/max(1.,DepthCm.r)));
    float3 shimmer=lerp(original,sampleRGB,safeTap*.82);
    // Paint the reflected water column even when scene color is featureless sky.
    float facets=saturate(.48+.29*swellSlope.x-.19*swellSlope.y+.26*folds.x*medium+.13*lace.y*fine);
    float ridge=pow(saturate(1.-abs(facets-.72)*5.),3.)*medium;
    float3 mirror=lerp(float3(.014,.115,.185),float3(.075,.54,.61),facets);
    mirror+=float3(.24,.36,.33)*ridge*(.4+.6*facets);
    mirror=mirror*(.055+.945*daylight)+shimmer*.075*daylight;
    float3 sky=lerp(shimmer,float3(.52,.89,.98),.38)*daylight*(.78+.26*facets);
    float3 sunRay=normalize(float3(-SunSlope.xy+slopeXY*.45,1.));
    float d2=dot(ray-sunRay,ray-sunRay);
    float disk=1.-smoothstep(.00004,.00032,d2);
    float halo=.33*exp(-d2*37.)+.46*exp(-d2*560.);
    float3 ceiling=lerp(mirror,sky,skyWindow);
    ceiling+=float3(1.,.96,.78)*daylightMask*(1.-.43*rough)*(halo+disk*1.35);
    float clarity=exp(-(.012+.009*rough)*travel);
    underwater=lerp(underwater,lerp(scatter,saturate(ceiling),clarity),surface);
}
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
