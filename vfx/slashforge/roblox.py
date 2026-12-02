"""Export Roblox de SlashForge (Python pur, sans bpy).

Produit :
  - Config.luau          : toute la VFX en données (arcs -> Beams, meshes, émetteurs, timeline, assets)
  - <Nom>.rbxmx          : le pack prêt à glisser dans Studio (ModuleScript + modules + dossier Meshes)
  - <Nom>_TestPlace.rbxlx: une place de test (sol sombre, Bloom, touche E / clic = slash)

Conversion d'axes Blender (Z haut, avant +Y) -> Roblox (Y haut, avant -Z) :
  (x, y, z) -> (x, z, -y)   (même convention que l'export OBJ : forward -Z, up Y)
"""
from __future__ import annotations

import json
import math
import os
from xml.sax.saxutils import escape

import numpy as np

from . import r6 as R6
from . import timeline as TL

C = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], dtype=float)  # Blender -> Roblox


def euler_xyz(deg):
    rx, ry, rz = (math.radians(a) for a in deg)
    X = np.array([[1, 0, 0], [0, math.cos(rx), -math.sin(rx)], [0, math.sin(rx), math.cos(rx)]])
    Y = np.array([[math.cos(ry), 0, math.sin(ry)], [0, 1, 0], [-math.sin(ry), 0, math.cos(ry)]])
    Z = np.array([[math.cos(rz), -math.sin(rz), 0], [math.sin(rz), math.cos(rz), 0], [0, 0, 1]])
    return Z @ Y @ X  # convention Blender 'XYZ'


def to_roblox_cf(loc_b, rot_deg_b) -> dict:
    R = C @ euler_xyz(rot_deg_b) @ C.T
    p = C @ np.array(loc_b, dtype=float)
    return {"pos": [round(float(v), 5) for v in p], "rot": [round(float(v), 6) for v in R.flatten()]}


# ------------------------------------------------------------ Luau literal --
def to_luau(v, ind=0) -> str:
    pad = "\t" * ind
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float, np.floating, np.integer)):
        f = float(v)
        return str(int(f)) if f.is_integer() and abs(f) < 1e15 else repr(round(f, 6))
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, (list, tuple)):
        if all(isinstance(x, (int, float, str, bool)) for x in v):
            return "{ " + ", ".join(to_luau(x) for x in v) + " }"
        return "{\n" + "".join(f"{pad}\t{to_luau(x, ind + 1)},\n" for x in v) + pad + "}"
    if isinstance(v, dict):
        items = []
        for k, x in v.items():
            key = k if k.isidentifier() else f"[{json.dumps(k, ensure_ascii=False)}]"
            items.append(f"{pad}\t{key} = {to_luau(x, ind + 1)},\n")
        return "{\n" + "".join(items) + pad + "}"
    if v is None:
        return "nil"
    raise TypeError(type(v))


# ---------------------------------------------------------------- config ----
LAYER_ZOFFSET = {"L3_Fiber": 0.5, "L2_Fire": 1.0, "L1_Main": 2.0, "L4_Dark": 3.0}  # sombre DEVANT le feu
LAYER_SPEED = {"L1_Main": 0.6, "L2_Fire": 1.1, "L3_Fiber": 1.6, "L4_Dark": 0.4}

BOILED = ["TX_Slash_Strip", "TX_Mass_Strip", "TX_Flow_Strip", "TX_Dark_Strip"]
TEXTURES = ["TX_Slash_Strip", "TX_Mass_Strip", "TX_Flow_Strip", "TX_Dark_Strip", "TX_Decal_Fiber", "TX_Smoke_Strip",
            *[f"{t}_b{k}" for t in BOILED for k in (1, 2)],
            "TX_Fire_Main", "TX_Smoke", "TX_Ember", "TX_Spark"]
MESHES = ["Mesh_Main", "Mesh_Flow", "Mesh_Dark"]


