"""Seamless, irregular sand textures: dispersed ripple patches, mixed grains."""
import math
import random
from pathlib import Path
from seabed_geometry import png

def make_maps(folder, n=512):
    folder=Path(folder)
    folder.mkdir(parents=True,exist_ok=True)
    rng=random.Random(8057)
    tau=math.tau
    heights=[]
    colors=bytearray()
    for j in range(n):
        v=j/n*tau
        for i in range(n):
            u=i/n*tau
            # Seamlessly vary ripple direction, wavelength and active patches.
            warp=2.9*math.sin(2*v+u)+1.3*math.sin(3*u-2*v)+.8*math.cos(4*v-u)
            a=math.sin(24*u+7*v+warp)
            b=math.sin(13*u-21*v+2.6*math.sin(2*u+v))
            blend=.5+.5*math.sin(2*u-v+math.sin(3*v))
            patch=max(0,min(1,.48+.37*math.sin(u+2*v)+.27*math.cos(3*u-v)))
            rip=((.5+.5*a)**1.9*blend+(.5+.5*b)**1.9*(1-blend))*patch
            mottling=.52*math.sin(3*u+2*v)+.32*math.cos(5*u-4*v)+.16*math.sin(11*u+7*v)
            grain=rng.random()-.5
            h=.021*rip+.004*mottling+.0008*grain
            heights.append(h)
            tone=11*mottling+6*rip+grain*18
            colors.extend(max(0,min(255,round(c+tone))) for c in (208,204,184))
    normal=bytearray()
    d=12/n
    for j in range(n):
        for i in range(n):
            dx=(heights[j*n+(i+1)%n]-heights[j*n+(i-1)%n])/(2*d)
            dy=(heights[((j+1)%n)*n+i]-heights[((j-1)%n)*n+i])/(2*d)
            length=math.sqrt(dx*dx+dy*dy+1)
            normal.extend(round(127.5*(1+q/length)) for q in (-dx,-dy,1))
    png(folder/'natural_sand_color.png',n,bytes(colors))
    png(folder/'natural_sand_normal.png',n,bytes(normal))
