"""Générateur de textures VFX (numpy + Pillow), utilisable hors Blender.

Chaque texture respecte les contraintes Roblox :
- 1024 px max de côté (Roblox réduit au-delà) ;
- flipbooks en grille 2x2 / 4x4 / 8x8 (ParticleEmitter.FlipbookLayout) ;
- textures de bande tuilables en U (Beam / Trail qui défilent, mesh d'arc).

Le principe « pro » appliqué partout : on fabrique un champ d'intensité en
niveaux de gris (bruit étiré + profil), on l'érode par un seuil (bords déchirés),
puis on le colore par une rampe (gradient map). Une seule rampe = palette cohérente.
"""
from __future__ import annotations

import os
from dataclasses import dataclass

import numpy as np
from PIL import Image

from . import noise as N

# ---------------------------------------------------------------- rampes ----
# (position, (r, g, b)) en sRGB 0..1. Lue de gauche (froid) à droite (chaud).
FIRE_RAMP = [            # style « TSB » : aplats saturés, le blanc est réservé au fil du tranchant
    (0.00, (0.22, 0.00, 0.00)),
    (0.30, (0.62, 0.02, 0.00)),
    (0.50, (0.93, 0.16, 0.02)),
    (0.68, (1.00, 0.42, 0.05)),
    (0.84, (1.00, 0.74, 0.25)),
    (1.00, (1.00, 0.97, 0.85)),
]
INK = (0.10, 0.0, 0.0)    # contour encré rouge-noir
DARK_RAMP = [
    (0.00, (0.02, 0.00, 0.00)),
    (0.55, (0.10, 0.005, 0.00)),
    (0.85, (0.32, 0.02, 0.01)),
    (1.00, (0.75, 0.12, 0.02)),
]
SMOKE_RAMP = [
    (0.00, (0.20, 0.17, 0.17)),
    (1.00, (0.85, 0.80, 0.78)),
]


def gradient_map(x: np.ndarray, ramp) -> np.ndarray:
    pos = np.array([p for p, _ in ramp]); col = np.array([c for _, c in ramp])
    x = np.clip(x, 0, 1)
    return np.stack([np.interp(x, pos, col[:, i]) for i in range(3)], axis=-1)


def erode(a: np.ndarray, r: int, wrap_x: bool = True) -> np.ndarray:
    """Érosion morphologique (min sur un voisinage en losange de rayon r px)."""
    out = a.copy()
    p = np.pad(a, ((r, r), (0 if wrap_x else r, 0 if wrap_x else r)), mode="edge")
    h, w = a.shape
    ox = 0 if wrap_x else r
    for dy in range(-r, r + 1):
        for dx in range(-r + abs(dy), r - abs(dy) + 1):
            sh = p[r + dy:r + dy + h, ox:ox + w]
            if dx:
                sh = np.roll(sh, dx, axis=1)
            out = np.minimum(out, sh)
    return out


def ink(rgb: np.ndarray, a: np.ndarray, px: int = 3, wrap_x=True, color=None) -> np.ndarray:
    """Contour encré : la bande extérieure de la forme passe en rouge-noir (lisibilité anime/TSB)."""
    edge = np.clip(a - erode(a, px, wrap_x), 0, 1)
    return rgb * (1 - edge[..., None]) + np.array(color or INK) * edge[..., None]


def to_rgba8(rgb: np.ndarray, a: np.ndarray) -> np.ndarray:
    out = np.concatenate([np.clip(rgb, 0, 1), np.clip(a, 0, 1)[..., None]], axis=-1)
    return (out * 255 + 0.5).astype(np.uint8)


def save_png(path: str, rgba8: np.ndarray) -> str:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    Image.fromarray(rgba8, "RGBA").save(path, optimize=True)
    return path


# ------------------------------------------------------------- bandes -------
@dataclass
class StripParams:
    width: int = 1024           # U : le long de l'arc (tuilable)
    height: int = 256           # V : 0 = bord d'attaque (cœur chaud), 1 = bord extérieur déchiré
    seed: int = 11
    core_pos: float = 0.16      # position du cœur blanc
    core_width: float = 0.055
    streak_cells: tuple = (14, 5)  # (V, U) : étirement des flammèches le long de l'arc
    tear: float = 0.55          # 0 = bord lisse, 1 = très déchiré
    warp: float = 0.10
    body: float = 0.5           # part de la largeur toujours remplie (avant les pointes)
    ramp: list = None


def _fbm1d(w, cells, seed, octaves=4, phase=0.0):
    return N.fbm(1, w, 1, cells, seed, octaves, offset=(0, phase))[0]


