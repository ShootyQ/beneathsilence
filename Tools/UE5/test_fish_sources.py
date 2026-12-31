"""Validate actual repo GLBs without Unreal."""
import tempfile
from pathlib import Path
from fish_sources import NAMES, read_glb, color_source

def test():
    raw=Path(__file__).resolve().parents[2]/"RawAssets"/"Models"/"Fish"
    with tempfile.TemporaryDirectory() as tmp:
        for i,name in enumerate(NAMES):
            p=raw/(name+".glb")
            doc,_=read_glb(p)
            assert not doc.get("animations"),name
            file=color_source(p,tmp)
            assert bool(file)==(i<6),name
            if file:
                assert file.stat().st_size>1000
            else:
                assert "COLOR_0" in doc["meshes"][0]["primitives"][0]["attributes"]
    print("Verified 6 original embedded fish PNGs and 2 vertex-color fish.")

if __name__=="__main__":
    test()
