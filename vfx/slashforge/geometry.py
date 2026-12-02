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
