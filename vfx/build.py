#!/usr/bin/env python3
"""SlashForge : de zéro à un Asset Pack VFX Roblox complet, en une commande.

    python3 vfx/build.py                       # tout : textures, rendus, planche, pack Roblox
    python3 vfx/build.py --quick               # rendus basse déf (itérer sur le look en ~1 min)
    python3 vfx/build.py --only hero           # un seul rendu (itération rapide)
    python3 vfx/build.py --assets vfx/assets.json   # branche tes rbxassetid:// dans Config.luau

Étapes :
 1. textures procédurales (numpy) ............ vfx/out/textures/*.png
 2. scène Blender (meshes, matériaux, rendus) . vfx/out/renders/*.png + meshes/*.obj|fbx + .blend
 3. planche de présentation .................. vfx/out/V11_SlashEvolution_sheet.png
 4. pack Roblox .............................. src/VFX/SlashEvolution/Config.luau, vfx/out/*.rbxmx, *.rbxlx
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
sys.path.insert(0, HERE)

from slashforge import roblox as RX  # noqa: E402
from slashforge import sheet as SH  # noqa: E402
from slashforge import textures as T  # noqa: E402
from slashforge import timeline as TL  # noqa: E402

LUAU_DIR = os.path.join(REPO, "src", "VFX", "SlashEvolution")
DEMO_DIR = os.path.join(REPO, "src", "VFX", "Demo")


def find_blender():
    for c in (os.environ.get("BLENDER"), shutil.which("blender"),
              "/opt/blender/blender-4.5.17-linux-x64/blender"):
        if c and os.path.exists(c):
            return c
    sys.exit("Blender introuvable : installe Blender 4.5 LTS ou définis BLENDER=/chemin/vers/blender")


COMBO_STILLS = (0.28, 0.63, 1.05, 1.30, 1.55)   # slash A, slash B, armé, gros slash, follow-through


def shots(quick: bool):
    th = [480, 270] if quick else [640, 360]
    ts = 12 if quick else 24
    hero = dict(res=[960, 540] if quick else [1920, 1080], samples=24 if quick else 96)
    L = lambda n, only, **kw: dict(name=n, camera="hero", t=0.42, only=only, no_character=True,  # noqa: E731
                                   res=th, samples=ts, **kw)
    out = [dict(name="hero", camera="hero", t=0.42, **hero)]
    for k in ("front", "back", "left", "right", "top", "bottom"):
        out.append(dict(name=f"view_{k}", camera=k, t=0.42, res=th, samples=ts, no_floor=(k == "bottom")))
    # séquence = le COMBO animé (perso R6 + 2 petits slashs + gros slash), aux instants clés
    for i, T in enumerate(COMBO_STILLS):
        out.append(dict(name=f"seq_{i + 1}", camera="combo", combo_t=T, res=th, samples=ts))
    out += [L("layer_L1", ["L1_Main"]), L("layer_L2", ["L2_Fire"]), L("layer_L3", ["L3_Fiber"]),
            L("layer_L4", ["L4_Dark"], world=[0.20, 0.17, 0.16], no_floor=True),
            L("layer_L5", ["L5_Smoke"]), L("layer_L6", ["L6_Embers"]), L("layer_all", None)]
    out += [L("sil_main", ["L1_Main"], no_floor=True, no_glare=True),
            L("sil_mid", ["L1_Main", "L2_Fire", "L3_Fiber"], no_floor=True, no_glare=True),
            L("sil_all", None, no_floor=True, no_glare=True)]
    for m in ("Mesh_Main", "Mesh_Flow", "Mesh_Dark"):
        out.append(dict(name=f"mesh_{m}", camera="mesh", t=0.42, no_character=True, no_floor=True,
                        world=[0.45, 0.45, 0.47], transparent=True, mesh_view=dict(mesh=m, kind="clay"),
                        res=[360, 560], samples=ts))
    out.append(dict(name="mesh_wire", camera="mesh", t=0.42, no_character=True, no_floor=True,
                    world=[0.0, 0.0, 0.0], mesh_view=dict(mesh="ALL", kind="wire"), res=[360, 560], samples=ts))
    out.append(dict(name="ingame", camera="ingame", t=0.42, dummy=True, res=[720, 360] if not quick else th, samples=ts))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--preset", default=os.path.join(HERE, "presets", "slash_evolution_v11.json"))
    ap.add_argument("--out", default=os.path.join(HERE, "out"))
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--only", nargs="*", help="noms de rendus à faire (ex. hero view_top)")
    ap.add_argument("--assets", help="JSON {TX_Slash_Strip: 'rbxassetid://123', ...}")
    ap.add_argument("--skip-render", action="store_true", help="réutilise les rendus existants")
    ap.add_argument("--banc", action="store_true",
                    help="rend le banc du pipeline de suivi R6 (combo avec / sans VFX + vérité terrain 37 points)")
    ap.add_argument("--banc-fps", type=int, default=15)
    ap.add_argument("--anim-json", help="aperçu GIF d'une animation R6 cuite (ex. sortie de tools/mocap.py), sans VFX")
    ap.add_argument("--recompose", action="store_true", help="avec --only : refait aussi le pack et la planche")
    ap.add_argument("--no-anim", action="store_true", help="ne pas rendre l'aperçu animé (GIF)")
    ap.add_argument("--fps", type=int, default=24)
    a = ap.parse_args()
    preset = json.load(open(a.preset))
    out = a.out; os.makedirs(out, exist_ok=True)
    t0 = time.time()

    print("[1/4] textures procédurales…", flush=True)
    tex = T.build_all(os.path.join(out, "textures"), seed=preset.get("seed", 11) + 4)
    for k, v in tex.items():
        print(f"      {k:<16} {os.path.relpath(v, REPO)}")

    renders = os.path.join(out, "renders")
    manifest_path = os.path.join(renders, "manifest.json")
    if not a.skip_render:
        print("[2/4] Blender : scène, rendus, export meshes…", flush=True)
        sl = shots(a.quick)
        if a.anim_json:
            from slashforge import r6 as R6
            A = R6.animation_from_json(json.load(open(a.anim_json)))
            n = int(A.length * 24) + 1
            sl = [dict(name=f"anim_{i:03d}", camera="bench", combo_t=i / 24, only=[], res=[480, 270], samples=8)
                  for i in range(n)]
            a.only = [x["name"] for x in sl]; a.no_anim = True; a.recompose = False
        if a.banc:
            from slashforge import r6 as R6
            n = int(R6.slash_combo().length * a.banc_fps) + 1
            sl = [dict(name=f"banc_{mode}_{i:03d}", camera="bench", combo_t=i / a.banc_fps, gt_kp=True,
                       only=None if mode == "vfx" else [], res=[640, 360], samples=10 if not a.quick else 6)
                  for mode in ("vfx", "sansvfx") for i in range(n)]
            a.only = [x["name"] for x in sl]; a.no_anim = True
        anim = []
        if not a.no_anim and not a.only:
            from slashforge import r6 as R6
            n = int(round((R6.slash_combo().length + 0.2) * a.fps)) + 1      # tout le combo + petite fin
            anim = [dict(name=f"anim_{i:03d}", camera="combo", combo_t=i / a.fps,
                         res=[480, 270] if a.quick else [720, 405], samples=8 if a.quick else 14) for i in range(n)]
            sl += anim
        if a.only:
            sl = [s for s in sl if s["name"] in a.only]
        job = dict(preset=a.preset, textures=tex, out=renders, shots=sl, export_meshes=not a.only,
                   anim_json=a.anim_json,
                   save_blend=not a.only and not a.quick, res=[640, 360], samples=24)
        os.makedirs(renders, exist_ok=True)
        jp = os.path.join(renders, "job.json"); json.dump(job, open(jp, "w"), indent=1)
        r = subprocess.run([find_blender(), "-b", "--factory-startup", "-P",
                            os.path.join(HERE, "slashforge", "blender_main.py"), "--", jp],
                           capture_output=True, text=True)
        for line in r.stdout.splitlines():
            if line.startswith("[slashforge]"):
                print("      " + line[13:])
        if r.returncode != 0 or "Traceback" in r.stderr + r.stdout:
            print(r.stdout[-3000:], r.stderr[-3000:]); sys.exit("Échec Blender")
        if a.anim_json:                       # aperçu mocap : GIF direct
            from PIL import Image
            man = json.load(open(manifest_path))
            ims = [Image.open(man["shots"][k]).convert("RGB") for k in sorted(man["shots"]) if k.startswith("anim_")]
            gif = os.path.join(out, os.path.splitext(os.path.basename(a.anim_json))[0] + "_preview.gif")
            ims[0].save(gif, save_all=True, append_images=ims[1:], duration=int(1000 / 24), loop=0)
            print(f"      {gif}"); return
        if a.only and not a.recompose:
            print(f"OK ({time.time() - t0:.0f}s)"); return
    manifest = json.load(open(manifest_path))

    print("[3/4] pack Roblox…", flush=True)
    from slashforge.geometry import expand_arcs  # noqa: E402
    arcs = expand_arcs(preset)
    assets = json.load(open(a.assets)) if a.assets else {}
    cfg = RX.build_config(preset, arcs, manifest.get("meshes", {}), assets)
    RX.write_config_luau(cfg, os.path.join(LUAU_DIR, "Config.luau"))
    name = preset["name"]
    RX.write_rbxmx(name, LUAU_DIR, os.path.join(out, name + ".rbxmx"))
    RX.write_test_place(name, LUAU_DIR, DEMO_DIR, os.path.join(out, name + "_TestPlace.rbxlx"))
    RX.write_animation_rbxmx(os.path.join(out, "V11_SlashCombo_R6.rbxmx"))
    beams = sum(b["segments"] for b in cfg["beams"])
    tris = sum(m.get("tris", 0) for m in manifest.get("meshes", {}).values())
    print(f"      {len(cfg['beams'])} arcs -> {beams} Beams, {len(cfg['emitters'])} émetteurs, meshes {tris} tris")

    print("[4/4] planche de présentation…", flush=True)
    stats = dict(duration=TL.DURATION, tris=tris, draws=len(arcs) + len(cfg["emitters"]) // 2,
                 emitters=len(cfg["emitters"]))
    sheet = SH.compose(manifest["shots"], tex, manifest.get("meshes", {}), stats,
                       "V11 – Slash Evolution", os.path.join(out, name + "_sheet.png"))
    shutil.copy(manifest["shots"]["hero"], os.path.join(out, name + "_hero.png"))
    frames = sorted(k for k in manifest["shots"] if k.startswith("anim_"))
    if frames:
        from PIL import Image
        ims = [Image.open(manifest["shots"][k]).convert("RGB") for k in frames]
        ims += [ims[-1]] * 8                     # petite pause avant de boucler
        gif = os.path.join(out, name + "_anim.gif")
        ims[0].save(gif, save_all=True, append_images=ims[1:], duration=int(1000 / a.fps), loop=0, optimize=True)
        slow = os.path.join(out, name + "_anim_x025.gif")   # ralenti x0.25 pour lire les 5 phases
        ims[0].save(slow, save_all=True, append_images=ims[1:], duration=int(4000 / a.fps), loop=0, optimize=True)
        print(f"      {os.path.relpath(gif, REPO)} ({len(frames)} images à {a.fps} i/s) + ralenti x0.25")
        if shutil.which("ffmpeg"):           # vidéo H.264 lisible partout (téléphone, Discord, navigateur)
            seq = os.path.join(renders, "anim_%03d.png")
            for rate, suffix in ((a.fps, ""), (a.fps / 4, "_ralenti_x025")):
                mp4 = os.path.join(out, f"V11_Combo_R6{suffix}.mp4")
                subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(rate), "-i", seq, "-vf",
                                "scale=1280:-2:flags=lanczos,fps=24,tpad=stop_mode=clone:stop_duration=0.5",
                                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-movflags", "+faststart", mp4],
                               check=False)
                print(f"      {os.path.relpath(mp4, REPO)}")
    print(f"      {os.path.relpath(sheet, REPO)}")
    print(f"Terminé en {time.time() - t0:.0f}s")


if __name__ == "__main__":
    main()
