"""Tileable encrusting-coral / coralline-algae substrate for the reef showcase.
Run from project root with NumPy and Pillow installed. Original generated art.
"""
import numpy as np
from PIL import Image
from pathlib import Path
from scipy.ndimage import gaussian_filter

N=512
rng=np.random.default_rng(814)
yy,xx=np.mgrid[0:N,0:N].astype(np.float32)
# Periodic, irregular living colonies: patches have their own local polyp
# structure rather than looking like uniformly colored stone.
palette=np.array([[117,64,81],[147,83,106],[171,109,101],[183,145,97],
                  [132,104,124],[191,166,133],[82,111,105],[110,75,53]],dtype=float)
best=np.full((N,N),1e9); second=best.copy()
color=np.zeros((N,N,3)); tex=np.zeros((N,N)); kind=np.zeros((N,N))
for j in range(19):
    for i in range(19):
        cx=(i+rng.uniform(.1,.9))*N/19; cy=(j+rng.uniform(.1,.9))*N/19
        dx=(xx-cx+N/2)%N-N/2; dy=(yy-cy+N/2)%N-N/2
        angle=rng.uniform(0,2*np.pi); u=np.cos(angle)*dx+np.sin(angle)*dy;v=-np.sin(angle)*dx+np.cos(angle)*dy
        dist=np.sqrt((u*rng.uniform(.8,1.1))**2+(v*rng.uniform(.8,1.1))**2)
        mask=dist<best
        second=np.where(mask,best,np.minimum(second,dist))
        best=np.minimum(best,dist)
        c=palette[rng.integers(len(palette))]*rng.uniform(.84,1.18)
        color[mask]=c
        a=np.arctan2(dy,dx)
        tex[mask]=(np.cos(dist*.65+2.5*np.sin(a*5))*.5+.5)[mask]
        kind[mask]=rng.uniform(.5,1.0)
noise=gaussian_filter(rng.normal(size=(N,N)),1.2,mode='wrap')
noise=noise/(noise.std()+1e-6)
seam=np.clip((second-best)/5.0,0,1)
grain=.88+.09*noise+.13*tex*kind
shade=(.50+.50*seam)*grain
out=np.clip(color*shade[...,None],0,255).astype(np.uint8)
Image.fromarray(out).quantize(colors=256, dither=Image.Dither.FLOYDSTEINBERG).save(Path("assets/textures/seafloor/reef_crust.png"),optimize=True)
