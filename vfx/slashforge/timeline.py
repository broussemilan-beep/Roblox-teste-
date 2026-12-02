"""Timeline de la VFX (5 phases), source unique de vérité.

Les mêmes courbes sont exportées en JSON puis embarquées dans le ModuleScript
Roblox (SlashTimeline.luau) : ce qu'on voit dans Blender = ce qui joue en jeu.
Chaque couche reçoit, à l'instant t (s) :
  reveal   : 0..1, part de l'arc déjà tracée (tête du slash)
  erode    : 0..1, dissolution (seuil d'érosion)
  glow     : multiplicateur d'émission
  scale    : échelle de la couche
"""
from __future__ import annotations

import math

PHASES = [                      # timing « battlegrounds » : tracé sec, pause d'impact, fin rapide
    ("Anticipation", 0.00, 0.10),
    ("Départ", 0.10, 0.18),
    ("Expansion", 0.18, 0.32),
    ("Pic / Impact", 0.32, 0.55),
    ("Dissipation", 0.55, 0.95),
]
DURATION = 0.95
FLASH = (0.34, 0.06)            # (instant, largeur) du flash d'impact (pic de glow)
HITSTOP = (0.32, 0.40)          # micro-pause : l'échelle se fige pendant l'impact

# par couche : départ du tracé, fin du tracé, début / fin d'érosion, glow max, échelle (début, fin)
LAYERS = {   # draw = tracé, tail = rétraction de la queue, thin = flammes consumées, erode = dissolution finale
    "L1_Main":  dict(draw=(0.08, 0.30), tail=(0.46, 0.80), thin=(0.42, 0.78), erode=(0.62, 0.90), glow=1.00, scale=(0.90, 1.04)),
    "L2_Fire":  dict(draw=(0.09, 0.33), tail=(0.44, 0.78), thin=(0.38, 0.74), erode=(0.58, 0.86), glow=1.00, scale=(0.90, 1.08)),
    "L3_Fiber": dict(draw=(0.11, 0.36), tail=(0.50, 0.85), thin=(0.48, 0.80), erode=(0.64, 0.92), glow=0.90, scale=(0.88, 1.12)),
    "L4_Dark":  dict(draw=(0.08, 0.31), tail=(0.42, 0.76), thin=(0.36, 0.72), erode=(0.56, 0.84), glow=1.00, scale=(0.90, 1.06)),
    "L5_Smoke": dict(draw=(0.02, 0.30), tail=(0.50, 0.90), thin=(0.45, 0.90), erode=(0.45, 0.95), glow=0.60, scale=(0.75, 1.35)),
    "L6_Embers": dict(draw=(0.26, 0.45), tail=(0.70, 0.95), thin=(0.70, 0.95), erode=(0.70, 0.95), glow=1.00, scale=(0.60, 1.40)),
}


def ease_out_expo(x):
    return 1.0 if x >= 1 else 1 - 2 ** (-10 * x)


def ease_out_cubic(x):
    return 1 - (1 - x) ** 3


def ease_in_out(x):
    return x * x * (3 - 2 * x)


def ease_in_quad(x):
    return x * x


def _norm(t, a, b):
    if b <= a:
        return 1.0 if t >= b else 0.0
    return min(1.0, max(0.0, (t - a) / (b - a)))


def phase_at(t: float) -> str:
    for name, a, b in PHASES:
        if a <= t < b:
            return name
    return PHASES[-1][0]


def layer_state(layer: str, t: float) -> dict:
    L = LAYERS[layer]
    reveal = ease_out_cubic(_norm(t, *L["draw"]))      # tracé lisible (l'expo faisait « pop »)
    erode = ease_in_quad(_norm(t, *L["erode"]))
    tail = ease_in_out(_norm(t, *L["tail"]))
    thin = ease_in_out(_norm(t, *L["thin"]))
    s0, s1 = L["scale"]
    ts = t if t < HITSTOP[0] else (HITSTOP[0] if t < HITSTOP[1] else t - (HITSTOP[1] - HITSTOP[0]))
    scale = s0 + (s1 - s0) * ease_out_cubic(_norm(ts, L["draw"][0], L["erode"][1]))
    # glow : suit le tracé, petit flash à l'impact, retombe avec l'érosion (pas de néon permanent)
    glow = glow_of(layer, t, reveal, erode)
    return dict(reveal=reveal, erode=erode, glow=glow, scale=scale, tail=tail, thin=thin)


def glow_of(layer: str, t: float, reveal: float, erode: float) -> float:
    """Émission : suit l'AVANCÉE RÉELLE du tracé (à recalculer si le tracé est piloté par le sabre)."""
    flash = math.exp(-((t - FLASH[0]) / FLASH[1]) ** 2) * 0.35
    return LAYERS[layer]["glow"] * (min(1.0, reveal * 1.5) + flash) * (1 - erode * 0.7)


def swell(t: float) -> float:
    """Dépassement anime : le slash ENFLE juste après le tracé (≈ +28 %) puis se tasse (squash & stretch)."""
    return 1.0 + 0.28 * math.exp(-((t - 0.26) / 0.07) ** 2) - 0.06 * math.exp(-((t - 0.40) / 0.06) ** 2)


TWOS_FPS = 12      # après le tracé (action rapide « en uns »), la VFX avance « sur les deux » (12 i/s)


def snapshot(t: float) -> dict:
    return {"t": t, "phase": phase_at(t), "layers": {k: layer_state(k, t) for k in LAYERS}}


def to_json_dict() -> dict:
    return {"duration": DURATION, "phases": [dict(name=n, start=a, stop=b) for n, a, b in PHASES],
            "layers": LAYERS, "flash": FLASH, "hitstop": HITSTOP}