def spikes1d(w: int, count: int, seed: int, height=(0.3, 1.0), width=(0.01, 0.04),
             lean: float = 0.6, power: float = 1.6) -> np.ndarray:
    """Profil d'épines tuilable : pointes asymétriques (penchées dans le sens du mouvement).

    lean > 0 : flanc arrière long, flanc avant court -> flammes « balayées ».
    """
    rng = np.random.default_rng(seed)
    u = np.arange(w) / w
    out = np.zeros(w)
    for _ in range(count):
        c = rng.random(); hgt = rng.uniform(*height); wd = rng.uniform(*width)
        d = (u - c + 0.5) % 1.0 - 0.5                       # distance circulaire signée
        wl, wr = wd * (1 + lean), wd * (1 - lean * 0.7)
        s = np.where(d < 0, 1 + d / wl, 1 - d / wr)
        out = np.maximum(out, hgt * np.clip(s, 0, 1) ** power)
    return out


def posterize(x: np.ndarray, levels: int, soft: float = 0.25) -> np.ndarray:
    """Quantification douce en paliers : le rendu « cel / anime » des pros."""
    s = x * levels
    f = np.floor(s); r = s - f
    return (f + N.smoothstep(0.5 - soft, 0.5 + soft, r)) / levels


def _hard(x, px):
    """Bord net antialiasé (~px pixels de transition)."""
    return np.clip(x / px * 0.5 + 0.5, 0, 1)


