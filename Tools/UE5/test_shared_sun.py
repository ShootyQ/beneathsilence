"""Offline checks for the shallow light projection and its safety masks."""
import math
import unittest

def smooth(a,b,x):
    t=max(0,min(1,(x-a)/(b-a)))
    return t*t*(3-2*t)

def weight(day=1,z=8,dive=8,distance=12,luma=.45):
    return (smooth(.45,1.65,z)*(1-smooth(12,43,z))*smooth(.25,.78,day)*
            (1-smooth(22,52,dive))*(1-smooth(27,62,distance))*
            smooth(0,1.4,distance-2.8)*smooth(.045,.27,luma))

class SharedSun(unittest.TestCase):
    def test_masks(self):
        self.assertEqual(weight(),1)
        for args in [dict(day=0),dict(day=.18),dict(z=-1),dict(z=43),
                     dict(dive=52),dict(distance=2.8),dict(distance=80),dict(luma=.02)]:
            self.assertEqual(weight(**args),0)

    def test_world_projection(self):
        for elevation in (1.5,22,64,82):
            sw=math.cos(math.radians(elevation))/1.333
            slope=sw/math.sqrt(1-sw*sw)
            for x in (-600,-2,0,300,600):
                for depth in (2,15,40):
                    hit=x+depth*slope
                    packed=(hit/2048+.5)%1
                    self.assertAlmostEqual((packed-.5)*2048-depth*slope,x)

    def test_highlight_bound(self):
        for gain in (-.052,.488):
            for i in range(101):
                light=i/100
                self.assertTrue(0<=light+gain*light*(1-light)<=1)

if __name__=="__main__":
    unittest.main()
