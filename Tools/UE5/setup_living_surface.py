"""Build just the camera material. No map, school or coral edits."""
from pathlib import Path
import runpy
import unreal

if __name__ == "__main__":
    root=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
    optics=runpy.run_path(str(root/"Tools"/"UE5"/"water_optics.py"))["create"]()
    unreal.log("[BTS589] Wave underside saved to "+optics.get_path_name()+". Wait for shaders and check Material errors before Play.")
