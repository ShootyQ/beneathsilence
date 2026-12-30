"""Offline checks for the deterministic shelf generator; no Unreal install required."""
import json
import math
import struct
import tempfile
import unittest
from pathlib import Path
from seabed_geometry import BANKS, SIZE, STEP, generate, height

class SeabedTests(unittest.TestCase):
    def test_depths_and_edges(self):
        half=SIZE/2
        for v in range(-250,251,5):
            for x,y in ((v,half),(v,-half),(half,v),(-half,v)):
                self.assertAlmostEqual(height(x,y),-119.98,places=5)
        for x,y in ((23,0),(-23,0),(0,23),(0,-23),(0,0)):
            self.assertTrue(-30 < height(x,y) < -12)
        for x,y,*_ in BANKS:
            self.assertTrue(-16 < height(x,y) < -5)
        for x in range(-250,251,5):
            for y in range(-250,251,5):
                self.assertTrue(math.isfinite(height(x,y)))
                self.assertTrue(-120 <= height(x,y) <= -5)

    def test_glb_structure(self):
        with tempfile.TemporaryDirectory() as temp:
            p=generate(temp)
            b=p.read_bytes()
            magic,version,length=struct.unpack_from("<4sII",b)
            self.assertEqual((magic,version,length),(b"glTF",2,len(b)))
            json_size,kind=struct.unpack_from("<I4s",b,12)
            self.assertEqual(kind,b"JSON")
            doc=json.loads(b[20:20+json_size])
            n=SIZE//STEP+1
            self.assertEqual(doc["accessors"][0]["count"],n*n)
            self.assertEqual(doc["accessors"][3]["count"],6*(n-1)**2)
            self.assertEqual(len(doc["images"]),2)
            self.assertEqual(doc["accessors"][0]["min"][0],-250)
            self.assertEqual(doc["accessors"][0]["max"][2],250)
            self.assertEqual(len(doc["meshes"]),1)
            for name in ("shelf_sand_color.png","shelf_sand_normal.png"):
                self.assertEqual((Path(temp)/name).read_bytes()[:8],b"\x89PNG\r\n\x1a\n")
            # Verify first triangle's winding points upwards in glTF Y-up.
            bin_offset=20+json_size+8
            view=doc["bufferViews"][0]
            start=bin_offset+view["byteOffset"]
            a=struct.unpack_from("<3f",b,start)
            c=struct.unpack_from("<3f",b,start+12*n)
            d=struct.unpack_from("<3f",b,start+12)
            cross_y=(c[2]-a[2])*(d[0]-a[0])-(c[0]-a[0])*(d[2]-a[2])
            self.assertGreater(cross_y,0)

if __name__=="__main__":
    unittest.main()
