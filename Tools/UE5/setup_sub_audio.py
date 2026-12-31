"""Import the submarine diesel engine loop and interior ambience loop into UE5,
enable seamless looping on both SoundWaves, and save them.

Run once outside Play in Unreal Editor:
Tools -> Execute Python Script -> Tools/UE5/setup_sub_audio.py
"""
from pathlib import Path
import unreal

PROJECT = Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
DEST = "/Game/Assets/Audio/Cockpit"

AUDIO_FILES = (
    ("sub_diesel_engine_loop.wav", "sub_diesel_engine_loop"),
    ("sub_interior_ambience_loop.wav", "sub_interior_ambience_loop"),
)


def log(msg):
    unreal.log("[SubAudio] " + str(msg))


def import_looping_wav(src_path, asset_name):
    if not src_path.is_file():
        raise RuntimeError("Missing WAV file: " + str(src_path))
    task = unreal.AssetImportTask()
    task.filename = str(src_path)
    task.destination_path = DEST
    task.destination_name = asset_name
    task.automated = True
    task.replace_existing = True
    task.save = True
    unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks([task])

    asset_path = DEST + "/" + asset_name
    snd = unreal.EditorAssetLibrary.load_asset(asset_path)
    if not snd:
        for p in task.imported_object_paths:
            obj = unreal.EditorAssetLibrary.load_asset(p)
            if isinstance(obj, unreal.SoundBase):
                snd = obj
                break
    if not snd:
        raise RuntimeError("Failed to import SoundWave: " + str(src_path))

    try:
        snd.set_editor_property("looping", True)
    except Exception as exc:
        unreal.log_warning("[SubAudio] Could not set looping on %s: %s" % (asset_name, exc))

    if not unreal.EditorAssetLibrary.save_loaded_asset(snd):
        raise RuntimeError("Failed to save SoundWave: " + asset_path)
    log("Imported & enabled looping on " + snd.get_path_name())
    return snd


def install():
    src_dir = PROJECT / "RawAssets" / "Audio" / "Cockpit"
    for filename, asset_name in AUDIO_FILES:
        import_looping_wav(src_dir / filename, asset_name)
    log("Submarine diesel engine & interior ambience ready! Press Play, launch sub [F9], and press [M] to kill/start motor.")


if __name__ == "__main__":
    install()
