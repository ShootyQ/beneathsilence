# Beneath the Silence — Unreal Engine 5.9 Setup Guide

Branch: **`main-unrealengine`** (Godot 4.7.2 version remains untouched on `main`).

## 1. Clone into `C:\GameDev\BeneathGameUnreal`
Open Command Prompt (`cmd.exe`) on Windows and run:

```bat
git clone -b main-unrealengine https://github.com/ShootyQ/beneathsilence.git C:\GameDev\BeneathGameUnreal
```

For future updates:
```bat
git -C C:\GameDev\BeneathGameUnreal pull origin main-unrealengine
```

## 2. First-Time C++ Build & Open (UE 5.9)
> **16 GB RAM Tip:** Before compiling or running UE 5.9 for the first time, close heavy Chrome/Edge tabs so Unreal Build Tool and shader compilation have plenty of free RAM.

1. Make sure **Visual Studio 2022 (17.14+) or Visual Studio 2026** is installed with the **Game development with C++** workload and Windows 11 SDK.
2. Double-click `C:\GameDev\BeneathGameUnreal\BeneathTheSilence.uproject`.
3. When prompted *"Missing BeneathTheSilence Modules — Would you like to rebuild them now?"*, click **Yes**.
   - *(Alternatively, right-click `BeneathTheSilence.uproject` -> **Generate Visual Studio project files**, open the `.sln` / `.slnx`, and build **Development Editor | Win64**.)*

## 3. One-Command Phase 1 Ocean & Ship Setup
Once Unreal Editor 5.9 finishes opening, run the automated builder either way:

- **Easiest (Menu):** Click **Tools -> Execute Python Script...** and pick `C:\GameDev\BeneathGameUnreal\Tools\UE5\setup_phase1_ocean.py`.
- **Or Output Log:** Open **Window -> Output Log**, leave the bottom-left dropdown on **`Cmd`**, and paste:
  ```bat
  py "C:\GameDev\BeneathGameUnreal\Tools\UE5\setup_phase1_ocean.py"
  ```

This automatically imports R/V Savvy (`the_savvy_research.glb`) with Nanite, imports the diesel loop audio, creates `/Game/Maps/L_OceanShowcase` with **UE 5.9 `WaterBodyOcean` + Lumen + Volumetric Clouds + SkyAtmosphere + Volumetric Sea Haze**, and places R/V Savvy floating on live waves.

4. Press **Alt + P** (Play) to pilot R/V Savvy!

## 4. Phase 1 Controls
| Input | Action |
| :--- | :--- |
| **`W` / `S`** (or Up/Down) | Throttle Ahead / Astern (up to ~16 knots) |
| **`A` / `D`** (or Left/Right) | Rudder Port / Starboard (with turn heel) |
| **`Space`** | All Stop |
| **Hold Right Mouse + Move** | 360° Smooth Orbit Camera |
| **Mouse Wheel** | Zoom (`18 m` close-up to `115 m` wide ocean vista) |
| **`T`** | Cycle Time-of-Day / Weather (Morning, Noon, Sunset, Storm Fog, Moonlit Night + ship nav/deck lights) |
| **`H`** | Toggle Telemetry HUD |

## 5. Quick Tuning Notes
- If R/V Savvy's bow faces backwards or sits slightly high/low on your UE 5.9 glTF import, select **`RV_Savvy`** in the Outliner and adjust **`Mesh Yaw Offset Deg`** (`0` / `90` / `180` / `-90`) and **`Waterline Offset Cm`** right in the Details panel — it updates live in the viewport!
- When you're ready for Phases 2–4 (coral reefs, fish schools, Cockpit 07 v2), run `py Tools/UE5/import_all_raw_assets.py` to batch-import the rest of `RawAssets/`.
