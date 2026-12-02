#!/usr/bin/env python3
"""Banc « Blender » du pipeline de suivi R6 (Drive : gemini_r6) + aller-retour mocap.

Les rendus Blender du combo ont une vérité terrain EXACTE (pose connue -> 37 points projetés par la
vraie caméra). On y mesure les modèles ONNX du pipeline, AVEC et SANS VFX, puis on boucle :

  rendu -> suivre.py (détection + pose 2D) -> caler3d.py (3D) -> r6.from_caler3d -> KeyframeSequence

Usage (après `python3 vfx/build.py --banc`) :
  python -I vfx/tools/banc_blender.py --drive-dir <dossier avec suivre.py, caler3d.py, models_onnx/>
     [--det r6_det_int8.onnx --pose r6_pose_int8.onnx] [--out vfx/out/banc]
Dépendances : numpy, opencv(-headless), onnxruntime, scipy (pour caler3d).
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import math
import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from slashforge import r6 as R6  # noqa: E402


def load_module(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def gt_box(uv, W, H, margin=0.08):
    x0, y0 = uv[:, 0].min(), uv[:, 1].min()
    x1, y1 = uv[:, 0].max(), uv[:, 1].max()
    mx, my = (x1 - x0) * margin, (y1 - y0) * margin
    return np.array([max(0, x0 - mx), max(0, y0 - my), min(W - 1, x1 + mx), min(H - 1, y1 + my)])


def iou(a, b):
    ix = max(0.0, min(a[2], b[2]) - max(a[0], b[0])); iy = max(0.0, min(a[3], b[3]) - max(a[1], b[1]))
    inter = ix * iy
    ua = (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter
    return inter / max(ua, 1e-9)


def pck(pred, gt, box, thr):
    diag = math.hypot(box[2] - box[0], box[3] - box[1])
    d = np.linalg.norm(pred - gt, axis=1)
    return float(np.mean(d <= thr * diag))


def geodesic(R1, R2):
    return math.degrees(math.acos(float(np.clip((np.trace(R1.T @ R2) - 1) / 2, -1, 1))))


def joint_errors(poses3d, gt_T, track="1"):
    """Erreur géodésique (°) par rotule, repère Torso : caler3d vs vérité terrain du combo."""
    anim = R6.slash_combo()
    errs = {j: [] for j in R6.CALER_JOINTS}
    frames = poses3d["tracks"].get(track) or next(iter(poses3d["tracks"].values()))
    for f in frames["frames"]:
        tr = anim.sample(gt_T[f["frame"]])
        for j in R6.CALER_JOINTS:
            Rc0 = R6.JOINTS[j][2][:3, :3]
            E_gt = Rc0 @ tr[j][:3, :3] @ Rc0.T                     # Transform -> rotation repère Torso
            E_pr = R6.caler_joint_matrix(j, f["joint_angles_rad"][j])
            errs[j].append(geodesic(E_gt, E_pr))
    allv = [e for v in errs.values() for e in v]
    return {"median_deg": round(float(np.median(allv)), 2), "p90_deg": round(float(np.percentile(allv, 90)), 2),
            "par_rotule_median": {j: round(float(np.median(v)), 2) for j, v in errs.items()}}


def run_caler3d(caler, in_json, out_json, py):
    r = subprocess.run([py, "-I", caler, "--in-json", in_json, "--out-json", out_json], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(r.stdout[-2000:] + r.stderr[-2000:])
    return json.load(open(out_json))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--drive-dir", required=True)
    ap.add_argument("--det", default="models_onnx/r6_det_int8.onnx")
    ap.add_argument("--pose", default="models_onnx/r6_pose_int8.onnx")
    ap.add_argument("--renders", default=os.path.join(os.path.dirname(HERE), "out", "renders"))
    ap.add_argument("--out", default=os.path.join(os.path.dirname(HERE), "out", "banc"))
    ap.add_argument("--fps", type=float, default=15.0)
    a = ap.parse_args()
    import cv2
    os.makedirs(a.out, exist_ok=True)
    suivre = load_module(os.path.join(a.drive_dir, "suivre.py"), "suivre_r6")
    pipe = suivre.R6ONNXPipeline(os.path.join(a.drive_dir, a.det), os.path.join(a.drive_dir, a.pose), threads=4)
    man = json.load(open(os.path.join(a.renders, "manifest.json")))
    kp = {k: v for k, v in man.get("keypoints", {}).items() if k.startswith("banc_")}
    assert kp, "Pas de vérité terrain : lance d'abord `python3 vfx/build.py --banc`"
    report = {"modeles": {"det": a.det, "pose": a.pose}, "modes": {}}
    for mode in ("sansvfx", "vfx"):
        names = sorted(k for k in kp if k.startswith(f"banc_{mode}_"))
        stats = {"det_rappel_iou50": [], "pck05_chaine": [], "pck10_chaine": [], "pck05_oracle": [],
                 "pck10_oracle": [], "fp_par_image": []}
        suivi = {"width": None, "height": None, "fps": a.fps, "frames": []}
        gt_suivi = {"width": None, "height": None, "fps": a.fps, "frames": []}
        gt_T = {}
        for i, n in enumerate(names):
            g = kp[n]; W, H = g["W"], g["H"]
            uv = np.array(g["uvz"])[:, :2]
            box = gt_box(uv, W, H)
            img = cv2.imread(os.path.join(a.renders, n + ".png"))
            boxes, scores = pipe.detect(img)
            ious = [iou(b, box) for b in boxes]
            hit = int(np.argmax(ious)) if len(ious) else -1
            ok = hit >= 0 and ious[hit] >= 0.5
            stats["det_rappel_iou50"].append(float(ok))
            stats["fp_par_image"].append(float(sum(1 for v in ious if v < 0.5)))
            if len(boxes):
                k, v = pipe.estimate_poses(img, boxes[[hit]])
                stats["pck05_chaine"].append(pck(k[0], uv, box, 0.05) if ok else 0.0)
                stats["pck10_chaine"].append(pck(k[0], uv, box, 0.10) if ok else 0.0)
                person = {"track_id": 1, "keypoints": k[0].tolist(), "visibility": v[0].tolist()}
            else:
                stats["pck05_chaine"].append(0.0); stats["pck10_chaine"].append(0.0); person = None
            ko, _ = pipe.estimate_poses(img, box[None].astype(np.float32))     # oracle : la vraie boîte
            stats["pck05_oracle"].append(pck(ko[0], uv, box, 0.05))
            stats["pck10_oracle"].append(pck(ko[0], uv, box, 0.10))
            suivi["width"], suivi["height"] = W, H; gt_suivi["width"], gt_suivi["height"] = W, H
            suivi["frames"].append({"frame": i, "persons": [person] if person else []})
            gt_suivi["frames"].append({"frame": i, "persons": [{"track_id": 1, "keypoints": uv.tolist(),
                                                               "visibility": [1.0] * len(uv)}]})
            gt_T[i] = g["T"]
        res = {k: round(float(np.mean(v)) * (1 if k == "fp_par_image" else 100), 2) for k, v in stats.items()}
        res["images"] = len(names)
        # --- 3D : caler3d sur la chaîne réelle, et en contrôle sur la 2D exacte ---
        caler = os.path.join(a.drive_dir, "caler3d.py")
        for tag, payload in (("chaine", suivi), ("controle_2d_exacte", gt_suivi)):
            pj = os.path.join(a.out, f"suivi_{mode}_{tag}.json"); json.dump(payload, open(pj, "w"))
            try:
                p3 = run_caler3d(caler, pj, os.path.join(a.out, f"poses3d_{mode}_{tag}.json"), sys.executable)
                res[f"3d_{tag}"] = joint_errors(p3, gt_T)
                anim = R6.from_caler3d(p3, name=f"Mocap_{mode}_{tag}")
                xml = R6.keyframe_sequence_item(anim)
                open(os.path.join(a.out, f"mocap_{mode}_{tag}.rbxmx"), "w").write(
                    '<roblox version="4">' + xml + "</roblox>")
            except Exception as e:  # noqa: BLE001
                res[f"3d_{tag}"] = {"erreur": str(e)[:300]}
        report["modes"][mode] = res
        print(mode, json.dumps(res, ensure_ascii=False))
    json.dump(report, open(os.path.join(a.out, "banc_blender.json"), "w"), indent=2, ensure_ascii=False)
    write_md(report, os.path.join(a.out, "banc_blender.md"))


def write_md(rep, path):
    m = rep["modes"]
    L = ["# Banc Blender — pipeline de suivi R6 sur le combo V11", "",
         f"Modèles : `{rep['modeles']['det']}`, `{rep['modeles']['pose']}`. Vérité terrain exacte (pose connue).", "",
         "| Mesure | Sans VFX | Avec VFX |", "|---|---|---|"]
    rows = [("Images", "images"), ("Rappel détecteur (IoU ≥ 0,5) %", "det_rappel_iou50"),
            ("Faux positifs / image", "fp_par_image"), ("PCK@0,10 chaîne %", "pck10_chaine"),
            ("PCK@0,05 chaîne %", "pck05_chaine"), ("PCK@0,10 oracle (vraie boîte) %", "pck10_oracle"),
            ("PCK@0,05 oracle %", "pck05_oracle")]
    for lab, k in rows:
        L.append(f"| {lab} | {m['sansvfx'].get(k)} | {m['vfx'].get(k)} |")
    for tag, lab in (("chaine", "3D (caler3d) depuis la chaîne"), ("controle_2d_exacte", "3D depuis la 2D exacte (contrôle)")):
        a_, b_ = m["sansvfx"].get(f"3d_{tag}", {}), m["vfx"].get(f"3d_{tag}", {})
        L.append(f"| {lab} : erreur médiane ° | {a_.get('median_deg', a_.get('erreur'))} | {b_.get('median_deg', b_.get('erreur'))} |")
        L.append(f"| {lab} : p90 ° | {a_.get('p90_deg')} | {b_.get('p90_deg')} |")
    L += ["", "PCK normalisé par la diagonale de la vraie boîte. « Oracle » = pose estimée dans la vraie boîte "
          "(isole le modèle de pose du détecteur). Erreur 3D = angle géodésique par rotule, repère du Torso."]
    open(path, "w", encoding="utf-8").write("\n".join(L) + "\n")


if __name__ == "__main__":
    main()
