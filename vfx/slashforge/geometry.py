"""Géométrie paramétrique des meshes de slash (numpy pur, sans bpy => testable).

Un « ribbon d'arc » est une bande posée sur un arc de cercle (éventuellement en
spirale), dont la largeur suit un profil de faux (large au départ, pointe fine
au bout). Les UV sont pensés pour les textures de bande :
  U = position le long de l'arc (0 = départ du coup, u_tiles = pointe),
  V = 1 au bord intérieur (cœur chaud), 0 au bord extérieur (pointes déchirées).
Repère Blender : Z vers le haut, l'arc tourne dans le plan XY.
"""
from __future__ import annotations

import math
import random
from dataclasses import dataclass, asdict

import numpy as np


@dataclass
class ArcParams:
    radius: float = 6.0          # rayon intérieur (studs)
    width: float = 3.0           # largeur max de la bande
    angle_start: float = 200.0   # degrés (début du coup)
    angle_end: float = -30.0     # degrés (pointe)
    segments: int = 96           # subdivisions le long de l'arc
    rings: int = 6               # subdivisions dans la largeur
    spiral: float = 0.15         # le rayon grandit de 15 % le long de l'arc
    lift: float = 0.0            # montée en Z le long de l'arc
    cup: float = 0.25            # le bord extérieur plonge (volume, lisible de profil)
    tail: float = 0.10           # longueur de l'attaque (0..1)
    head_power: float = 0.85     # finesse de la pointe (plus grand = pointe plus longue)
    u_tiles: float = 2.0         # répétitions de la texture le long de l'arc
    wobble: float = 0.0          # ondulation du rayon (matière vivante)
    seed: int = 0

    def to_dict(self):
        return asdict(self)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def width_profile(s: np.ndarray, p: ArcParams) -> np.ndarray:
    """Profil de faux : attaque courte, ventre large, pointe longue et fine."""
    return p.width * smoothstep(0.0, max(p.tail, 1e-4), s) * (1.0 - s) ** p.head_power


def arc_ribbon(p: ArcParams):
    """Renvoie (verts (N,3), faces [(a,b,c,d)], uvs (N,2)) d'une bande d'arc."""
    rng = np.random.default_rng(p.seed)
    ph = rng.uniform(0, 2 * math.pi, 3)
    S = np.linspace(0.0, 1.0, p.segments + 1)
    T = np.linspace(0.0, 1.0, p.rings + 1)
    a0, a1 = math.radians(p.angle_start), math.radians(p.angle_end)
    verts, uvs = [], []
    for s in S:
        ang = a0 + (a1 - a0) * s
        r_in = p.radius * (1 + p.spiral * s)
        r_in *= 1 + p.wobble * (math.sin(s * 9 + ph[0]) * 0.6 + math.sin(s * 23 + ph[1]) * 0.4)
        w = float(width_profile(np.array(s), p))
        for t in T:
            r = r_in + w * t
            z = p.lift * s - p.cup * w * t * t
            verts.append((r * math.cos(ang), r * math.sin(ang), z))
            uvs.append((s * p.u_tiles, 1.0 - t))
    n = p.rings + 1
    faces = []
    for i in range(p.segments):
        for j in range(p.rings):
            a = i * n + j
            faces.append((a, a + n, a + n + 1, a + 1))
    return np.array(verts), faces, np.array(uvs)


def tri_count(p: ArcParams) -> int:
    return p.segments * p.rings * 2


def point_on_arc(p: ArcParams, s: float, t: float = 0.5):
    """Point du ribbon à (s le long, t dans la largeur), pour semer particules / éclats."""
    ang = math.radians(p.angle_start + (p.angle_end - p.angle_start) * s)
    w = float(width_profile(np.array(s), p))
    r = p.radius * (1 + p.spiral * s) + w * t
    z = p.lift * s - p.cup * w * t * t
    tangent = (-math.sin(ang) * np.sign(p.angle_end - p.angle_start), math.cos(ang) * np.sign(p.angle_end - p.angle_start), 0.0)
    return (r * math.cos(ang), r * math.sin(ang), z), tangent


