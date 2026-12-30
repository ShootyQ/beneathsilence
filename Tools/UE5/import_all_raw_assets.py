"""
Beneath the Silence — Batch Import Remaining Raw Assets (Phases 2-4)
====================================================================
Run inside Unreal Engine 5.9 Editor whenever you want all fish, reef coral,
cockpit v2, seafloor textures, and cockpit SFX imported into /Game/Assets:
    py Tools/UE5/import_all_raw_assets.py

Note: On 16 GB RAM machines, keep heavy browser tabs closed while batch-importing
all 25+ GLB models so shader compilation stays smooth.
"""

import os
import unreal


PROJECT_DIR = unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir())

IMPORT_GROUPS = [
    ("RawAssets/Models/Fish", "/Game/Assets/Fish", (".glb",)),
    ("RawAssets/Models/Reef", "/Game/Assets/Reef", (".glb",)),
    ("RawAssets/Models/Cockpit/cockpit_v2", "/Game/Assets/CockpitV2", (".glb",)),
    ("RawAssets/Textures/Seafloor", "/Game/Assets/Textures/Seafloor", (".png",)),
    ("RawAssets/Textures/CockpitV2", "/Game/Assets/Textures/CockpitV2", (".png",)),
    ("RawAssets/Audio/Cockpit", "/Game/Assets/Audio/Cockpit", (".wav",)),
]


def run_batch_import():
    asset_tools = unreal.AssetToolsHelpers.get_asset_tools()
    total = 0

    for rel_dir, dest_path, exts in IMPORT_GROUPS:
        abs_dir = os.path.normpath(os.path.join(PROJECT_DIR, rel_dir))
        if not os.path.isdir(abs_dir):
            continue

        tasks = []
        for fname in sorted(os.listdir(abs_dir)):
            if not fname.lower().endswith(exts):
                continue
            task = unreal.AssetImportTask()
            task.filename = os.path.join(abs_dir, fname)
            task.destination_path = dest_path
            task.automated = True
            task.replace_existing = True
            task.save = True
            tasks.append(task)

        if tasks:
            unreal.log(f"[BeneathBatchImport] Importing {len(tasks)} file(s) from {rel_dir} -> {dest_path}...")
            asset_tools.import_asset_tasks(tasks)
            total += len(tasks)

    unreal.log(f"[BeneathBatchImport] Finished importing {total} raw asset(s) into /Game/Assets.")


if __name__ == "__main__":
    run_batch_import()
