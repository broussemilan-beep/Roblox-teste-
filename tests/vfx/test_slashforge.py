#!/usr/bin/env python3
"""Tests SlashForge hors Blender : python3 tests/vfx/test_slashforge.py (code 1 si échec)."""
import json
import math
import os
import sys
import tempfile
import xml.etree.ElementTree as ET

import numpy as np

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(REPO, "vfx"))

from slashforge import geometry as G  # noqa: E402
from slashforge import noise as N  # noqa: E402
from slashforge import roblox as RX  # noqa: E402
from slashforge import textures as T  # noqa: E402
from slashforge import timeline as TL  # noqa: E402

PRESET = json.load(open(os.path.join(REPO, "vfx", "presets", "slash_evolution_v11.json")))
ok = ko = 0


def check(name, cond, detail=""):
    global ok, ko
    if cond:
        ok += 1
    else:
        ko += 1
        print(f"ÉCHEC {name} {detail}")


# --- bruit : tuilable (la colonne 0 prolonge la dernière) ---
n = N.fbm(64, 256, 4, 8, 3)
check("fbm dans [0,1]", n.min() >= 0 and n.max() <= 1)
check("fbm tuilable en U", np.abs(n[:, 0] - n[:, -1]).mean() < 0.05, np.abs(n[:, 0] - n[:, -1]).mean())

# --- textures : contraintes Roblox (puissance de 2, ≤ 1024, RGBA) ---
with tempfile.TemporaryDirectory() as d:
    from PIL import Image
    paths = T.build_all(d)
    for k, p in paths.items():
        im = Image.open(p)
        w, h = im.size
        check(f"{k} RGBA", im.mode == "RGBA")
        check(f"{k} ≤1024", w <= 1024 and h <= 1024, im.size)
        check(f"{k} puissance de 2", w & (w - 1) == 0 and h & (h - 1) == 0, im.size)
        a = np.asarray(im)[..., 3]
        check(f"{k} ni vide ni plein", 0.01 < (a > 10).mean() < 0.95, (a > 10).mean())
    strip = np.asarray(Image.open(paths["TX_Slash_Strip"])).astype(float)
    seam = np.abs(strip[:, 0, 3] - strip[:, -1, 3]).mean()
    check("TX_Slash_Strip raccord en U", seam < 40, seam)
    fb = np.asarray(Image.open(paths["TX_Fire_Main"]))[..., 3]
    cells = [fb[r * 256:(r + 1) * 256, c * 256:(c + 1) * 256].mean() for r in range(4) for c in range(4)]
    check("flipbook feu : naît puis se consume", cells[0] < max(cells) and cells[-1] < max(cells))

# --- géométrie ---
p = G.ArcParams(segments=10, rings=3)
v, f, uv = G.arc_ribbon(p)
check("ribbon nb sommets", len(v) == 11 * 4)
check("ribbon nb quads", len(f) == 30 and G.tri_count(p) == 60)
check("UV v dans [0,1]", uv[:, 1].min() == 0 and uv[:, 1].max() == 1)
check("UV u = u_tiles au bout", math.isclose(uv[:, 0].max(), p.u_tiles))
check("pointe fine (largeur 0)", G.width_profile(np.array(1.0), p) < 1e-9)
check("attaque fine (largeur 0)", G.width_profile(np.array(0.0), p) < 1e-9)
arcs = G.expand_arcs(PRESET)
check("bundles dépliés", len(arcs) > len(PRESET["arcs"]))
check("expand déterministe", G.expand_arcs(PRESET) == arcs)
tris = sum(G.tri_count(G.ArcParams(**a["params"])) for a in arcs)
check("budget < 20k tris (limite mesh Roblox)", tris < 20000, tris)

# --- timeline ---
check("5 phases contiguës", all(TL.PHASES[i][2] == TL.PHASES[i + 1][1] for i in range(4)))
check("durée = fin dernière phase", TL.PHASES[-1][2] == TL.DURATION)
for layer in TL.LAYERS:
    prev = -1
    for t in np.linspace(0, TL.DURATION, 60):
        st = TL.layer_state(layer, t)
        check(f"{layer} reveal monotone", st["reveal"] >= prev - 1e-9); prev = st["reveal"]
        check(f"{layer} bornes", 0 <= st["reveal"] <= 1 and 0 <= st["erode"] <= 1 and st["glow"] >= 0)
    check(f"{layer} invisible à t=0 sauf fumée", TL.layer_state(layer, 0)["reveal"] == 0)
    check(f"{layer} érodé à la fin", TL.layer_state(layer, TL.DURATION)["erode"] > 0.99)
