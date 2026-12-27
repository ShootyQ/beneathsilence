"""Regenerate the movable hardware library with blender -b -P tools/cockpit_generation/hardware.py."""
from pathlib import Path
import runpy
from math import cos, sin, radians, pi

# Reuse the cabin generator's local-coordinate modeling helpers.
layout = runpy.run_path(str(Path(__file__).with_name('build.py')))
bpy = layout['bpy']
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
for name in ('mount','finish','sweep','plate','rim','bolt','tube','fasten','circle',
             'steel','panel','rubber','edge','brass','copper','export'):
    globals()[name] = layout[name]
mount()

def turned(profile, mat, segments=20):
    sweep([circle(0,0,z,r,segments) for z,r in profile],mat)

# Local +Z points out of the panel. Dynamic pieces have their origin at the hinge.
turned([(-.010,.013),(-.003,.014),(0,.014)],rubber)
turned([(0,.013),(.004,.013),(.006,.011)],brass,6)
turned([(.005,.009),(.009,.008),(.010,.006)],steel)
finish('ToggleSocket')
turned([(-.004,.004),(.002,.006),(.006,.003),(.022,.004),
        (.025,.0053),(.034,.0053),(.037,.003)],edge,12)
finish('ToggleBat')

plate(0,0,.005,.042,.061,.014,rubber,.006,.002)
for s in (-1,1):
    plate(.018*s,0,.018,.005,.056,.018,edge,.002,.001)
finish('SwitchGuard')
plate(0,0,.012,.028,.046,.018,copper,.005,.002)
for y in (-.016,-.012,-.008):
    plate(0,y,.0135,.019,.0018,.003,copper,.0007,.0003)
finish('Rocker')
plate(0,.012,.013,.0025,.009,.002,edge,.001,.0004)
finish('RockerMark')

turned([(-.010,.015),(.002,.016),(.005,.014)],steel)
rim(0,0,.004,.014,.003,.004,brass)
finish('ButtonWell')
turned([(-.011,.0105),(.004,.0105),(.006,.0095),(.007,.006)],rubber)
finish('PushCap')
# Stop lid is hinged at the top edge. Leave the button visible between the rails.
for x in (-.016,.016):
    plate(x,-.020,.003,.005,.043,.007,copper,.002,.001)
plate(0,-.038,.004,.037,.008,.009,copper,.003,.001)
tube([(-.021,0,0),(.021,0,0)],.004,edge)
finish('StopBail')

turned([(-.012,.027),(.001,.028),(.004,.026)],steel)
rim(0,0,.002,.028,.0025,.004,brass)
finish('KnobSeat')
for i in range(21):
    a=radians(-130+13*i)
    r=.037 if i%5==0 else .034
    tube([(.029*cos(a+pi/2),.029*sin(a+pi/2),.002),
          (r*cos(a+pi/2),r*sin(a+pi/2),.002)],.001,edge,5)
finish('Scale')
# Four discrete index marks for range and mode.
for i in range(4):
    a=radians(-130+260*i/3)+pi/2
    tube([(.029*cos(a),.029*sin(a),.002),(.036*cos(a),.036*sin(a),.002)],.0016,edge,6)
finish('Detents')
turned([(.003,.020),(.007,.023),(.025,.023),(.029,.020),(.030,.018)],rubber,32)
for i in range(20):
    a=2*pi*i/20
    x,y=.0228*cos(a),.0228*sin(a)
    tube([(x,y,.008),(x,y,.024)],.0014,rubber,5)
finish('KnurledDial')
plate(0,.012,.031,.003,.016,.003,edge,.001,.0004)
finish('IndexLine')

plate(0,0,.007,.082,.171,.023,steel,.012)
plate(0,0,.008,.027,.143,.006,rubber,.01)
fasten(0,0,.062,.149,.008)
for s in (-1,1):
    plate(.017*s,0,.014,.004,.137,.01,edge,.0018,.001)
    for i in range(-4,5):
        plate(.029*s,.015*i,.009,.016 if i%4==0 else .009,.002,.003,brass,.0008,.0003)
finish('Quadrant')
turned([(-.007,.009),(.009,.009),(.014,.006),(.086,.006),(.096,.011),(.113,.011)],edge,12)
finish('Shaft')
tube([(x,0,.112) for x in [-.051,-.047,-.042,-.019,.019,.042,.047,.051]],
     [.013,.018,.019,.016,.016,.019,.018,.013],rubber,20)
finish('LeverHandle')
for s in (-1,1):
    tube([(.044*s,0,.112),(.047*s,0,.112)],[.019,.0185],brass,20)
    tube([(.051*s,0,.112),(.053*s,0,.112)],.009,edge,16)
finish('EndCaps')

# Lens, lamp rims and pointers use unit radius, scaled at the mount.
turned([(-.8,1.32),(.1,1.32),(.32,1.15)],steel)
rim(0,0,.16,1.21,.21,.29,brass)
finish('TellTale')
turned([(.23,1),(.45,1),(.68,.88),(.83,.6),(.89,.25)],rubber)
finish('Lens')
sweep([[(x,y,z) for x,y in [(-.05,-.24),(.05,-.24),(.028,.5),(.008,.84),(-.008,.84),(-.028,.5)]]
       for z in (-.018,.018)],copper)
finish('Pointer')
turned([(-.07,.12),(.045,.12),(.064,.09)],brass)
turned([(.063,.055),(.078,.055)],steel,6)
finish('Spindle')
export('hardware.glb')
