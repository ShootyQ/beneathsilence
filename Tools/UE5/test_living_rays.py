"""Offline numerical checks for the shaft grid and light envelope."""
import math
import unittest

def slot(x,y):
    return 2*(x%7+7*(y%7))

def smooth(a,b,x):
    t=max(0,min(1,(x-a)/(b-a)))
    return t*t*(3-2*t)

class LivingRays(unittest.TestCase):
    def test_crossing(self):
        for cx in (-24,-7,-1,0,1,7,24):
            for cy in range(-8,9):
                slots=[slot(cx+i,cy+j)+side for i in range(-3,4)
                       for j in range(-3,4) for side in (0,1)]
                self.assertEqual(sorted(slots),list(range(98)))
                self.assertEqual(slot(cx-3,cy),slot(cx+4,cy))

    def test_projection(self):
        for e in (1.5,22,64,82):
            sw=math.cos(math.radians(e))/1.333
            slope=sw/math.sqrt(1-sw*sw)
            for z in (65,500,2200,4200):
                self.assertAlmostEqual((1850+z*slope)+slope*(-z),1850)

    def test_envelope(self):
        for d in (0,160,420,1450,2300,4000):
            fade=smooth(160,420,d)*(1-smooth(1450,2300,d))
            self.assertEqual(fade,1 if d in (420,1450) else 0)
        for depth in (0,1,8,22,48,100):
            weight=smooth(.3,2,depth)*(1-smooth(22,48,depth))
            if depth==0 or depth>=48: self.assertEqual(weight,0)
            if depth in (8,22): self.assertEqual(weight,1)

if __name__=="__main__":
    unittest.main()