check("phase au pic", TL.phase_at(0.4) == "Pic / Impact")

# --- export Roblox ---
R = np.array(RX.to_roblox_cf((0, 0, 0), (8, 30, 0))["rot"]).reshape(3, 3)
check("rotation orthonormée", np.allclose(R @ R.T, np.eye(3), atol=1e-5))
check("Blender +Z -> Roblox +Y", np.allclose(RX.C @ [0, 0, 1], [0, 1, 0]))
check("Blender +Y (avant perso) -> Roblox -Z (LookVector)", np.allclose(RX.C @ [0, 1, 0], [0, 0, -1]))
# un point tourné dans Blender puis converti == converti puis tourné dans Roblox
pt = np.array([1.0, 2.0, 3.0])
check("rotation conjuguée cohérente", np.allclose(RX.C @ (RX.euler_xyz((8, 30, 0)) @ pt), R @ (RX.C @ pt)))
cfg = RX.build_config(PRESET, arcs, {}, {"TX_Spark": "rbxassetid://42"})
check("config : un Beam-arc par arc", len(cfg["beams"]) == len(arcs))
check("config : asset branché", cfg["assets"]["TX_Spark"] == "rbxassetid://42")
check("config : sombre devant le feu", all(b["zOffset"] == 3.0 for b in cfg["beams"] if b["layer"] == "L4_Dark"))
check("config : ≤ 90° par Beam", all(abs(b["params"]["angle_end"] - b["params"]["angle_start"]) / b["segments"] <= 90
                                     for b in cfg["beams"]))
lua = RX.to_luau(cfg)
check("Luau : accolades équilibrées", lua.count("{") == lua.count("}"))
check("Luau : pas de None/True python", "None" not in lua and "True" not in lua)
with tempfile.TemporaryDirectory() as d:
    luau_dir = os.path.join(REPO, "src", "VFX", "SlashEvolution")
    path = RX.write_rbxmx("V11_SlashEvolution", luau_dir, os.path.join(d, "p.rbxmx"))
    root = ET.parse(path).getroot()
    classes = [i.get("class") for i in root.iter("Item")]
    check("rbxmx XML valide + ModuleScripts", classes.count("ModuleScript") == 4, classes)
    check("rbxmx contient l'animation", "KeyframeSequence" in classes)
    refs = [i.get("referent") for i in root.iter("Item")]
    check("rbxmx referents uniques", len(refs) == len(set(refs)))

# --- studio R6 : rig, FK, chorégraphie, export KeyframeSequence ---
from slashforge import r6 as R6  # noqa: E402
W = R6.fk({}, R6.cf(0, 3, 0))
check("R6 repos : tête", np.allclose(W["Head"][:3, 3], [0, 4.5, 0]))
check("R6 repos : bras droit", np.allclose(W["Right Arm"][:3, 3], [1.5, 3, 0]))
check("R6 repos : jambe gauche", np.allclose(W["Left Leg"][:3, 3], [-0.5, 1, 0]))
hand = lambda tr: (lambda w: w["Right Arm"][:3, :3] @ [0, -1, 0] + w["Right Arm"][:3, 3])(R6.fk(tr, R6.cf(0, 3, 0)))  # noqa: E731
check("RS rx>0 : main vers l'avant (-Z)", hand({"Right Shoulder": R6.transform_for("Right Shoulder", 90)})[2] < -1)
check("RS rz>0 : main vers la droite (+X)", hand({"Right Shoulder": R6.transform_for("Right Shoulder", 0, 0, 90)})[0] > 2)
for j in R6.ORDER:   # la conjugaison garde une rotation propre
    T = R6.transform_for(j, 30, 20, 10)
    check(f"{j} Transform orthonormé", np.allclose(T[:3, :3] @ T[:3, :3].T, np.eye(3)))
A = R6.slash_combo()
names = [m for _, m in A.markers()]
check("combo : 3 marqueurs dans l'ordre", names == ["Slash1", "Slash2", "BigSlash"], names)
check("combo : marqueurs avant l'impact", all(t < k.t for (t, _), k in zip(A.markers(), [k for k in A.keys if k.marker])))
check("combo : commence et finit en garde (rotations ; la fente l'a fait avancer)",
      all(np.allclose(A.sample(0)[j][:3, :3], A.sample(A.length)[j][:3, :3]) for j in R6.ORDER))
