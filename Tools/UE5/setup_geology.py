"""Populate the existing Phase 5.1 archipelago with the Meshy geology kit.

Run once in Unreal Editor outside Play. Only replaces tagged geology actors.
"""
from pathlib import Path
from collections import defaultdict,Counter
import math
import random
import sys
import unreal

PROJECT=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
import archipelago_geometry as geo
import geology_layout as layout
from setup_phase3_seabed import import_asset, MAP

DEST="/Game/Assets/Geology"
TAG="BeneathGeology"
SOLID="BeneathGeologySolid"
TILE="BeneathArchipelagoTile"

def log(msg): unreal.log("[Geology] "+str(msg))
def tags(a): return [str(t) for t in a.tags]

def get_axes(actors):
    # Exact same import basis as Phase 5.1 (including flipped/swapped axes).
    centers={}
    for a in actors:
        if TILE not in tags(a): continue
        label=a.get_actor_label().rsplit(" ",1)[-1]
        try: i,j=map(int,label.split("_"))
        except ValueError: continue
        mesh=a.static_mesh_component.get_editor_property("static_mesh")
        b=mesh.get_bounding_box()
        origin=a.get_actor_location()
        centers[i,j]=((b.min.x+b.max.x)*.5+origin.x,(b.min.y+b.max.y)*.5+origin.y)
    if not all(key in centers for key in ((1,1),(2,1),(1,2))):
        raise RuntimeError("Install Phase 5.1 archipelago before geology.")
    c=centers[1,1]
    e=tuple((b-a)/25000 for a,b in zip(c,centers[2,1]))
    n=tuple((b-a)/25000 for a,b in zip(c,centers[1,2]))
    if abs(math.hypot(*e)-1)>.01 or abs(math.hypot(*n)-1)>.01 or abs(sum(a*b for a,b in zip(e,n)))>.01:
        raise RuntimeError("Unexpected terrain coordinate basis; geology not placed.")
    return e,n

def import_kit():
    source=PROJECT/"RawAssets"/"Models"/"Geology"
    kits=defaultdict(list)
    for filename in sorted(source.glob("*.glb"),key=lambda p:p.name.lower()):
        kind=filename.stem.lower().rsplit("_",1)[0]
        if kind not in layout.BASE:
            unreal.log_warning("[Geology] Unrecognized asset category: "+filename.name)
            continue
        # Each source has its own folder: prevents Meshy material-name clashes.
        mesh=import_asset(filename,DEST+"/"+kind+"/"+filename.stem.lower(),unreal.StaticMesh)
        bounds=mesh.get_bounding_box()
        size=bounds.max-bounds.min
        if min(size.x,size.y,size.z)<=.001 or max(size.x,size.y,size.z)>1e8:
            raise RuntimeError("Invalid dimensions: "+filename.name+" "+str(size))
        solid=kind!="rubble"
        body=mesh.get_editor_property("body_setup")
        if solid:
            if not body: raise RuntimeError("Missing BodySetup: "+filename.name)
            # Do not use a simple convex hull across arch or cave openings.
            body.set_editor_property("collision_trace_flag",unreal.CollisionTraceFlag.CTF_USE_COMPLEX_AS_SIMPLE)
            body.set_editor_property("double_sided_geometry",True)
        if not unreal.EditorAssetLibrary.save_loaded_asset(mesh):
            raise RuntimeError("Could not save imported asset: "+filename.name)
        kits[kind].append((filename.stem,mesh,bounds))
        log("Imported "+filename.name+" size "+str(size))
    if set(kits)!=set(layout.BASE):
        raise RuntimeError("Missing rock families: "+str(set(layout.BASE)-set(kits)))
    return kits

def fit(p,bounds,e,n):
    x,y=p["x"],p["y"]
    dx=(x-geo.ANCHOR[0])*100
    dy=(y-geo.ANCHOR[1])*100
    wx,wy=dx*e[0]+dy*n[0],dx*e[1]+dy*n[1]
    size=bounds.max-bounds.min
    basis=size.z if p["kind"]=="reef_tower" else max(size.x,size.y)
    scale=p["size"]*100/basis
    # Uniform scaling preserves texture and geometry. Fit tall anomalies
    # inside the water column, never let a rock protrude above the surface.
    center_floor=geo.height(x,y)
    scale=min(scale,max(1e-9,(-center_floor-2.0)*100/size.z))
    # Import may align the long horizontal axis with X or Y.
    survey_rad=math.radians(p["yaw"])
    aim=(e[0]*math.cos(survey_rad)+n[0]*math.sin(survey_rad),
         e[1]*math.cos(survey_rad)+n[1]*math.sin(survey_rad))
    yaw=math.degrees(math.atan2(aim[1],aim[0]))-(90 if size.y>size.x else 0)
    angle=math.radians(yaw);co,si=math.cos(angle),math.sin(angle)
    def sample_support(s):
        # Use interior footprint samples, not a spanning box collision hull.
        # On a slope lower the rock until its base is embedded.
        floors=[center_floor]
        for u,v in ((.32,0),(-.32,0),(0,.32),(0,-.32),(.25,.25),(-.25,-.25)):
            lx,ly=u*size.x*s/100,v*size.y*s/100
            ux,uy=co*lx-si*ly,si*lx+co*ly
            sx=x+ux*e[0]+uy*e[1];sy=y+ux*n[0]+uy*n[1]
            floors.append(geo.height(sx,sy))
        floors.sort()
        return floors[1]
    base=sample_support(scale)
    scale=min(scale,max(1e-9,(-base-2.0)*100/size.z))
    base=sample_support(scale)
    if base + size.z*scale/100 > -1.8:
        return None
    # Broad safety margin around protected channels using actual dimensions.
    maxspan=max(size.x,size.y)*scale*.5/100
    if layout.protected(x,y,min(maxspan,18)):
        return None
    # If a very tall mesh was shrunk, retain the material and uniform shape.
    embed=min(.65,max(.12,size.z*scale/100*.045))
    center=bounds.min+(bounds.max-bounds.min)*.5
    ox=(co*center.x-si*center.y)*scale
    oy=(si*center.x+co*center.y)*scale
    return (unreal.Vector(wx-ox,wy-oy,(base-embed)*100-bounds.min.z*scale),
            unreal.Rotator(pitch=0,yaw=yaw,roll=0),scale)