def slash_strip(p: StripParams, phase: float = 0.0) -> np.ndarray:
    """Bande de feu principale (L1+L2) : cœur blanc, langues de feu pointues, trous déchirés."""
    h, w = p.height, p.width
    rng_u = np.arange(w)
    v = (np.arange(h) / (h - 1))[:, None] * np.ones((1, w))
    # légère ondulation (les flammes « coulent » le long de l'arc)
    wv = (N.fbm(h, w, 3, 7, p.seed + 7, 3, offset=(0, phase)) - 0.5) * p.warp
    vv = v + wv
    # profil du bord : langues pointues (crêtes de bruit élevées à une puissance)
    t1 = spikes1d(w, 26, p.seed + 1, (0.25, 1.0), (0.015, 0.05), lean=0.7)
    t2 = spikes1d(w, 60, p.seed + 2, (0.1, 0.45), (0.004, 0.012), lean=0.5, power=1.2)
    t1 = np.roll(t1, int(phase * w)); t2 = np.roll(t2, int(phase * w * 1.3))
    edge = (p.body + (1.0 - p.body) * p.tear * np.maximum(t1, t2))[None, :]
    inside = edge - vv
    a = _hard(inside, 2.0 / h)
    # trous / déchirures internes, plus nombreux vers l'extérieur
    holes = N.fbm(h, w, p.streak_cells[0], p.streak_cells[1] * 2, p.seed + 3, 4, offset=(0, phase))
    hthr = 0.15 + 0.5 * N.smoothstep(0.1, 1.0, vv / np.maximum(edge, 1e-3))
    a *= _hard(holes - hthr * 0.62, 2.5 / h)
    # intensité : chaud au bord d'attaque, refroidit vers les pointes
    d = np.clip(inside / np.maximum(edge, 1e-3), 0, 1)
    streak = N.fbm(h, w, p.streak_cells[0], p.streak_cells[1], p.seed, 5, offset=(0, phase))
    core = np.exp(-((vv - p.core_pos) / p.core_width) ** 2)
    inten = 0.2 + 0.62 * d ** 0.7 * (0.5 + 0.65 * streak) + 0.6 * core
    inten = posterize(np.clip(inten, 0, 1), 5, 0.12)
    a = np.maximum(a, _hard(core - 0.5, 0.05))
    a *= N.smoothstep(0.0, 0.02, v)
    rgb = ink(gradient_map(inten, p.ramp or FIRE_RAMP), a, max(2, h // 90))
    return to_rgba8(rgb, a)


def dark_strip(width=1024, height=256, seed=23) -> np.ndarray:
    """L4 : épines sombres (rouge-noir) tranchantes, posées derrière le feu."""
    h, w = height, width
    v = (np.arange(h) / (h - 1))[:, None] * np.ones((1, w))
    vv = v + (N.fbm(h, w, 2, 6, seed + 9, 3) - 0.5) * 0.08
    thorns = spikes1d(w, 22, seed, (0.35, 1.0), (0.006, 0.03), lean=0.8, power=2.2)  # aiguilles
    thorns2 = spikes1d(w, 50, seed + 4, (0.08, 0.35), (0.003, 0.01), lean=0.4)
    edge = (0.12 + 0.8 * np.maximum(thorns, thorns2))[None, :]
    inside = edge - vv
    a = _hard(inside, 2.0 / h)
    holes = N.fbm(h, w, 8, 14, seed + 5, 4)
    a *= _hard(holes - 0.3 * N.smoothstep(0.3, 1, vv / np.maximum(edge, 1e-3)) - 0.05, 2.5 / h)
    rim = 1 - N.smoothstep(0.0, 0.03, inside)               # liseré rouge sur le bord des épines
    base = 0.08 + 0.25 * (1 - v)
    rgb = gradient_map(np.clip(base + 0.75 * rim, 0, 1), DARK_RAMP)
    return to_rgba8(rgb, a * 0.98)


def fiber_strip(width=1024, height=128, seed=31) -> np.ndarray:
    """L3 : fibres / déchirures fines (Trail ou Beam), tuilable en U."""
    h, w = height, width
    v = (np.arange(h) / (h - 1))[:, None] * np.ones((1, w))
    lines = N.ridged(N.fbm(h, w, 20, 2, seed, 4)) ** 6
    gaps = N.smoothstep(0.45, 0.65, N.fbm(h, w, 2, 9, seed + 5, 3))
    env = np.sin(np.pi * v) ** 0.6
    inten = lines * gaps * env
    a = N.smoothstep(0.08, 0.35, inten)
    return to_rgba8(gradient_map(0.35 + 0.65 * inten, FIRE_RAMP), a)


# ---------------------------------------------------------- flipbooks -------
def _cell_coords(n):
    c = (np.arange(n) + 0.5) / n * 2 - 1
    return np.meshgrid(c, c[::-1])  # x, y dans [-1,1], y vers le haut


def flipbook(frames: list[np.ndarray], grid: int) -> np.ndarray:
    cs = frames[0].shape[0]
    sheet = np.zeros((cs * grid, cs * grid, 4), np.uint8)
    for i, f in enumerate(frames[: grid * grid]):
        r, c = divmod(i, grid)
        sheet[r * cs:(r + 1) * cs, c * cs:(c + 1) * cs] = f
    return sheet


def fire_burst_frames(cell=256, count=16, seed=41) -> list[np.ndarray]:
    """TX_Fire_Main (anim) : langue de feu qui jaillit puis se consume (OneShot)."""
    x, y = _cell_coords(cell)
    out = []
    for k in range(count):
        t = k / (count - 1)
        n = N.fbm(cell, cell, 4, 4, seed, 5, offset=(t * 1.5, -t * 0.8))
        r2 = N.ridged(N.fbm(cell, cell, 6, 3, seed + 9, 4, offset=(t, t * 2)))
        # forme de flamme penchée : ellipse étirée en diagonale
        u = (x * 0.8 + y * 0.6); vv = (-x * 0.6 + y * 0.8)
        d = np.sqrt((u / 0.95) ** 2 + (vv / 0.42) ** 2)
        grow = min(1.0, t * 3.0)
        mask = 1 - N.smoothstep(0.35 * grow, 1.0 * grow + 1e-3, d)
        inten = mask * (0.55 * n + 0.6 * r2)
        thr = 0.2 + 0.55 * N.smoothstep(0.35, 1.0, t)  # dissolution
        a = N.smoothstep(thr, thr + 0.02, inten)
        col = gradient_map(posterize(np.clip(inten * 1.25, 0, 1), 4, 0.1), FIRE_RAMP)
        out.append(to_rgba8(ink(col, a, 3, False), a))
    return out


def smoke_frames(cell=256, count=16, seed=53) -> list[np.ndarray]:
    """TX_Smoke (anim) : volute courbe (traînée de fumée en arc) qui s'étire puis se dissipe."""
    x, y = _cell_coords(cell)
    r = np.sqrt(x * x + y * y); th = np.arctan2(y, x)
    out = []
    for k in range(count):
        t = k / (count - 1)
        # coordonnées polaires -> bruit étiré le long de l'arc (volutes)
        n = N.fbm(cell, cell, 3, 3, seed, 5, offset=(t * 0.6, t * 0.3))
        swirl = N.sample(N.fbm(256, 256, 2, 8, seed + 1, 4), (r * 0.9 + t * 0.15) % 1.0, (th / (2 * np.pi)) % 1.0)
        band = np.exp(-((r - (0.55 + 0.2 * t)) / (0.16 + 0.08 * t)) ** 2)
        arc = N.smoothstep(-0.9, 0.6, np.sin(th + 0.6)) * N.smoothstep(-1.0, -0.2, -np.cos(th * 0.5 + 0.4))
        inten = band * arc * (0.35 + 0.9 * swirl) * (0.6 + 0.4 * n)
        a = N.smoothstep(0.15 + 0.35 * t, 0.85, inten) * (1 - t) ** 0.7
        out.append(to_rgba8(gradient_map(0.5 + 0.5 * n, SMOKE_RAMP), a * 0.8))
    return out


def ember_frames(cell=256, seed=67) -> list[np.ndarray]:
    """Résidus : éclats de flamme = mini-slashs (langue courbe, ventre épais, pointe en aiguille).

    4 variantes -> flipbook 2x2 joué en mode Random dans Roblox.
    """
    x, y = _cell_coords(cell)
    rng = np.random.default_rng(seed)
    out = []
    for k in range(4):
        ang = rng.uniform(0, np.pi * 2)
        ca, sa = np.cos(ang), np.sin(ang)
        px, py = x * ca - y * sa, x * sa + y * ca
        u = (px + 0.9) / 1.8                              # 0..1 le long de l'éclat
        bend = rng.uniform(0.5, 0.9) * (1 if k % 2 else -1)
        vc = bend * (u - 0.35) ** 2 - 0.1 * bend           # axe courbe
        wmax = rng.uniform(0.16, 0.24)
        wid = wmax * N.smoothstep(0.0, 0.18, u) * np.clip(1 - u, 0, 1) ** 1.3
        d = np.abs(py - vc) - wid
        side = spikes1d(cell, 5, seed + k, (0.2, 1.0), (0.02, 0.06), lean=0.7)
        ui = np.clip(u * (cell - 1), 0, cell - 1).astype(int)
        d = d - side[ui] * 0.08 * (py - vc > 0)           # épines sur un seul flanc
        a = (1 - N.smoothstep(-0.006, 0.01, d)) * (u > 0) * (u < 1)
        inner = posterize(N.smoothstep(0.0, 0.08, -d), 3, 0.1)
        out.append(to_rgba8(ink(gradient_map(0.42 + 0.45 * inner, FIRE_RAMP), a, 4, False), a))
    return out


def spark_sprite(cell=256) -> np.ndarray:
    """Étincelle en étoile à 4 branches (glow additif)."""
    x, y = _cell_coords(cell)
    r = np.sqrt(x * x + y * y)
    star = 0.012 / (np.abs(x * y) * 6 + 0.012)
    core = np.exp(-(r / 0.12) ** 2)
    inten = np.clip(star * (1 - N.smoothstep(0.2, 1.0, r)) + core, 0, 1)
    return to_rgba8(gradient_map(0.4 + 0.6 * inten, FIRE_RAMP), inten)


# ------------------------------------------------------------- pack ---------
def build_all(out_dir: str, seed: int = 11, strip_params: StripParams | None = None) -> dict:
    """Génère toutes les textures du pack. Renvoie {nom: chemin}."""
    sp = strip_params or StripParams(seed=seed, tear=0.9, body=0.5)
    paths = {}
    paths["TX_Slash_Strip"] = save_png(f"{out_dir}/TX_Slash_Strip.png", slash_strip(sp))
    flow = StripParams(seed=seed + 100, core_pos=0.1, core_width=0.045, tear=0.9,
                       streak_cells=(22, 4), warp=0.14, body=0.35)
    paths["TX_Flow_Strip"] = save_png(f"{out_dir}/TX_Flow_Strip.png", slash_strip(flow))
    paths["TX_Dark_Strip"] = save_png(f"{out_dir}/TX_Dark_Strip.png", dark_strip(seed=seed + 12))
    paths["TX_Decal_Fiber"] = save_png(f"{out_dir}/TX_Decal_Fiber.png", fiber_strip(seed=seed + 20))
    paths["TX_Fire_Main"] = save_png(f"{out_dir}/TX_Fire_Main_4x4.png", flipbook(fire_burst_frames(seed=seed + 30), 4))
    paths["TX_Smoke"] = save_png(f"{out_dir}/TX_Smoke_4x4.png", flipbook(smoke_frames(seed=seed + 42), 4))
    paths["TX_Ember"] = save_png(f"{out_dir}/TX_Ember_2x2.png", flipbook(ember_frames(seed=seed + 56), 2))
    paths["TX_Spark"] = save_png(f"{out_dir}/TX_Spark.png", spark_sprite())
    return paths
