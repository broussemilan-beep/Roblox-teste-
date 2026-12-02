"""Bruits procéduraux en numpy pur (aucune dépendance Blender).

Tout est *tuilable* : la grille de bruit boucle sur elle-même, donc une texture
générée ici se répète sans couture (indispensable pour faire défiler une texture
le long d'un arc de slash, ou d'un Beam Roblox).
"""
from __future__ import annotations

import numpy as np


def _smooth(t: np.ndarray) -> np.ndarray:
    return t * t * t * (t * (t * 6 - 15) + 10)  # quintic (Perlin amélioré)


def value_noise(h: int, w: int, cells_y: int, cells_x: int, rng: np.random.Generator,
                offset=(0.0, 0.0)) -> np.ndarray:
    """Bruit de valeur tuilable dans [0,1]. `offset` (en cellules) permet d'animer."""
    grid = rng.random((cells_y, cells_x))
    ys = (np.arange(h) / h) * cells_y + offset[0]
    xs = (np.arange(w) / w) * cells_x + offset[1]
    y0 = np.floor(ys).astype(int); x0 = np.floor(xs).astype(int)
    fy = _smooth(ys - y0)[:, None]; fx = _smooth(xs - x0)[None, :]
    y0m, y1m = y0 % cells_y, (y0 + 1) % cells_y
    x0m, x1m = x0 % cells_x, (x0 + 1) % cells_x
    a = grid[np.ix_(y0m, x0m)]; b = grid[np.ix_(y0m, x1m)]
    c = grid[np.ix_(y1m, x0m)]; d = grid[np.ix_(y1m, x1m)]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(h: int, w: int, cells_y: int, cells_x: int, seed: int, octaves: int = 5,
        lacunarity: int = 2, gain: float = 0.5, offset=(0.0, 0.0)) -> np.ndarray:
    """Somme fractale de bruits (normalisée [0,1]). Anisotrope si cells_x != cells_y."""
    rng = np.random.default_rng(seed)
    out = np.zeros((h, w)); amp = 1.0; tot = 0.0
    cy, cx = cells_y, cells_x
    for o in range(octaves):
        out += amp * value_noise(h, w, cy, cx, rng, (offset[0] * (o + 1), offset[1] * (o + 1)))
        tot += amp; amp *= gain; cy *= lacunarity; cx *= lacunarity
    return out / tot


def ridged(n: np.ndarray) -> np.ndarray:
    """Transforme un bruit en crêtes fines (filaments / fibres)."""
    return 1.0 - np.abs(n * 2.0 - 1.0)


def warp(field_fn, h: int, w: int, strength: float, seed: int, cells=(4, 4)) -> np.ndarray:
    """Distorsion de domaine : échantillonne field_fn(ys, xs) à des coords déplacées par du bruit.

    field_fn reçoit des coordonnées normalisées [0,1) (tableaux h×w) et renvoie h×w.
    """
    dy = fbm(h, w, cells[0], cells[1], seed, 4) - 0.5
    dx = fbm(h, w, cells[0], cells[1], seed + 101, 4) - 0.5
    ys = (np.arange(h)[:, None] / h + dy * strength) % 1.0
    xs = (np.arange(w)[None, :] / w + dx * strength) % 1.0
    return field_fn(ys, xs)


def sample(img: np.ndarray, ys: np.ndarray, xs: np.ndarray) -> np.ndarray:
    """Échantillonnage bilinéaire tuilable d'une image 2D (coords normalisées)."""
    h, w = img.shape[:2]
    fy = ys * h - 0.5; fx = xs * w - 0.5
    y0 = np.floor(fy).astype(int); x0 = np.floor(fx).astype(int)
    ty = fy - y0; tx = fx - x0
    if img.ndim == 3:
        ty = ty[..., None]; tx = tx[..., None]
    y0m, y1m = y0 % h, (y0 + 1) % h; x0m, x1m = x0 % w, (x0 + 1) % w
    return ((img[y0m, x0m] * (1 - tx) + img[y0m, x1m] * tx) * (1 - ty)
            + (img[y1m, x0m] * (1 - tx) + img[y1m, x1m] * tx) * ty)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)