check("combo : la fente fait avancer le perso (-Z)", A.sample(A.length)["RootJoint"][:3, 3] @ [0, 0, 1] != 0)
for k in A.keys[1:-1]:   # continuité de part et d'autre de chaque clé (pas de saut de pose)
    d = max(np.abs(A.sample(k.t - 1e-4)[j] - A.sample(k.t + 1e-4)[j]).max() for j in R6.ORDER)
    check(f"combo : continu à t={k.t}", d < 0.02, d)
kfx = ET.fromstring("<r>" + R6.keyframe_sequence_item(A) + "</r>")
kfs = kfx.findall(".//Item[@class='Keyframe']")
check("KeyframeSequence : 1 keyframe / frame à 30 i/s", len(kfs) == int(round(A.length * 30)) + 1, len(kfs))
times = [float(k.find("Properties/float[@name='Time']").text) for k in kfs]
check("KeyframeSequence : temps croissants", all(a < b for a, b in zip(times, times[1:])))
check("KeyframeSequence : 7 poses R6 par keyframe", len(kfs[0].findall(".//Item[@class='Pose']")) == 7)
check("KeyframeSequence : marqueurs", len(kfx.findall(".//Item[@class='KeyframeMarker']")) == 3)
cfg2 = RX.build_config(PRESET, arcs, {}, {})
check("config : variantes enfants", {"ChildA", "ChildB", "Big"} <= set(cfg2["variants"]))
check("config : VFX calées sur le sabre (angleMap + revealCurve)",
      all("angleMap" in cfg2["variants"][v] and "revealCurve" in cfg2["variants"][v] for v in ("ChildA", "ChildB", "Big")))
A_ = R6.slash_combo()
fits = {n: R6.swing_fit(A_, *w) for n, w in R6.COMBO_SWINGS.items()}
check("coups : 3 plans différents (pas le même coup)",
      all(abs(fits[a]["nrm"] @ fits[b]["nrm"]) < 0.95 or abs(fits[a]["span_deg"] - fits[b]["span_deg"]) > 15
          for a, b in (("ChildA", "ChildB"), ("ChildA", "Big"), ("ChildB", "Big"))))
check("coups : balayages lisibles (> 150°)", all(f["span_deg"] > 150 for f in fits.values()), {n: round(f["span_deg"]) for n, f in fits.items()})
check("coups : la pointe ne passe pas sous le sol", all(f["tips"][:, 1].min() > 0.5 for f in fits.values()))
for n, f in fits.items():   # la VFX passe là où passe la pointe : chaque point de la pointe est sur le plan ajusté
    d = np.abs((f["tips"] - f["center"]) @ f["nrm"]).max()
    check(f"{n} : pointe proche du plan de la VFX (< 1,2 stud)", d < 1.2, round(float(d), 2))
    curve = R6.follow_variant(A_, R6.COMBO_SWINGS[n], {"radius": 5.6, "width": 7, "spiral": 0.36, "angle_start": 125, "angle_end": 350})["reveal_curve"]
    check(f"{n} : avancée de la VFX monotone 0 -> 1", curve[0][1] == 0 and curve[-1][1] == 1 and all(a[1] <= b[1] + 1e-9 for a, b in zip(curve, curve[1:])))
check("config : combo -> variantes existantes", all(st["variant"] in cfg2["variants"] for st in cfg2["combo"]["steps"]))
check("config : rig R6 (6 Motor6D)", len(cfg2["r6"]["joints"]) == 6)
mp = G.mirror_arc_params({"angle_start": 125, "angle_end": 350})
check("miroir : sens inversé", mp["angle_start"] == 55 and mp["angle_end"] == -170)
V = G.apply_variant(PRESET, PRESET["variants"]["ChildA"])
check("variante : couches filtrées", all(a["layer"] in PRESET["variants"]["ChildA"]["layers"] for a in V["arcs"]))