def default_emitters(main_params) -> dict:
    E = "Enum."
    return {
        "Embers": {"texture": "TX_Ember", "along": [0.15, 0.35, 0.55, 0.75, 0.9], "across": 0.9,
                   "bursts": [{"at": 0.26, "count": 3}, {"at": 0.34, "count": 5}, {"at": 0.5, "count": 2}],
                   "props": {"FlipbookLayout": E + "ParticleFlipbookLayout.Grid4x4",
                             "FlipbookMode": E + "ParticleFlipbookMode.Random",
                             "Lifetime": [0.35, 0.8], "Speed": [10, 22], "SpreadAngle": [70, 70],
                             "Acceleration": [0, 3, 0], "Drag": 2.5,
                             "Size": [[0, 0.4], [0.15, 1.1], [1, 0]],
                             "Transparency": [[0, 0], [0.75, 0.15], [1, 1]],
                             "Rotation": [0, 360], "RotSpeed": [-160, 160],
                             "LightEmission": 0.25, "LightInfluence": 0, "Brightness": 1, "ZOffset": 1.5}},
        "Sparks": {"texture": "TX_Spark", "along": [0.3, 0.6, 0.85], "across": 0.5,
                   "bursts": [{"at": 0.32, "count": 5}, {"at": 0.40, "count": 2}],
                   "props": {"Lifetime": [0.2, 0.45], "Speed": [12, 28], "SpreadAngle": [90, 90],
                             "Size": [[0, 0.9], [1, 0]], "Transparency": [[0, 0], [1, 1]],
                             "LightEmission": 0.8, "LightInfluence": 0, "Brightness": 1.5, "ZOffset": 2}},
        "FireBurst": {"texture": "TX_Fire_Main", "along": [0.25, 0.5, 0.75], "across": 0.4,
                      "bursts": [{"at": 0.20, "count": 1}, {"at": 0.32, "count": 1}],
                      "props": {"FlipbookLayout": E + "ParticleFlipbookLayout.Grid4x4",
                                "FlipbookMode": E + "ParticleFlipbookMode.OneShot",
                                "Lifetime": [0.4, 0.55], "Speed": [1, 3], "SpreadAngle": [20, 20],
                                "Size": [[0, 2.5], [1, 4.5]], "Rotation": [0, 360],
                                "LightEmission": 0.3, "LightInfluence": 0, "Brightness": 1, "ZOffset": 1}},
        # ÉCLATEMENT : fragments de flamme lâchés au passage de la queue (mort du slash)
        "Fragments": {"texture": "TX_Ember", "along": [0.1, 0.25, 0.4, 0.55, 0.7, 0.85], "across": 0.4,
                      "followTail": True, "count": 3, "bursts": [],
                      "props": {"FlipbookLayout": E + "ParticleFlipbookLayout.Grid4x4",
                                "FlipbookMode": E + "ParticleFlipbookMode.Random",
                                "Lifetime": [0.3, 0.45], "Speed": [6, 12], "SpreadAngle": [55, 55], "Drag": 6,
                                "Acceleration": [0, -12, 0], "Size": [[0, 2.0], [0.2, 1.8], [1, 0]],
                                "Rotation": [0, 360], "RotSpeed": [-300, 300],
                                "LightEmission": 0.2, "LightInfluence": 0, "Brightness": 1.2, "ZOffset": 1.5}},
        "Smoke": {"texture": "TX_Smoke", "along": [0.1, 0.5, 0.9], "across": 0.2,
                  "bursts": [{"at": 0.02, "count": 1}, {"at": 0.5, "count": 2}],
                  "props": {"FlipbookLayout": E + "ParticleFlipbookLayout.Grid4x4",
                            "FlipbookMode": E + "ParticleFlipbookMode.OneShot",
                            "Lifetime": [1.0, 1.5], "Speed": [0.5, 2], "SpreadAngle": [180, 180],
                            "Size": [[0, 4], [1, 8]], "Transparency": [[0, 0.55], [1, 1]],
                            "Color": [[0, 1, 0.82, 0.75], [1, 0.6, 0.55, 0.55]],
                            "Rotation": [0, 360], "RotSpeed": [-20, 20],
                            "LightEmission": 0.15, "LightInfluence": 0, "ZOffset": -1}},
    }


