#!/usr/bin/env python3
"""Vidéo de référence -> animation Roblox R6 (pont entre le pipeline de suivi R6 et SlashForge).

Chaîne complète :
  1. suivre.py  --video ref.mp4 --det-onnx ... --pose-onnx ... --out-json suivi.json      (pipeline Drive)
  2. caler3d.py --in-json suivi.json --out-json poses3d_r6.json                             (pipeline Drive)
  3. python3 vfx/tools/mocap.py poses3d_r6.json --name MonCoup [--preview] [--nettoyer 0.5]

Sorties (vfx/out/mocap/<nom>/) :
  <nom>.rbxmx      KeyframeSequence R6 (Motor6D.Transform exacts) : Studio > clic droit > Insert from File,
                   puis Animation Editor > Import > Select from Explorer, et publier.
  <nom>.json       l'animation cuite (Transforms par image) ;
  <nom>_preview.gif (option --preview) : rendu Blender du perso R6 qui joue l'animation.
"""
import argparse
import json
import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
VFX = os.path.dirname(HERE)
sys.path.insert(0, VFX)
from slashforge import r6 as R6  # noqa: E402


def smooth(anim: R6.Animation, strength: float) -> R6.Animation:
    """Lissage temporel (slerp vers la moyenne des voisins) : enlève la gigue des détections 2D,
    garde les coups secs (strength 0 = rien, 1 = fort)."""
    if strength <= 0 or len(anim.keys) < 3:
        return anim
    out = []
    for i, k in enumerate(anim.keys):
        a, b = anim.keys[max(0, i - 1)], anim.keys[min(len(anim.keys) - 1, i + 1)]
        tr = {}
        for j, m in k.transforms.items():
            avg = (a.transforms[j] + m * 2 + b.transforms[j]) / 4
            U, _, Vt = np.linalg.svd(avg[:3, :3])
            Rm = U @ Vt
            q = R6._slerp(R6._quat(m[:3, :3]), R6._quat(Rm), strength)
            mm = np.eye(4); mm[:3, :3] = R6._mat(q)
            mm[:3, 3] = m[:3, 3] * (1 - strength) + avg[:3, 3] * strength
            tr[j] = mm
        out.append(R6.Key(k.t, {}, "linear", transforms=tr))
    return R6.Animation(anim.name, out, fps=anim.fps, meta=anim.meta)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("poses3d", help="poses3d_r6.json produit par caler3d.py")
    ap.add_argument("--name", default="Mocap_R6")
    ap.add_argument("--track", default=None, help="track_id à convertir (défaut : la plus longue)")
    ap.add_argument("--nettoyer", type=float, default=0.5, help="lissage 0..1 (défaut 0,5)")
    ap.add_argument("--sans-translation", action="store_true", help="perso sur place (pas de déplacement)")
    ap.add_argument("--fps", type=int, default=30, help="fréquence de cuisson de la KeyframeSequence")
    ap.add_argument("--preview", action="store_true", help="rend un GIF d'aperçu dans Blender")
    ap.add_argument("--out", default=os.path.join(VFX, "out", "mocap"))
    a = ap.parse_args()
    p3 = json.load(open(a.poses3d))
    anim = R6.from_caler3d(p3, track=a.track, name=a.name, keep_translation=not a.sans_translation, fps_out=a.fps)
    anim = smooth(anim, a.nettoyer)
    out = os.path.join(a.out, a.name); os.makedirs(out, exist_ok=True)
    open(os.path.join(out, a.name + ".rbxmx"), "w", encoding="utf-8").write(
        '<roblox version="4">' + R6.keyframe_sequence_item(anim) + "</roblox>")
    aj = R6.animation_to_json(anim, a.fps)
    json.dump(aj, open(os.path.join(out, a.name + ".json"), "w"))
    print(f"[mocap] {len(anim.keys)} poses, {anim.length:.2f} s -> {out}/{a.name}.rbxmx")
    if a.preview:
        r = subprocess.run([sys.executable, os.path.join(VFX, "build.py"), "--anim-json", os.path.join(out, a.name + ".json"),
                            "--out", out, "--quick"], text=True)
        sys.exit(r.returncode)


if __name__ == "__main__":
    main()
