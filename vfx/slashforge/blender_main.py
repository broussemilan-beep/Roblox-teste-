"""Point d'entrée Blender : construit la scène depuis un preset et produit les rendus demandés.

    blender -b -P vfx/slashforge/blender_main.py -- <job.json>

job.json : {"preset": ..., "textures": {...}, "out": dossier, "shots": [...], "res": [w,h],
            "samples": n, "export_meshes": bool, "save_blend": bool}
Chaque shot : {"name", "camera", "t", "only": [couches] | null, "no_character", "no_floor", "dummy",
               "world": [r,g,b], "mesh_view": {"mesh", "kind"}, "res": [w,h], "samples",
               "combo_t": temps GLOBAL du combo (perso animé + 2 petits slashs + gros slash)}
Sans combo_t : « t » est le temps local du gros slash, le perso prend la pose correspondante du combo.
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import bpy  # noqa: E402

from slashforge import blender_scene as B  # noqa: E402
from slashforge import r6 as R6  # noqa: E402


def main():
    job = json.load(open(sys.argv[sys.argv.index("--") + 1]))
    preset = json.load(open(job["preset"]))
    out = job["out"]; os.makedirs(out, exist_ok=True)
    B.reset_scene()
    B.build_stage(preset["stage"])
    rig = B.build_r6({**preset["stage"], "seed": preset.get("seed", 1)})
    anim = R6.slash_combo()
    if job.get("anim_json"):                 # aperçu d'une animation quelconque (mocap) au lieu du combo
        anim = R6.animation_from_json(json.load(open(job["anim_json"])))
    variants = R6.resolve_variants(preset, anim)   # VFX calées sur la trajectoire réelle du sabre
    vfx = B.SlashVFX(preset, job["textures"], variants.get("Big"), "Big").build()
    instances = {"Big": vfx}
    for name in variants:
        if name != "Big":
            instances[name] = B.SlashVFX(preset, job["textures"], variants[name], name).build()
    starts = {}
    for (mt, mname) in anim.markers():
        for m, var, _ in R6.COMBO_VFX:
            if m == mname and var in instances:
                instances[var].start = mt; starts[var] = mt
    w, h = job.get("res", [1280, 720])
    B.setup_render(preset["render"], w, h, job.get("samples", 48))
    mp = os.path.join(out, "manifest.json")      # rendu partiel (--only) : on complète l'existant
    manifest = json.load(open(mp)) if os.path.exists(mp) else {"shots": {}, "meshes": {}}
    if any(sh["name"].startswith("anim_") for sh in job.get("shots", [])):   # nouvelle anim : oublie l'ancienne
        manifest["shots"] = {k: v for k, v in manifest["shots"].items() if not k.startswith("anim_")}
    floor = bpy.data.objects["Floor"]
    dummy = B.build_dummy()
    previews = B.mesh_preview_objects(vfx)
    bg = bpy.context.scene.world.node_tree.nodes["Background"]
    bg_default = tuple(bg.inputs["Color"].default_value)
    for shot in job.get("shots", []):
        t0 = time.time()
        sc = bpy.context.scene
        sc.render.resolution_x, sc.render.resolution_y = shot.get("res", [w, h])
        sc.cycles.samples = shot.get("samples", job.get("samples", 48))
        cam_cfg = preset["cameras"][shot["camera"]]
        cam = B.camera("Cam", cam_cfg["loc"], cam_cfg["target"], cam_cfg.get("lens", 35))
        B.set_impact(False)
        if "combo_t" in shot:                       # animation : tout le combo au temps global T
            T = shot["combo_t"]
            # IMPACT FRAMES : 2 images N/B inversées au gros coup, 1 image aux petits (si l'animation en a)
            for (kt, kname) in [(k.t, k.marker) for k in anim.keys if k.marker]:
                n_fr = 2 if kname == "BigSlash" else 1
                if shot.get("impact_frames", True) and kt <= T < kt + n_fr / 24 - 1e-6:
                    B.set_impact(True)
            for inst in instances.values():
                inst.set_combo_time(T, shot.get("only"))
        else:                                       # plans fixes : gros slash seul, pose assortie
            T = vfx.start + shot.get("t", 0.42) / vfx.speed
            vfx.set_time(shot.get("t", 0.42), shot.get("only"))
            for n, inst in instances.items():
                if n != "Big":
                    inst.set_time(-10.0)
        B.pose_r6(rig, anim.sample(T))
        if shot.get("gt_kp"):     # vérité terrain 2D des 37 points (banc du pipeline de suivi R6)
            from bpy_extras.object_utils import world_to_camera_view
            kw = R6.keypoints_world(R6.fk(anim.sample(T), R6.cf(0, 3, 0)))
            rw, rh = shot.get("res", [w, h])
            uv = []
            for p in kw:
                c = world_to_camera_view(sc, cam, B.r2b(p))
                uv.append([round(c.x * rw, 3), round((1 - c.y) * rh, 3), round(c.z, 3)])
            manifest.setdefault("keypoints", {})[shot["name"]] = {"T": T, "W": rw, "H": rh, "uvz": uv}
        for inst in instances.values():
            inst.face_camera(cam)
        no_char = shot.get("no_character", False)
        for o in bpy.data.collections["Character"].objects:  # (perso + accessoires)
            o.hide_render = no_char
        floor.hide_render = shot.get("no_floor", False)
        for o in dummy.objects:
            o.hide_render = not shot.get("dummy", False)
        bg.inputs["Color"].default_value = (*shot.get("world", bg_default[:3]), 1)
        mesh_view = shot.get("mesh_view")   # {"mesh": "Mesh_Main" | "ALL", "kind": "clay" | "wire"}
        for (name, kind), objs in previews.items():
            show = bool(mesh_view) and kind == mesh_view["kind"] and mesh_view["mesh"] in (name, "ALL")
            for o in objs:
                o.hide_render = not show
        if mesh_view:
            for items in vfx.layers.values():
                for o, _, _ in items:
                    o.hide_render = True
            for inst in instances.values():
                for items in inst.layers.values():
                    for o, _, _ in items:
                        o.hide_render = True
                for o, _, _ in getattr(inst, "lights", []):
                    o.hide_render = True
        sc.use_nodes = not shot.get("no_glare", False)          # silhouettes : pas de bloom
        sc.render.film_transparent = shot.get("transparent", False)
        path = B.render_to(os.path.join(out, shot["name"] + ".png"))
        sc.use_nodes = True; sc.render.film_transparent = False
        manifest["shots"][shot["name"]] = path
        print(f"[slashforge] {shot['name']} rendu en {time.time() - t0:.1f}s", flush=True)
    if job.get("export_meshes"):
        vfx.set_time(0.42)
        for items in vfx.layers.values():
            for o, _, base in items:
                o.scale = base
        manifest["meshes"] = B.export_meshes(vfx, os.path.join(out, "meshes"))
    if job.get("save_blend"):
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, preset["name"] + ".blend"))
    manifest["combo"] = {"length": anim.length, "markers": anim.markers(), "starts": starts}
    json.dump(manifest, open(os.path.join(out, "manifest.json"), "w"), indent=2)


if __name__ == "__main__":
    main()