def build_config(preset: dict, arcs: list, meshes_info: dict, assets: dict, hrp_height: float = 3.0) -> dict:
    root = preset["root"]
    loc = list(root["location"]); loc[2] -= hrp_height  # relatif au HumanoidRootPart
    beams = []
    for a in arcs:
        prm = a["params"]
        span = abs(prm["angle_end"] - prm["angle_start"])
        beams.append({
            "name": a["name"], "layer": a["layer"], "texture": a["texture"], "mode": a.get("mode", "ADD"),
            "params": {k: prm[k] for k in ("radius", "width", "angle_start", "angle_end", "spiral", "lift",
                                           "cup", "tail", "head_power", "u_tiles")},
            "cf": to_roblox_cf(a.get("offset", (0, 0, 0)), a.get("rot", (0, 0, 0))),
            "segments": max(2, math.ceil(span / 60)),
            "zOffset": LAYER_ZOFFSET.get(a["layer"], 0),
            "textureSpeed": LAYER_SPEED.get(a["layer"], 0.5),
            # INK (style TSB) : quasi alpha-blend, la couleur reste la couleur ; ADD = additif (néon)
            "lightEmission": {"ADD": 1, "INK": 0.2, "ALPHA": 0}.get(a.get("mode", "ADD"), 1),
            "brightness": round(1.0 + 0.4 * a.get("strength", 2.0), 2) if a.get("mode", "ADD") == "ADD" else 1,
        })
    meshes = []
    tex_for = {"Mesh_Main": "TX_Slash_Strip", "Mesh_Flow": "TX_Flow_Strip", "Mesh_Dark": "TX_Dark_Strip"}
    layer_for = {"Mesh_Main": "L1_Main", "Mesh_Flow": "L2_Fire", "Mesh_Dark": "L4_Dark"}
    for name, info in (meshes_info or {}).items():
        meshes.append({"name": name, "layer": layer_for[name], "texture": tex_for[name],
                       "center": info.get("center_roblox", [0, 0, 0]), "tris": info.get("tris", 0),
                       "cf": to_roblox_cf((0, 0, 0), (0, 0, 0)), "sweepDeg": 70,
                       "opacity": 0.85 if name == "Mesh_Dark" else 0.6})
    all_assets = {k: "rbxassetid://0" for k in TEXTURES + MESHES}
    all_assets.update(assets or {})
    return {
        "name": preset["name"],
        "duration": TL.DURATION,
        "particleTail": 1.2,
        "phases": [dict(name=n, start=a, stop=b) for n, a, b in TL.PHASES],
        "flash": {"at": TL.FLASH[0], "width": TL.FLASH[1]},
        "hitstop": {"start": TL.HITSTOP[0], "stop": TL.HITSTOP[1]},
        "impact": {"shake": 0.35, "shakeTime": 0.18, "flashTint": [1, 0.55, 0.35]},
        "layers": {k: {"draw": list(v["draw"]), "erode": list(v["erode"]), "glow": v["glow"],
                       "scale": list(v["scale"]), "tail": list(v["tail"]), "thin": list(v["thin"])}
                   for k, v in TL.LAYERS.items()},
        "root": to_roblox_cf(loc, root["rotation_deg"]),
        "beams": beams,
        "meshes": meshes,
        "emitters": default_emitters(arcs[0]["params"]),
        # lumières de feu le long de la lame principale (PointLight animées par le glow de L1)
        "lights": {"count": preset.get("lights", {}).get("count", 0), "across": 0.35, "range": 14,
                   "brightness": 2.2, "color": preset.get("lights", {}).get("color", [1, 0.36, 0.08])},
        "assets": all_assets,
        "variants": build_variants(preset, hrp_height),
        "boil": {"fps": 12, "variants": 3},
        "twosFps": TL.TWOS_FPS,
        "headFlare": {"light": 4, "perFrame": 2,
                      "props": {"Lifetime": [0.12, 0.28], "Speed": [3, 9], "SpreadAngle": [180, 180],
                                "Size": [[0, 1.6], [1, 0]], "Transparency": [[0, 0], [1, 1]], "Drag": 4,
                                "LightEmission": 1, "LightInfluence": 0, "Brightness": 3, "ZOffset": 3}},
        "combo": {"animation": R6.slash_combo().name, "lead": R6.COMBO_VFX[0][2],
                  "steps": [{"marker": m, "variant": v} for m, v, _ in R6.COMBO_VFX]},
        "r6": r6_rig_data(),
    }


def build_variants(preset: dict, hrp_height: float = 3.0) -> dict:
    """Variantes (petits slashs enfants…) en repère Roblox, relatives au HumanoidRootPart."""
    out = {}
    for name, v in R6.resolve_variants(preset).items():
        loc = list(v.get("location", preset["root"]["location"])); loc[2] -= hrp_height
        e = {"root": to_roblox_cf(loc, v.get("rotation_deg", preset["root"]["rotation_deg"])),
             "scale": v.get("scale", 1.0), "speed": v.get("speed", 1.0), "mirror": bool(v.get("mirror", False)),
             "shake": round(v.get("scale", 1.0) ** 2, 3), "emitScale": round(min(1.0, v.get("scale", 1.0)), 3),
             "impactFrames": 2 if name == "Big" else 1}
        if v.get("layers"):
            e["layers"] = list(v["layers"])
        if v.get("angle_map"):
            e["angleMap"] = [round(x, 4) for x in v["angle_map"]]
        if v.get("reveal_curve"):
            e["revealCurve"] = v["reveal_curve"]
        out[name] = e
    return out


