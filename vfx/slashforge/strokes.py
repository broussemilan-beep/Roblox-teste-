"""Peinture vectorielle de flammes (numpy) : le « coup de pinceau » des VFX anime.

Une langue de flamme = un trait le long d'une courbe de Bézier cubique, épais à la
base et effilé en aiguille au bout, avec une pointe en crochet. On « tamponne » des
dizaines de ces traits sur une bande (tuilable en U) ou dans des cases de flipbook :
c'est ce qui donne la matière peinte (volutes, crochets, déchirures) au lieu d'un
simple bruit.

Chaque tampon écrit trois canaux :
  A    : couverture (alpha, antialiasé ~1 px)
  HEAT : chaleur 0..1 (centre du trait chaud, bord plus froid) -> rampe de couleurs
  DARK : 1 si le trait est de l'encre sombre (épines noires), 0 sinon
"""
from __future__ import annotations

import math

import numpy as np


def bezier(p0, p1, p2, p3, n=48):
    t = np.linspace(0, 1, n)[:, None]
    return ((1 - t) ** 3) * p0 + 3 * ((1 - t) ** 2) * t * p1 + 3 * (1 - t) * t * t * p2 + t ** 3 * p3


def taper(n, base=1.0, belly=0.25, tip_power=1.4):
    """Profil d'épaisseur : attaque arrondie, ventre, pointe en aiguille."""
    s = np.linspace(0, 1, n)
    grow = np.clip(s / max(belly, 1e-3), 0, 1) ** 0.5
    return base * grow * (1 - s) ** tip_power


class Canvas:
    def __init__(self, h, w, wrap_x=False):
        self.h, self.w, self.wrap = h, w, wrap_x
        self.A = np.zeros((h, w)); self.HEAT = np.zeros((h, w)); self.DARK = np.zeros((h, w))

    def stroke(self, pts: np.ndarray, widths: np.ndarray, heat=(1.0, 0.5), dark=False, opacity=1.0):
        """Tamponne un trait. pts en pixels (x, y). heat = (chaleur au centre, chaleur au bord)."""
        r = widths.max() + 2
        x0, x1 = int(math.floor(pts[:, 0].min() - r)), int(math.ceil(pts[:, 0].max() + r))
        y0, y1 = max(0, int(math.floor(pts[:, 1].min() - r))), min(self.h, int(math.ceil(pts[:, 1].max() + r)))
        if not self.wrap:
            x0, x1 = max(0, x0), min(self.w, x1)
        if x1 <= x0 or y1 <= y0:
            return
        ys, xs = np.mgrid[y0:y1, x0:x1].astype(float)
        d = np.full(ys.shape, 1e9); wmin = np.ones(ys.shape)
        for (px, py), wd in zip(pts, widths):
            if wd <= 0.05:
                continue
            dd = np.hypot(xs - px, ys - py) - wd
            m = dd < d
            d = np.where(m, dd, d); wmin = np.where(m, wd, wmin)
        a = np.clip(0.5 - d, 0, 1) * opacity
        inner = np.clip(-d / np.maximum(wmin, 1e-3), 0, 1)
        h = heat[1] + (heat[0] - heat[1]) * inner ** 0.7
        cols = np.arange(x0, x1) % self.w if self.wrap else np.arange(x0, x1)
        sl = (slice(y0, y1), cols)
        A, H, D = self.A[sl], self.HEAT[sl], self.DARK[sl]
        self.A[sl] = A + a * (1 - A)
        self.HEAT[sl] = H * (1 - a) + h * a
        self.DARK[sl] = D * (1 - a) + (1.0 if dark else 0.0) * a


# Bouillonnement « sur les deux » (anime) : BOIL["k"] > 0 -> chaque langue est légèrement déplacée/déformée,
# de façon déterministe, en gardant la même silhouette d'ensemble (variantes 1, 2… d'un même dessin).
BOIL = {"k": 0, "amp": 2.4}    # bouillonnement anime : bien visible (redessin), silhouette conservée


def tongue(rng, base_xy, length, width, direction=(-1.0, 0.0), flare=(0.0, 1.0), curl=0.35, hook=0.25, n=None):
    """Points + épaisseurs d'une langue de flamme.

    direction : sens principal (vers l'arrière du coup) ; flare : vers où elle s'évase (extérieur) ;
    curl : courbure ; hook : crochet de la pointe (signe aléatoire).
    """
    d = np.array(direction, float); d /= np.linalg.norm(d)
    f = np.array(flare, float); f /= np.linalg.norm(f)
    p0 = np.array(base_xy, float)
    if BOIL["k"]:
        a = BOIL["amp"]
        jr = np.random.default_rng(abs(hash((round(float(p0[0]), 1), round(float(p0[1]), 1), BOIL["k"]))) % 2 ** 32)
        p0 = p0 + jr.normal(0, 3.0 * a, 2)
        length *= 1 + jr.normal(0, 0.07 * a); width *= 1 + jr.normal(0, 0.10 * a)
        curl += jr.normal(0, 0.03 * a); hook += jr.normal(0, 0.05 * a)
    sgn = rng.choice([-1, 1])
    p1 = p0 + d * length * 0.35 + f * length * curl * 0.5
    p2 = p0 + d * length * 0.7 + f * length * curl
    p3 = p0 + d * length + f * length * (curl + hook * sgn * 0.6)
    n = n or int(max(48, length / 0.9))      # ≥ ~1 point par pixel : pas d'effet « perles »
    pts = bezier(p0, p1, p2, p3, n)
    wd = taper(n, width, belly=rng.uniform(0.12, 0.3), tip_power=rng.uniform(1.1, 1.8))
    return pts, wd
