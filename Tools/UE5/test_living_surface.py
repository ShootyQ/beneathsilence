"""Offline projection, material wiring and weather checks. Run without Unreal."""
from pathlib import Path
from math import sin, cos, degrees, radians, acos, exp

root=Path(__file__).resolve().parents[2]
shader=(root/"Tools/UE5/water_optics.py").read_text()
pawn=(root/"Source/BeneathTheSilence/Private/Submarine/SubmarinePawn.cpp").read_text()
for key in ("LivingSurface","WaveSouth","WaveCentre","WaveNorth","SwellWeather","EntryClock","M_ShelfOptics586"):
    assert key in shader and key in pawn,key
assert "FOceanWaveSampler::SampleSurfaceHeight(GetWorld(),P,Params)" in pawn
assert "smoothstep(0.,1.5,metres)" in shader and "DepthCm.r-280.0" in shader
assert "PackedEye" in shader and "1.0-smoothstep(44.,64.,DiveDepth)" in shader
for elevation,yaw in ((22,-50),(64,-35)):
    pitch=degrees(acos(cos(radians(elevation))/1.333))
    assert 41<pitch<75
    print("Look towards",180+yaw,"degrees, pitch",round(pitch,1))
for channel in (.032,.014,.009):
    for m in (1,20,40,100):
        assert 0<exp(-channel*m*1.8)<exp(-channel*m)<exp(-channel*m*.77)<1
for i in range(101):
    u=i/100
    weights=((1-u)**2,2*u*(1-u),u*u)
    assert abs(sum(weights)-1)<1e-6 and min(weights)>=0
print("Surface checks passed")

def smooth(a,b,x):
    u=max(0,min(1,(x-a)/(b-a)))
    return u*u*(3-2*u)

def underside(depth,pitch,scene_cm=1e6,hit_z=0,chop=.2):
    z=sin(radians(pitch))
    distance=max(.05,depth)/max(.045,z)
    clear=1 if scene_cm>90000 else smooth(-.55-1.8*chop,.04,hit_z)
    return ((1-smooth(44,64,depth))*clear*smooth(.035,.18,z)
            *smooth(0,1.5,(scene_cm-280)*.01)*(1-smooth(72,162,distance))
            *smooth(.05,1.2,depth))

assert underside(12.6,12)>.99
assert underside(12.6,65)>.99
assert underside(12.6,-5)==underside(12.6,0)==0
assert underside(12.6,65,200,-10)==0
assert underside(12.6,45,900,-6)==0
assert underside(65,65)==underside(0,65)==0
assert smooth(.626,.697,sin(radians(12)))==0
assert smooth(.626,.697,sin(radians(65)))==1
assert 'float3 mirror=' in shader and 'float3 eyeM=(PackedEye.xyz-.5)*2048.' in shader
print("Underside visibility, cockpit, submerged geometry and sky window checks passed")
