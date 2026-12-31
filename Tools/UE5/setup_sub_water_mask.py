"""Deprecated: delegates to restore_ocean_surface.py.

UE 5.9's WaterBodyOcean WaterMesh drops surface rendering when its
SingleLayerWater material is switched to BLEND_MASKED. Dry-cabin surface riding
is handled natively in C++ (ASubmarinePawn wave-crest freeboard), so MainOcean
must stay on Epic's original /Water/Materials/Water_Material_Ocean.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import restore_ocean_surface


def install():
    restore_ocean_surface.restore()


if __name__ == "__main__":
    restore_ocean_surface.restore()
