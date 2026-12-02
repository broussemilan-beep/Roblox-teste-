"""Point d'entrée Blender : construit la scène depuis un preset et produit les rendus demandés.

    blender -b -P vfx/slashforge/blender_main.py -- <job.json>

job.json : {"preset": ..., "textures": {...}, "out": dossier, "shots": [...], "res": [w,h],
            "samples": n, "export_meshes": bool, "save_blend": bool}
Chaque shot : {"name", "camera", "t", "only": [couches] | null, "no_character", "no_floor", "dummy",
               "world": [r,g,b], "mesh_view": {"mesh", "kind"}, "res": [w,h], "samples"}
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import bpy  # noqa: E402

from slashforge import blender_scene as B  # noqa: E402


def main():
    job = json.load(open(sys.argv[sys.argv.index("--") + 1]))
    preset = json.load(open(job["preset"]))
    out = job["out"]; os.makedirs(out, exist_ok=True)
    B.reset_scene()
    B.build_stage(preset["stage"])
    avatar = B.build_character({**preset["stage"], "seed": preset.get("seed", 1)})
    vfx = B.SlashVFX(preset, job["textures"]).build()
    w, h = job.get("res", [1280, 720])
    B.setup_render(preset["render"], w, h, job.get("samples", 48))
    mp = os.path.join(out, "manifest.json")      # rendu partiel (--only) : on complète l'existant
    manifest = json.load(open(mp)) if os.path.exists(mp) else {"shots": {}, "meshes": {}}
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
        vfx.set_time(shot.get("t", 0.42), shot.get("only"))
        vfx.face_camera(cam)
        no_char = shot.get("no_character", False)
        for o in bpy.data.collections["Character"].objects:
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
            for o, _, _ in getattr(vfx, "lights", []):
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
    json.dump(manifest, open(os.path.join(out, "manifest.json"), "w"), indent=2)


if __name__ == "__main__":
    main()