# --- pont pipeline de suivi R6 (caler3d) -> animation ---
rng = np.random.default_rng(3)
PIV = {"Neck": (0, 1, 0), "Left Shoulder": (-1, 0.5, 0), "Right Shoulder": (1, 0.5, 0), "Left Hip": (-1, -1, 0), "Right Hip": (1, -1, 0)}
CHILD = {"Neck": ("Head", (0, 1.5, 0)), "Left Shoulder": ("Left Arm", (-1.5, 0, 0)), "Right Shoulder": ("Right Arm", (1.5, 0, 0)),
         "Left Hip": ("Left Leg", (-0.5, -2, 0)), "Right Hip": ("Right Leg", (0.5, -2, 0))}
Mcv = np.diag([1.0, -1.0, -1.0])
frames3d = []
for i in range(6):
    ang = {j: list(rng.uniform(-0.8, 0.8, 3)) for j in R6.CALER_JOINTS}
    frames3d.append({"frame": i, "root_R_cam": Mcv.tolist(), "root_t_cam": [0, 0, 10 + i * 0.1], "joint_angles_rad": ang})
P3 = {"fps": 30, "tracks": {"1": {"num_frames": 6, "frames": frames3d}}}
AM = R6.from_caler3d(P3, upright=False)
check("pont : 1 clé par image", len(AM.keys) == 6)
check("pont : racine neutre à la 1re image", np.allclose(AM.keys[0].transforms["RootJoint"], np.eye(4), atol=1e-9))
for k, f in zip(AM.keys, frames3d):
    Wd = R6.fk(k.transforms, R6.cf(0, 3, 0))
    for j in R6.CALER_JOINTS:     # position du centre de la partie : formule caler3d (pivot + E·offset) == FK moteur
        part, rest = CHILD[j]
        E = R6.caler_joint_matrix(j, f["joint_angles_rad"][j])
        move = np.array([0, 0, -0.1 * f["frame"]])            # la racine avance (t_cam z croît -> -Z Roblox)
        exp = np.array([0, 3, 0]) + move + np.array(PIV[j]) + E @ (np.array(rest) - np.array(PIV[j]))
        check(f"pont : {j} exact", np.allclose(Wd[part][:3, 3], exp, atol=1e-9))
check("pont : translation relative", np.allclose(AM.keys[5].transforms["RootJoint"][:3, 3] @ AM.keys[5].transforms["RootJoint"][:3, 3], 0.25, atol=1e-6))
J = R6.animation_to_json(AM, 30); A2 = R6.animation_from_json(json.loads(json.dumps(J)))
check("anim JSON aller-retour", all(np.allclose(A2.sample(t)[j], AM.sample(t)[j], atol=1e-9) for t in (0, 0.05, 0.1) for j in R6.ORDER))
check("37 points clés", len(R6.KEYPOINTS_37) == 37 and R6.KEYPOINTS_37[26][0] == "Right Arm Bottom")

# --- naissance / mort : portage Python EXACT de ArcMath.revealKeys / widthFactor (Luau) ---
def reveal_keys(s0, s1, reveal, erode, soft=0.10, tail=0.0):
    base = min(max(erode, 0), 1); span = s1 - s0
    sh = max(soft / span, 0.002); st = 0.12 / span
    head = (reveal - s0) / span; tl = (tail - s0) / span
    vis = lambda x: min(min(max((head - x) / sh, 0), 1), min(max((x - tl) / st, 0), 1))  # noqa: E731
    keys, last = [], -1
    for x in sorted([0, 1, head - sh, head, tl, tl + st]):
        xc = min(max(x, 0), 1)
        if xc > last + 0.0005 or not keys:
            keys.append([xc, 1 - (1 - base) * vis(xc)]); last = xc
    keys[0][0] = 0
    if keys[-1][0] < 1:
        keys.append([1, 1 - (1 - base) * vis(1)])
    keys[-1][0] = 1
    return keys


src_am = open(os.path.join(REPO, "src", "VFX", "SlashEvolution", "ArcMath.luau"), encoding="utf-8").read()
check("portage revealKeys à jour (douceur queue 0.12)", "local st = 0.12 / span" in src_am)
rng2 = np.random.default_rng(11); bad = 0
for _ in range(2000):
    s0 = rng2.uniform(0, 0.9); s1 = s0 + rng2.uniform(0.05, 0.5)
    k = reveal_keys(s0, s1, rng2.uniform(-0.2, 1.2), rng2.uniform(0, 1), 0.10, rng2.uniform(-0.2, 1.2))
    ts = [a for a, _ in k]
    if not (ts[0] == 0 and ts[-1] == 1 and all(a < b for a, b in zip(ts, ts[1:])) and len(k) <= 20
            and all(0 <= v <= 1 for _, v in k)):
        bad += 1
