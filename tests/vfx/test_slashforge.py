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
    refs = [i.get("referent") for i in root.iter("Item")]
    check("rbxmx referents uniques", len(refs) == len(set(refs)))

print(f"{ok} réussis, {ko} échecs")
sys.exit(1 if ko else 0)
