"""Deterministic first geology pass, in the archipelago survey metres."""
import math
import random
from collections import Counter
from archipelago_geometry import height, ANCHOR

# Category lengths (long horizontal dimension, or height for towers).
# Larger formations are intentional landmarks. Small rubble is decoration.
BASE = {"arch": 18, "boulder": 5, "caveentrance": 15, "caveinterior": 14,
        "overhang": 16, "reef_tower": 11, "reef_wall": 19, "rubble": 2.0}
REGIONS = (
    ("Savvy Gardens", 548, 550, 32, 23, 10),
    ("South Savvy Gardens", 557, 455, 32, 22, 8),
    ("Lantern Gardens", 280, 340, 42, 30, 9),
    ("Northwest Gardens", 380, 715, 53, 31, 10),
    ("Northwatch Ridge", 650, 665, 46, 31, 10),
    ("East Reef", 630, 420, 32, 48, 11),
    ("Outer Shelf", 820, 525, 55, 48, 8),
    ("Lantern Drop", 180, 390, 30, 49, 8),
    ("South Reef", 525, 285, 42, 35, 9),
    ("Northeast Shelf", 750, 740, 34, 29, 8),
)

def protected(x,y,clearance=0):
    # Leave the ship anchorage and a broad approach lane clear.
    if math.hypot(x-ANCHOR[0],y-ANCHOR[1]) < 32+clearance:
        return True
    if 460-clearance < x < 565+clearance and abs(y-500) < 17+clearance:
        return True
    # Preserve the Blue Hole mouth, and the principal Labyrinth channel.
    if math.hypot(x-710,y-250) < 44+clearance:
        return True
    if 195 < y < 365 and abs(x-(500+28*math.sin((y-230)/55))) < 11+clearance:
        return True
    return not (55+clearance < x < 945-clearance and 55+clearance < y < 945-clearance)

def generate():
    rng=random.Random(832941)
    output=[]
    def place(kind,zone,x,y,yaw=None,size=None,attempt_jitter=0):
        default=BASE[kind]
        target=size if size is not None else default*rng.uniform(.8,1.2)
        clearance=min(target*.43,12)
        if protected(x,y,clearance):
            return False
        z=height(x,y)
        if z > -4 or z < -180:
            return False
        # Large forms need water above them and stable foundation. Fine
        # vertical fitting is subsequently based on real imported bounds.
        if kind in ("arch","caveentrance","caveinterior","overhang","reef_tower","reef_wall") and z > -9:
            return False
        probe=min(target*.25,5)
        slopes=[height(x+dx,y+dy) for dx,dy in ((probe,0),(-probe,0),(0,probe),(0,-probe))]
        if max(slopes)-min(slopes) > max(2.5,target*.32):
            return False
        # Major landmarks cannot pile up; scatter rocks can nest along walls.
        large=kind not in ("rubble","boulder")
        for prev in output:
            other_large=prev["kind"] not in ("rubble","boulder")
            if large and other_large:
                gap=.42*(prev["size"]+target)
            elif kind=="boulder" and prev["kind"]=="boulder":
                gap=.48*(prev["size"]+target)
            elif kind=="rubble" and prev["kind"]=="rubble":
                gap=.45*(prev["size"]+target)
            elif large or other_large:
                gap=.18*(prev["size"]+target)
            else:
                gap=.30*(prev["size"]+target)
            if math.hypot(x-prev["x"],y-prev["y"]) < gap:
                return False
        output.append(dict(kind=kind,zone=zone,x=x,y=y,size=target,
                           yaw=rng.uniform(0,360) if yaw is None else yaw,z=z))
        return True

    # Two walls flanking a winding sandy channel. Their long axes follow
    # the channel, leaving a protected strip down the center.
    for y in range(216,355,23):
        cx=500+28*math.sin((y-230)/55)
        tangent=math.degrees(math.atan2(1,28/55*math.cos((y-230)/55)))
        for side in (-1,1):
            for offset in (25,30,36):
                if place("reef_wall","The Labyrinth",cx+side*offset,y,tangent+rng.uniform(-13,13),rng.uniform(14,21)):
                    break
    # Rim formations around the Blue Hole, never over its open mouth.
    for i in range(10):
        theta=i*2*math.pi/10+.18
        for radius in (62,68,75,81):
            if place(("reef_tower","reef_wall","overhang")[i%3],"Blue Hole Rim",710+radius*math.cos(theta),
                     250+radius*math.sin(theta),math.degrees(theta)+90,rng.uniform(10,16)):
                break

    # Deliberate landmarks (including arches close to launch).
    for kind,zone,x,y,yaw in (
        ("arch","Savvy Gardens",542,539,15),("arch","South Savvy Gardens",554,463,105),
        ("arch","Northwatch Ridge",635,643,25),("arch","Lantern Gardens",279,349,65),
        ("arch","Outer Shelf",803,521,95),("arch","South Reef",540,314,0),
        ("overhang","East Reef",638,399,110),("overhang","Northwest Gardens",380,695,45),
        ("overhang","Lantern Drop",199,397,90),
        ("caveentrance","Lantern Caverns",203,335,35),("caveinterior","Lantern Caverns",187,348,125),
        ("caveentrance","Northwatch Caverns",675,625,165),("caveinterior","Northwatch Caverns",695,632,75),
        ("caveentrance","East Caverns",786,365,90),("caveinterior","East Caverns",805,365,0),
        ("caveentrance","Southern Caverns",440,188,20),("caveinterior","Southern Caverns",426,188,110),
    ):
        for attempt in range(20):
            dx=dy=0 if attempt==0 else 1
            if attempt:
                a=rng.uniform(0,math.tau); r=rng.uniform(4,19)
                dx=r*math.cos(a);dy=r*math.sin(a)
            if place(kind,zone,x+dx,y+dy,yaw+rng.uniform(-10,10)):
                break

    # Cluster scatter, not uniform random coverage. Most of the kilometre
    # stays open; the dense formations are recognizable places.
    for zone,cx,cy,rx,ry,count in REGIONS:
        for i in range(count):
            kind=("boulder","reef_tower","boulder","overhang","reef_wall","boulder")[i%6]
            for _ in range(32):
                a=rng.uniform(0,math.tau); r=math.sqrt(rng.random())
                if place(kind,zone,cx+rx*r*math.cos(a),cy+ry*r*math.sin(a)):
                    break
        for i in range(9):
            for _ in range(24):
                a=rng.uniform(0,math.tau);r=math.sqrt(rng.random())
                if place("rubble",zone,cx+rx*r*math.cos(a),cy+ry*r*math.sin(a)):
                    break

    # Every type has at least three viable placements; variants cycle during
    # import. A few candidate sites are intentionally in deeper water.
    counts=Counter(p["kind"] for p in output)
    for kind in BASE:
        while counts[kind]<3:
            for _ in range(200):
                if place(kind,"Outer Shelf",rng.uniform(760,920),rng.uniform(310,690)):
                    counts[kind]+=1
                    break
            else:
                raise RuntimeError("Could not find valid site for "+kind)
    return output

if __name__=="__main__":
    p=generate()
    print(len(p),Counter(x["kind"] for x in p))
    print(Counter(x["zone"] for x in p))