def expand_arcs(P):
    """Déplie les « bundles » : N rubans variés (rayon, angles, hauteur) générés d'une seule ligne."""
    out = []
    for spec in P["arcs"]:
        b = spec.get("bundle")
        if not b:
            out.append(spec); continue
        rnd = random.Random(b.get("seed", 0))
        for i in range(b["count"]):
            prm = dict(spec["params"])
            prm["radius"] = rnd.uniform(*b["radius"])
            prm["width"] = rnd.uniform(*b["width"])
            a0 = rnd.uniform(*b["angle_start"]); a1 = rnd.uniform(*b["angle_end"])
            prm["angle_start"], prm["angle_end"] = a0, a1
            prm["lift"] = prm.get("lift", 0.0) + rnd.uniform(*b.get("lift_jitter", (0, 0)))
            prm["seed"] = b.get("seed", 0) * 100 + i
            prm["u_tiles"] = max(0.75, round(abs(a1 - a0) / 110.0, 2))
            out.append({**{k: v for k, v in spec.items() if k != "bundle"},
                        "name": f"{spec['name']}_{i:02d}", "params": prm,
                        "offset": [0, 0, rnd.uniform(*b.get("z", (0, 0)))],
                        "rot": [rnd.uniform(-1, 1) * b.get("tilt", 0), rnd.uniform(-1, 1) * b.get("tilt", 0), 0]})
    return out


def mirror_arc_params(prm: dict) -> dict:
    """Miroir gauche/droite (x -> -x) : un angle a devient 180 - a, le sens du coup s'inverse.

    On ne passe PAS par une échelle négative (qui retourne les normales et casse les billboards) :
    la géométrie elle-même est générée en miroir, les flammes traînent donc toujours derrière la lame.
    """
    out = dict(prm)
    if "angle_start" in prm:   # les bundles n'ont leurs angles que dans « bundle »
        out["angle_start"], out["angle_end"] = 180.0 - prm["angle_start"], 180.0 - prm["angle_end"]
    return out


def apply_variant(P: dict, variant: dict | None) -> dict:
    """Preset d'une VARIANTE (ex. petits slashs enfants) : couches gardées, miroir, racine, échelle.

    variant = {"scale", "location", "rotation_deg", "mirror", "layers", "embers", "speed"} (tout optionnel).
    L'échelle n'est pas appliquée ici (elle l'est sur la racine) ; on renvoie un nouveau preset.
    """
    import copy
    if not variant:
        return P
    Q = copy.deepcopy(P)
    layers = variant.get("layers")
    amap = variant.get("angle_map")          # [src_start, src_span, dst_start, dst_span] : VFX calée sur le sabre
    remap = (lambda x: amap[2] + (x - amap[0]) * amap[3] / amap[1]) if amap else None
    arcs = []
    for a in Q["arcs"]:
        if layers and a["layer"] not in layers:
            continue
        if remap:
            a["params"] = dict(a["params"])
            if "angle_start" in a["params"]:
                a["params"]["angle_start"] = remap(a["params"]["angle_start"])
                a["params"]["angle_end"] = remap(a["params"]["angle_end"])
            if "bundle" in a:
                a["bundle"] = dict(a["bundle"])
                a["bundle"]["angle_start"] = sorted(remap(x) for x in a["bundle"]["angle_start"])
                a["bundle"]["angle_end"] = sorted(remap(x) for x in a["bundle"]["angle_end"])
        if variant.get("mirror"):
            a["params"] = mirror_arc_params(a["params"])
            if "bundle" in a:
                b = a["bundle"]
                b = a["bundle"] = dict(b)
                b["angle_start"] = sorted(180.0 - x for x in b["angle_start"])
                b["angle_end"] = sorted(180.0 - x for x in b["angle_end"])
            off = list(a.get("offset", (0, 0, 0))); off[0] = -off[0]; a["offset"] = off
            rot = list(a.get("rot", (0, 0, 0))); a["rot"] = [rot[0], -rot[1], -rot[2]]
        arcs.append(a)
    Q["arcs"] = arcs
    Q["root"] = {"location": variant.get("location", P["root"]["location"]),
                 "rotation_deg": variant.get("rotation_deg", P["root"]["rotation_deg"])}
    sp = Q["sprites"]
    if layers and "L6_Embers" not in layers:
        sp["embers"] = sp["sparks"] = sp["fragments"] = 0
    elif "embers" in variant:
        sp["embers"] = variant["embers"]; sp["sparks"] = max(1, variant["embers"] // 4)
        sp["fragments"] = max(6, int(variant["embers"] * 0.9))
    if layers and "L5_Smoke" not in layers:
        sp["smoke"] = 0
    if "lights" in Q:
        Q["lights"] = dict(Q["lights"]); s = variant.get("scale", 1.0)
        Q["lights"]["energy"] = Q["lights"]["energy"] * s * s
        Q["lights"]["count"] = max(2, int(Q["lights"]["count"] * s))
    Q["_variant"] = variant
    return Q