def install():
    world=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem).get_editor_world()
    if not world or world.get_path_name().split(".")[0]!=MAP:
        raise RuntimeError("Open L_OceanShowcase outside Play.")
    actor_sub=unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    old=actor_sub.get_all_level_actors()
    e,n=get_axes(old)
    kits=import_kit()
    plan=layout.generate()
    used=Counter(); per_variant=Counter()
    # Validate all transformations before touching existing generated actors.
    placement=[]
    for p in plan:
        kind=p["kind"]
        choices=kits[kind]
        # Keep a skipped variant at the front of the rotation.
        name,mesh,bounds=choices[used[kind]%len(choices)]
        result=fit(p,bounds,e,n)
        if not result:
            continue
        placement.append((p,name,mesh,result))
        used[kind]+=1
        per_variant[name]+=1
    missing=[name for items in kits.values() for name,_,_ in items if not per_variant[name]]
    # Extremely wide or tall Meshy variants may not fit an authored shallow
    # site. Give each omitted variant an isolated deeper shelf location.
    rng=random.Random(5781)
    for kind,items in kits.items():
        for name,mesh,bounds in items:
            if name not in missing: continue
            for _ in range(160):
                x,y=rng.uniform(770,920),rng.uniform(320,690)
                if layout.protected(x,y,15) or geo.height(x,y)>-20: continue
                if any(math.hypot(x-q["x"],y-q["y"])<.55*(layout.BASE[kind]+q["size"]) for q,_,_,_ in placement): continue
                q=dict(kind=kind,zone="Outer Shelf",x=x,y=y,yaw=rng.uniform(0,360),size=layout.BASE[kind],z=geo.height(x,y))
                result=fit(q,bounds,e,n)
                if result:
                    placement.append((q,name,mesh,result));used[kind]+=1;per_variant[name]+=1
                    break
            else:
                raise RuntimeError("No safe placement for "+name+"; existing formations preserved.")
    new=[]
    try:
        for number,(p,name,mesh,(pos,rot,scale)) in enumerate(placement,1):
            a=actor_sub.spawn_actor_from_class(unreal.StaticMeshActor,pos,rot)
            if not a: raise RuntimeError("Could not spawn "+name)
            new.append(a)
            solid=(p["kind"]!="rubble")
            a.set_actor_label(p["zone"]+" | "+name+" %03d"%number)
            a.set_editor_property("tags",[TAG,SOLID] if solid else [TAG])
            try: a.set_folder_path("Geology/"+p["zone"])
            except Exception: pass  # Optional Outliner organization.
            comp=a.static_mesh_component
            comp.set_static_mesh(mesh)
            a.set_actor_scale3d(unreal.Vector(scale,scale,scale))
            if solid:
                comp.set_collision_profile_name("BlockAll")
                comp.set_collision_enabled(unreal.CollisionEnabled.QUERY_ONLY)
            else:
                comp.set_collision_enabled(unreal.CollisionEnabled.NO_COLLISION)
            # Existing daylight channel shared with the shelf fish. No new
            # lights or fog changes. Distance culling limits small detail.
            try:
                comp.set_lighting_channels(True,False,True)
            except Exception:
                # Some engine builds expose the struct, not the setter.
                try:
                    channels=comp.get_editor_property("lighting_channels")
                    channels.set_editor_property("channel2",True)
                    comp.set_editor_property("lighting_channels",channels)
                except Exception: pass
            cull=5000.0 if not solid else (14000.0 if p["kind"]=="boulder" else 24000.0)
            try: comp.set_editor_property("ld_max_draw_distance",cull)
            except Exception: pass
            if not solid:
                comp.set_editor_property("cast_shadow",False)
            try: comp.set_generate_overlap_events(False)
            except Exception: pass
    except Exception:
        for a in new: actor_sub.destroy_actor(a)
        raise
    for a in old:
        if TAG in tags(a): actor_sub.destroy_actor(a)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Map save failed; save manually.")
    log("Installed %d rocks using %d distinct models."%(len(new),len(per_variant)))
    log("Placement counts: "+str(dict(used)))
    log("Cave/arch openings use the imported triangles, not generated cavities. Inspect them in Play.")

if __name__=="__main__":
    install()