def r6_rig_data() -> dict:
    """Le rig R6 du studio (tailles + C0/C1) pour construire le même mannequin dans Roblox."""
    comp = lambda m: [round(float(x), 6) for x in list(m[:3, 3]) + list(m[:3, :3].flatten())]  # noqa: E731
    return {"parts": {k: list(v) for k, v in R6.PARTS.items()},
            "joints": [{"name": j, "part0": R6.JOINTS[j][0], "part1": R6.JOINTS[j][1],
                        "c0": comp(R6.JOINTS[j][2]), "c1": comp(R6.JOINTS[j][3])} for j in R6.ORDER]}


def write_config_luau(cfg: dict, path: str) -> str:
    head = ("--!nonstrict\n-- GÉNÉRÉ par `python3 vfx/build.py` (SlashForge) : ne pas éditer à la main.\n"
            "-- Pour brancher tes assets : remplis vfx/assets.json (ids rbxassetid://...) puis relance build.py.\n")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w", encoding="utf-8").write(head + "return " + to_luau(cfg) + "\n")
    return path


# ------------------------------------------------------------------- XML ----
class _Ref:
    n = 0

    @classmethod
    def next(cls):
        cls.n += 1
        return f"RBX{cls.n:05d}"


def _item(cls, name, source=None, children=(), extra=""):
    props = f'<string name="Name">{escape(name)}</string>'
    if source is not None:
        props += f'<ProtectedString name="Source"><![CDATA[{source}]]></ProtectedString>'
    props += extra
    kids = "".join(children)
    return f'<Item class="{cls}" referent="{_Ref.next()}"><Properties>{props}</Properties>{kids}</Item>'


def _wrap(items):
    return ('<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
            'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
            'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">'
            + "".join(items) + "</roblox>")


def pack_item(name: str, luau_dir: str) -> str:
    rd = lambda f: open(os.path.join(luau_dir, f), encoding="utf-8").read()  # noqa: E731
    readme = ("Glisse ici les MeshParts importés (Mesh_Main, Mesh_Flow, Mesh_Dark) depuis vfx/out/meshes/*.obj. "
              "Optionnel : sans eux, la VFX joue avec les Beams et particules.")
    meshes = _item("Folder", "Meshes", children=[_item("StringValue", "LISEZMOI",
                                                       extra=f'<string name="Value">{escape(readme)}</string>')])
    anims = '<Item class="Folder" referent="%s"><Properties><string name="Name">Animations</string></Properties>%s</Item>' % (
        _Ref.next(), R6.keyframe_sequence_item(R6.slash_combo()))
    return _item("ModuleScript", name, rd("init.luau"), [
        _item("ModuleScript", "Config", rd("Config.luau")),
        _item("ModuleScript", "SlashTimeline", rd("SlashTimeline.luau")),
        _item("ModuleScript", "ArcMath", rd("ArcMath.luau")),
        meshes, anims,
    ])


def write_animation_rbxmx(path: str) -> str:
    """L'animation seule (KeyframeSequence R6), à importer puis publier depuis l'Animation Editor."""
    open(path, "w", encoding="utf-8").write(_wrap([R6.keyframe_sequence_item(R6.slash_combo())]))
    return path


def write_rbxmx(name: str, luau_dir: str, path: str) -> str:
    open(path, "w", encoding="utf-8").write(_wrap([pack_item(name, luau_dir)]))
    return path


def write_test_place(name: str, luau_dir: str, demo_dir: str, path: str) -> str:
    rd = lambda f: open(os.path.join(demo_dir, f), encoding="utf-8").read()  # noqa: E731
    rs = _item("ReplicatedStorage", "ReplicatedStorage", children=[
        _item("Folder", "VFX", children=[pack_item(name, luau_dir)])])
    sss = _item("ServerScriptService", "ServerScriptService", children=[
        _item("Script", "SlashStage", rd("SlashStage.server.luau"))])
    sp = _item("StarterPlayer", "StarterPlayer", children=[
        _item("StarterPlayerScripts", "StarterPlayerScripts", children=[
            _item("LocalScript", "SlashDemo", rd("SlashDemo.client.luau"))])])
    open(path, "w", encoding="utf-8").write(_wrap([rs, sss, sp]))
    return path
