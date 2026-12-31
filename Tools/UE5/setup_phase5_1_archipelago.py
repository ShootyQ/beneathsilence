"""Install the bare 1 km starting archipelago in L_OceanShowcase.
Replaces only tagged generated seabed and habitat markers; no config changes,
coral, cave meshes, or water plugin rebuild. Run outside Play after C++ rebuild.
"""
from pathlib import Path
import math
import sys
import unreal

PROJECT=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
import archipelago_geometry as geo
import seabed_geometry
from setup_phase3_seabed import import_asset, MAP, TAG
from setup_phase3_lighting import create_shelf_material
from natural_sand import make_maps

DEST="/Game/Assets/Archipelago"
TILE_TAG="BeneathArchipelagoTile"
HABITAT_TAG="BeneathReefHabitat"
BACKDROP="DeepSeafloorBackdrop"

def log(s): unreal.log("[Archipelago] "+str(s))

def tags(actor): return [str(t) for t in actor.tags]

def install():
    editor=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world=editor.get_editor_world()
    current=world.get_path_name().split(".")[0] if world else ""
    if current!=MAP:
        raise RuntimeError("Open L_OceanShowcase first, not "+current)
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    old=actors.get_all_level_actors()
    old_terrain=[a for a in old if TAG in tags(a)]
    old_habitats=[a for a in old if HABITAT_TAG in tags(a)]
    backdrop=next((a for a in old if a.get_actor_label()==BACKDROP),None)
    ship_cls=unreal.load_class(None,"/Script/BeneathTheSilence.ResearchShip")
    ship=next((a for a in old if ship_cls and isinstance(a,unreal.Pawn)
               and a.get_class()==ship_cls),None)
    if ship is None:
        raise RuntimeError("No R/V Savvy pawn found in L_OceanShowcase.")
    if backdrop is None:
        raise RuntimeError("DeepSeafloorBackdrop missing. Preserve the existing Phase 1 ocean setup.")
    if not old_terrain:
        raise RuntimeError("No existing generated shelf. Install Phase 3 first.")
    folder=PROJECT/"Saved"/"ArchipelagoBuild"
    manifest=geo.generate(folder)
    sandfolder=PROJECT/"Saved"/"SeabedBuild"
    sandfolder.mkdir(parents=True,exist_ok=True)
    if not all((sandfolder/n).exists() for n in ("shelf_sand_color.png","shelf_sand_normal.png")):
        seabed_geometry.make_sand_maps(sandfolder)
    try:
        make_maps(sandfolder)
        material=create_shelf_material(sandfolder,name="M_Archipelago_NaturalSand",archipelago=True,natural=True)
    except Exception as exc:
        unreal.log_warning("[Archipelago] New material could not be built. Trying existing shelf material: "+str(exc))
        material=old_terrain[0].static_mesh_component.get_material(0)
        if not material:
            raise RuntimeError("No common shelf material available; no actors replaced.")
    # Import and verify all meshes before replacing the existing terrain.
    meshes={}; centers={}
    for t in manifest["tiles"]:
        name=t["name"]
        mesh=import_asset(folder/(name+".glb"),DEST+"/Tiles",unreal.StaticMesh)
        b=mesh.get_bounding_box()
        size=b.max-b.min
        target=sorted(((t["x1"]-t["x0"])*100,(t["y1"]-t["y0"])*100))
        actual=sorted((size.x,size.y))
        if any(abs(a-e)>100 for a,e in zip(actual,target)) or abs(b.min.z-t["zmin"]*100)>150 or abs(b.max.z-t["zmax"]*100)>150:
            raise RuntimeError("Unexpected import bounds for "+name+": "+str(b))
        body=mesh.get_editor_property("body_setup")
        if not body: raise RuntimeError("Missing BodySetup for "+name)
        body.set_editor_property("collision_trace_flag",unreal.CollisionTraceFlag.CTF_USE_COMPLEX_AS_SIMPLE)
        body.set_editor_property("double_sided_geometry",True)
        if not unreal.EditorAssetLibrary.save_loaded_asset(mesh):
            raise RuntimeError("Failed to save "+name)
        meshes[name]=mesh
        centers[t["i"],t["j"]]=((b.min.x+b.max.x)/2,(b.min.y+b.max.y)/2)
    # Detect the actual glTF axis conversion rather than assume a handedness.
    # Verify the importer preserved the anchored coordinates for every tile.
    c=centers[1,1]
    east=tuple((a-b)/25000 for a,b in zip(centers[2,1],c))
    north=tuple((a-b)/25000 for a,b in zip(centers[1,2],c))
    if abs(math.hypot(*east)-1)>.01 or abs(math.hypot(*north)-1)>.01 or abs(sum(a*b for a,b in zip(east,north)))>.01:
        raise RuntimeError("Tile importer recentered or scaled geometry; existing shelf preserved.")
    def xy(x,y):
        dx=(x-geo.ANCHOR[0])*100;dy=(y-geo.ANCHOR[1])*100
        return dx*east[0]+dy*north[0],dx*east[1]+dy*north[1]
    for t in manifest["tiles"]:
        expected=xy((t["x0"]+t["x1"])/2,(t["y0"]+t["y1"])/2)
        actual=centers[t["i"],t["j"]]
        if math.hypot(expected[0]-actual[0],expected[1]-actual[1])>100:
            raise RuntimeError("Tile coordinate mismatch: "+t["name"])
    new=[]
    try:
        for t in manifest["tiles"]:
            a=actors.spawn_actor_from_class(unreal.StaticMeshActor,unreal.Vector(0,0,0),unreal.Rotator(0,0,0))
            if not a: raise RuntimeError("Could not spawn "+t["name"])
            new.append(a)
            a.set_actor_label(("Transition" if t["fringe"] else "Archipelago")+" Tile "+str(t["i"])+"_"+str(t["j"]))
            a.set_editor_property("tags",[TAG,TILE_TAG])
            comp=a.static_mesh_component
            comp.set_static_mesh(meshes[t["name"]])
            comp.set_collision_profile_name("BlockAll")
            comp.set_collision_enabled(unreal.CollisionEnabled.QUERY_ONLY)
            comp.set_material(0,material)
        # The existing Phase 4 system reads these as its shallow habitat centers.
        for i,(x,y) in enumerate(geo.HABITATS):
            wx,wy=xy(x,y)
            a=actors.spawn_actor_from_class(unreal.TargetPoint,unreal.Vector(wx,wy,0),unreal.Rotator(0,0,0))
            if not a: raise RuntimeError("Could not create habitat marker")
            new.append(a)
            a.set_actor_label("Reef Habitat "+str(i+1))
            a.set_editor_property("tags",[HABITAT_TAG])
    except Exception:
        for a in new: actors.destroy_actor(a)
        raise
    # All replacement geometry exists. Move the old optical plane beneath it.
    pos=backdrop.get_actor_location()
    if abs(pos.z+20000)>1 and not backdrop.set_actor_location(unreal.Vector(pos.x,pos.y,-20000),False,False):
        for a in new: actors.destroy_actor(a)
        raise RuntimeError("Could not move optical backdrop; original shelf preserved.")
    # Anchorage is 25m farther east than the first concept image so the 36m
    # vessel's bow has adequate water. Stern launch points directly offshore.
    ship.set_actor_location(unreal.Vector(0,0,ship.get_actor_location().z),False,True)
    yaw=math.degrees(math.atan2(-east[1],-east[0]))
    ship.set_actor_rotation(unreal.Rotator(pitch=0,yaw=yaw,roll=0),True)
    for a in old_terrain+old_habitats:
        actors.destroy_actor(a)
    level=unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)
    if not level.save_current_level(): raise RuntimeError("Save failed; save the current level manually.")
    log("Installed 16 core 250m tiles and 20 transition tiles; "+str(sum(t["triangles"] for t in manifest["tiles"]))+" terrain triangles.")
    log("Three islands, bare reef banks, channels, Blue Hole, eastern -180m drop-off, 12 fish habitat markers. No coral or cave meshes yet.")
    log("Map saved. Play, launch F9, dive. Full streaming is not active yet.")

if __name__=="__main__":
    install()
