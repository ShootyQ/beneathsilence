"""Offline checks for the authored layout; no Unreal installation required."""
import math
from collections import Counter
from geology_layout import generate, BASE, protected
from archipelago_geometry import height

def test():
    plan=generate()
    assert plan==generate(), "layout must be deterministic"
    counts=Counter(p["kind"] for p in plan)
    assert 150<=len(plan)<=250, len(plan)
    assert set(counts)==set(BASE)
    assert all(n>=3 for n in counts.values()), counts
    for p in plan:
        assert -180<=height(p["x"],p["y"])<=-4
        assert not protected(p["x"],p["y"],min(p["size"]*.43,12)),p
        assert math.isfinite(p["yaw"]) and p["size"]>0
    caves=Counter(p["kind"] for p in plan if "Caverns" in p["zone"])
    assert caves["caveentrance"]>=3 and caves["caveinterior"]>=3
    assert any(p["kind"]=="arch" and math.hypot(p["x"]-505,p["y"]-500)<75 for p in plan)
    print("Geology layout verified:", len(plan),dict(counts))

if __name__=="__main__":
    test()
