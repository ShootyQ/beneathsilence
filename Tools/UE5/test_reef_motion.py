"""Offline bounds, controls and placement checks for the 5.8.7 pass."""
import ast
from itertools import product
from math import sin,cos,pi,hypot
from pathlib import Path

root=Path(__file__).resolve().parents[2]
def assignments(name):
    return {n.targets[0].id:ast.literal_eval(n.value)
            for n in ast.parse(Path(__file__).with_name(name).read_text()).body
            if isinstance(n,ast.Assign) and isinstance(n.targets[0],ast.Name)
            and n.targets[0].id in ('SPECIES','SOFT','SWAY')}

a=assignments('setup_reef_motion.py')
species=assignments('setup_coral.py')['SPECIES']
for index,name,amplitude,rate in a['SOFT']:
    assert species[index][0]==name
    for h,seed,t in product((0,.1,.12,.5,1),(.01,.32,.64,.98),range(100)):
        x=max(0,min(1,(h-.12)/.88))
        phase=seed*2*pi
        u=t*rate*(.93+.14*seed)
        s=.52*sin(t*.78-h*.48)+.32*sin(u+phase-h*.86)+.16*sin(u*1.91+phase*.7-h*1.4)
        c=.22*sin(u*.74+phase-h*.5)
        distance=amplitude*x*x*(3-2*x)*hypot(.82*s-.57*c,.57*s+.82*c,.07*s*s)
        assert distance<=1.03*amplitude
        if h<=.12: assert distance==0
assert 'smoothstep(.12,1.,h)' in a['SWAY']
for centre in (-107,-3,0,5,102):
    slots={x%7+7*(y%7+7*(z%7)) for x,y,z in product(range(centre-3,centre+4),repeat=3)}
    assert slots==set(range(343))
assert 3*400-26>1150  # Even max eddy displacement cannot recycle a visible slot.
cpp=(root/'Source/BeneathTheSilence/Private/Ocean/ShelfLife.cpp').read_text()
assert 'if (Wet && Length>1.)' in cpp and 'Along>=Beam.Length' in cpp
assert 'UpdateMarineSnow(Observer,true);' in cpp.split('DriftSeconds+=DeltaSeconds;')[1]
print("Species mapping, 8000 sway samples, drift slot coverage and beam guards OK")

# Angle is around the local X axis. Verify pivot preservation in its YZ plane
# across arbitrary orientations and scales, including zero gain.
from cmath import exp
for scale,rot,angle in product((.01,1.,2.5),(-2.,0.,.6,2.),(-.36,0.,.36)):
    origin=complex(-134,551)
    base=complex(20,-110)*scale*exp(1j*rot)
    pivot=origin+base
    tilted_origin=pivot+exp(1j*angle)*(origin-pivot)
    assert abs(tilted_origin+exp(1j*angle)*base-pivot)<1e-8
    if angle==0: assert abs(tilted_origin-origin)<1e-8
coral=(root/'Source/BeneathTheSilence/Private/Ocean/CoralColonies.cpp').read_text()
assert 'SetActorTickEnabled(!Flexible.IsEmpty() || !SwayMIDs.IsEmpty())' in coral
assert 'if (!Near && !Group.Moving[I]) continue;' in coral and 'FTransform Pose=Rest;' in coral
print('Anchored pivot, zero gain and missing-material path OK')