check("revealKeys : NumberSequence valide (2000 cas aléatoires)", bad == 0, bad)
check("revealKeys : avant le tracé tout est caché", all(v == 1 for _, v in reveal_keys(0.5, 0.75, 0.2, 0)))
check("revealKeys : queue passée -> caché", all(v == 1 for _, v in reveal_keys(0.25, 0.5, 1.0, 0, 0.1, 1.0)))
check("revealKeys : milieu de tenue -> visible", reveal_keys(0.25, 0.5, 1.0, 0, 0.1, 0.0)[0][1] == 0)
cov = []
for t in np.arange(0, 1.0, 1 / 48):
    st_ = TL.layer_state("L1_Main", t)
    xs = np.linspace(0, 1, 200)
    cov.append(np.mean([min(min(max((st_["reveal"] - x) / 0.1, 0), 1), min(max((x - st_["tail"]) / 0.12, 0), 1))
                        * (1 - st_["thin"] * 0.85) for x in xs]))
jumps = np.max(np.abs(np.diff(cov)))
check("naissance/mort progressives (couverture : saut max < 25 %/image à 48 i/s)", jumps < 0.25, jumps)

# --- VIE des VFX : bouillonnement, écoulement, tête ---
cfg3 = RX.build_config(PRESET, arcs, {}, {})
check("config : variantes de bouillonnement déclarées", all(f"{t}_b{k}" in cfg3["assets"] for t in RX.BOILED for k in (1, 2)))
check("config : bouillonnement 12 i/s", cfg3["boil"]["fps"] == 12)
check("config : tête vivante", cfg3["headFlare"]["perFrame"] >= 1)
check("écoulement : chaque couche de bande défile", all(b["textureSpeed"] > 0 for b in cfg3["beams"] if b["layer"] in ("L1_Main", "L2_Fire")))
with tempfile.TemporaryDirectory() as d:
    from PIL import Image
    from slashforge import textures as TXM
    a0 = np.asarray(Image.fromarray(TXM.painted_strip(width=256, height=64, seed=4, tongues=10, darks=4)))[..., 3] > 128
    ST_ = TXM.ST
    ST_.BOIL["k"] = 1
    a1 = np.asarray(Image.fromarray(TXM.painted_strip(width=256, height=64, seed=4, tongues=10, darks=4, boil=1)))[..., 3] > 128
    ST_.BOIL["k"] = 0
    inter = (a0 & a1).sum() / max((a0 | a1).sum(), 1)
    check("bouillonnement : même silhouette (IoU > 0,7) mais dessin différent", 0.7 < inter < 0.995, round(float(inter), 3))
check("glow suit l'avancée réelle (pas de feu éteint)", TL.glow_of("L1_Main", 0.0, 1.0, 0.0) > 0.9 and TL.glow_of("L1_Main", 0.0, 0.0, 0.0) < 0.1)

# --- rendu ANIME : uns/deux, dépassement, impact frame, éclatement ---
cfg4 = RX.build_config(PRESET, arcs, {}, {})
check("anime : sur les deux à 12 i/s", cfg4["twosFps"] == 12)
check("anime : impact frames (2 au gros, 1 aux petits)", cfg4["variants"]["Big"]["impactFrames"] == 2
      and cfg4["variants"]["ChildA"]["impactFrames"] == 1)
check("anime : éclatement au passage de la queue", cfg4["emitters"]["Fragments"]["followTail"] is True)
check("anime : dépassement (le slash enfle puis se tasse)", TL.swell(0.26) > 1.2 and abs(TL.swell(0.9) - 1) < 0.01)
src_tl = open(os.path.join(REPO, "src", "VFX", "SlashEvolution", "SlashTimeline.luau"), encoding="utf-8").read()
check("anime : swell identique Python / Luau", "0.28 * math.exp(-((t - 0.26) / 0.07) ^ 2)" in src_tl)
src_init = open(os.path.join(REPO, "src", "VFX", "SlashEvolution", "init.luau"), encoding="utf-8").read()
check("anime : contrôleur en uns puis sur les deux", "Config.twosFps" in src_init and "impactFrame(opts" in src_init)

print(f"{ok} réussis, {ko} échecs")
sys.exit(1 if ko else 0)
