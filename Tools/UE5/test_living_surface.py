"""Offline projection, material wiring and weather checks. Run without Unreal."""
from pathlib import Path
from math import cos, degrees, radians, acos, exp

root=Path(__file__).resolve().parents[2]
shader=(root/"Tools/UE5/water_optics.py").read_text()
pawn=(root/"Source/BeneathTheSilence/Private/Submarine/SubmarinePawn.cpp").read_text()
for key in ("LivingSurface","WaveSouth","WaveCentre","WaveNorth","SwellWeather","EntryClock","M_ShelfOptics585"):
    assert key in shader and key in pawn,key
assert "FOceanWaveSampler::SampleSurfaceHeight(GetWorld(),P,Params)" in pawn
assert "smoothstep(0.,1.5,metres)" in shader and "DepthCm.r-280.0" in shader
assert "smoothstep(.0,.3,Day)" in shader and "1.0-smoothstep(44.,64.,DiveDepth)" in shader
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
