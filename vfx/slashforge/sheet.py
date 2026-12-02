"""Planche de présentation « Asset Pack » (Pillow), même mise en page qu'une planche VFX pro :
héros, vues multi-angles, séquence d'animation, silhouettes, décomposition par couches,
meshes + wireframe, textures, structure Roblox, aperçu in-game, infos techniques.
"""
from __future__ import annotations

import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONT_DIR = "/usr/share/fonts/opentype/inter"
RED = (200, 30, 25)
BG = (12, 10, 10)
PANEL = (20, 16, 16)
TXT = (235, 230, 228)
DIM = (170, 160, 158)


def font(size, weight="SemiBold"):
    for path in (f"{FONT_DIR}/Inter-{weight}.otf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"):
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


class Sheet:
    def __init__(self, w=3072, h=2048):
        self.S = w / 1536.0  # on dessine en coordonnées « 1536 × 1024 »
        self.im = Image.new("RGB", (w, h), BG)
        self.d = ImageDraw.Draw(self.im)

    def s(self, *v):
        return [int(round(x * self.S)) for x in v]

    def panel(self, x0, y0, x1, y1, title=None, sub=None):
        self.d.rounded_rectangle(self.s(x0, y0, x1, y1), radius=int(6 * self.S), fill=PANEL,
                                 outline=(95, 20, 18), width=max(1, int(1.2 * self.S)))
        if title:
            f = font(int(15 * self.S), "Bold")
            self.d.text(self.s(x0 + 12, y0 + 10), title, font=f, fill=TXT)
            if sub:
                tw = self.d.textlength(title, font=f)
                self.d.text((self.s(x0 + 12)[0] + tw + 6 * self.S, self.s(0, y0 + 12)[1]), sub,
                            font=font(int(13 * self.S), "Regular"), fill=DIM)

    def image(self, path, x0, y0, x1, y1, label=None, sub=None, fit="cover", border=True):
        X0, Y0, X1, Y1 = self.s(x0, y0, x1, y1)
        W, H = X1 - X0, Y1 - Y0
        im = path if isinstance(path, Image.Image) else Image.open(path)
        im = im.convert("RGBA")
        if fit == "cover":
            r = max(W / im.width, H / im.height)
            im = im.resize((max(1, int(im.width * r)), max(1, int(im.height * r))), Image.LANCZOS)
            l, t = (im.width - W) // 2, (im.height - H) // 2
            im = im.crop((l, t, l + W, t + H))
            self.im.paste(im, (X0, Y0), im)
        else:
            im.thumbnail((W, H), Image.LANCZOS)
            self.im.paste(im, (X0 + (W - im.width) // 2, Y0 + (H - im.height) // 2), im)
        if border:
            self.d.rectangle((X0, Y0, X1, Y1), outline=(60, 50, 48), width=max(1, int(self.S)))
        if label:
            f = font(int(12.5 * self.S), "SemiBold")
            tw = self.d.textlength(label, font=f)
            if sub is None and fit == "cover" and (y1 - y0) > 100:  # étiquette dans l'image (vues)
                self.d.text((X0 + 10 * self.S, Y1 - 24 * self.S), label, font=f, fill=TXT,
                            stroke_width=2, stroke_fill=(0, 0, 0))
            else:
                self.d.text(((X0 + X1 - tw) / 2, Y1 + 6 * self.S), label, font=f, fill=TXT)
                if sub:
                    f2 = font(int(11.5 * self.S), "Regular")
                    sw = self.d.textlength(sub, font=f2)
                    self.d.text(((X0 + X1 - sw) / 2, Y1 + 22 * self.S), sub, font=f2, fill=DIM)

    def text(self, x, y, s, size=13, weight="Regular", fill=TXT):
        self.d.text(self.s(x, y), s, font=font(int(size * self.S), weight), fill=fill)

    def glyph(self, x, y, s, size=26):
        f = font(int(size * self.S), "Bold")
        tw = self.d.textlength(s, font=f)
        X, Y = self.s(x, y)
        self.d.text((X - tw / 2, Y - size * self.S * 0.6), s, font=f, fill=TXT)

    def save(self, path):
        self.im.save(path, quality=92)
        return path


def silhouette(path, threshold=0.10, mode="white"):
    """Lisibilité : tout ce qui brille au-dessus du seuil devient blanc sur noir."""
    a = np.asarray(Image.open(path).convert("RGB")).astype(float) / 255
    lum = a.max(axis=2)
    m = np.clip((lum - threshold) / 0.08, 0, 1)
    if mode == "detail":   # garde les valeurs internes (matière / détails)
        m = m * np.clip(0.35 + lum * 1.2, 0, 1)
    img = Image.fromarray((m * 255).astype(np.uint8), "L").convert("RGB")
    return img


def on_black(path):
    im = Image.open(path).convert("RGBA")
    bg = Image.new("RGBA", im.size, (6, 5, 5, 255)); bg.alpha_composite(im)
    return bg


def texture_tile(path, size=(400, 400), bg=(8, 6, 6)):
    im = Image.open(path).convert("RGBA")
    canvas = Image.new("RGBA", im.size, bg + (255,))
    canvas.alpha_composite(im)
    return canvas


def flipbook_strip(path, grid, count=10, cell=128, bg=(8, 6, 6)):
    im = Image.open(path).convert("RGBA")
    cw = im.width // grid
    frames = []
    idx = np.linspace(0, grid * grid - 1, count).astype(int)
    for i in idx:
        r, c = divmod(int(i), grid)
        f = im.crop((c * cw, r * cw, (c + 1) * cw, (r + 1) * cw)).resize((cell, cell), Image.LANCZOS)
        bgim = Image.new("RGBA", f.size, bg + (255,)); bgim.alpha_composite(f); frames.append(bgim)
    strip = Image.new("RGBA", (cell * count + 6 * (count - 1), cell), (0, 0, 0, 0))
    for k, f in enumerate(frames):
        strip.paste(f, (k * (cell + 6), 0))
    return strip


def compose(shots: dict, tex: dict, meshes: dict, stats: dict, title: str, out_path: str) -> str:
    S = Sheet()
    sh = lambda k: shots[k]  # noqa: E731
    # -- en-tête + héros
    S.text(14, 8, title, 30, "Bold")
    tw = S.d.textlength(title, font=font(int(30 * S.S), "Bold")) / S.S
    S.d.rounded_rectangle(S.s(30 + tw, 10, 30 + tw + 210, 42), radius=int(5 * S.S), fill=(150, 15, 12))
    S.text(40 + tw, 13, "ASSET PACK (Roblox)", 19, "Bold")
    S.text(14, 46, "VFX Tranchant Évolutif – généré par SlashForge (Blender 4.5 LTS + Python)", 14, "Medium", DIM)
    S.image(sh("hero"), 0, 66, 815, 398, border=False)
    # -- vues multi-angles
    S.panel(822, 4, 1532, 396, "Vues Multi-Angles (In-Engine)")
    views = [("view_front", "Vue Avant"), ("view_back", "Vue Arrière"), ("view_left", "Vue Gauche"),
             ("view_right", "Vue Droite"), ("view_top", "Vue Dessus"), ("view_bottom", "Vue Dessous")]
    for i, (k, lab) in enumerate(views):
        r, c = divmod(i, 3)
        x0 = 836 + c * 233; y0 = 40 + r * 177
        S.image(sh(k), x0, y0, x0 + 222, y0 + 165, lab)
    # -- séquence
    S.panel(6, 402, 960, 560, "Combo Animé R6", "(2 slashs enfants → gros slash · ~2.25s)")
    seq = [("seq_1", "1 · Slash enfant A", "(0.26s)"), ("seq_2", "2 · Slash enfant B", "(0.60s)"),
           ("seq_3", "3 · Armé + recul", "(1.05s)"), ("seq_4", "4 · Fente + Gros Slash", "(1.22s)"),
           ("seq_5", "5 · Follow-through", "(1.55s)")]
    for i, (k, lab, sub) in enumerate(seq):
        x0 = 14 + i * 188
        S.image(sh(k), x0, 430, x0 + 172, 515, lab, sub)
        if i < 4:
            S.glyph(x0 + 180, 474, "›", 22)
    # -- silhouettes
    S.panel(968, 402, 1532, 560, "Silhouettes (Lisibilité)")
    sil = [("sil_main", "Silhouette Principale", "white"), ("sil_mid", "+ Matière / Détails", "detail"),
           ("sil_all", "Silhouette Finale", "detail")]
    for i, (k, lab, mode) in enumerate(sil):
        x0 = 984 + i * 185
        S.image(silhouette(sh(k), mode=mode), x0, 428, x0 + 160, 515, lab, "")
        if i < 2:
            S.glyph(x0 + 172, 474, "›", 22)
    # -- couches
    S.panel(6, 566, 1532, 714, "Décomposition par Couches (Assets séparés)")
    lay = [("layer_L1", "L1. Lame Principale", "(Beam / Mesh)"), ("layer_L2", "L2. Matière de Feu", "(Texture Animée)"),
           ("layer_L3", "L3. Déchirures / Fibres", "(Beam / Trail)"), ("layer_L4", "L4. Soutien Sombre", "(Encre peinte)"),
           ("layer_L5", "L5. Fumée / Volume", "(Particules)"), ("layer_L6", "L6. Résidus / Étincelles", "(Particules)")]
    for i, (k, lab, sub) in enumerate(lay):
        x0 = 16 + i * 196
        S.image(sh(k), x0, 592, x0 + 170, 668, lab, sub)
        S.glyph(x0 + 183, 630, "=" if i == 5 else "+", 22)
    S.image(sh("layer_all"), 1205, 584, 1520, 676, "Rendu Composé", "")
    # -- meshes
    S.panel(6, 720, 512, 1000, "Meshes (Aperçus & Wireframe)")
    ms = [("mesh_Mesh_Main", "Mesh_Main"), ("mesh_Mesh_Flow", "Mesh_Flow"), ("mesh_Mesh_Dark", "Mesh_Dark"),
          ("mesh_wire", "Wireframe")]
    for i, (k, lab) in enumerate(ms):
        x0 = 16 + i * 123
        tris = meshes.get(lab, {}).get("tris")
        sub = f"({tris:,} tris)".replace(",", " ") if tris else "(Combiné)"
        S.image(on_black(sh(k)), x0, 752, x0 + 115, 930, lab, sub)
    # -- textures
    S.panel(518, 720, 918, 1000, "Textures (Spritesheet & Variations)")
    txs = ["TX_Slash_Strip", "TX_Mass_Strip", "TX_Dark_Strip", "TX_Ember"]
    for i, k in enumerate(txs):
        x0 = 530 + i * 96
        S.image(texture_tile(tex[k]), x0, 752, x0 + 90, 842, None, fit="cover")
    S.image(flipbook_strip(tex["TX_Fire_Main"], 4, 8), 530, 868, 908, 930, "Spritesheet 4×4 (16 frames) – Matière de feu", "",
            fit="contain", border=False)
    # -- structure
    S.panel(924, 720, 1148, 1000, "Structure Roblox (Asset Pack)")
    tree = ["+ V11_SlashEvolution (ModuleScript)", "   + Meshes", "       Mesh_Main  .obj/.fbx",
            "       Mesh_Flow · Mesh_Dark", "   + Textures", "       TX_Slash_Strip / Flow", "       TX_Fire_Main (4×4 anim)",
            "       TX_Mass / Smoke_Strip", "       TX_Ember (4×4 random)", "   + Animations", "       V11_SlashCombo_R6", "   + Modules", "       Config (généré)",
            "       SlashTimeline · ArcMath", "   + ParticleEmitters", "       Embers · Sparks · Smoke · FireBurst"]
    for i, line in enumerate(tree):
        S.text(934, 746 + i * 15.2, line, 10.5, "Medium" if "+ " in line else "Regular", TXT if "+ " in line else DIM)
    # -- in-game + infos
    S.panel(1154, 720, 1532, 900, "Aperçu In-Game (Échelle Réelle)")
    S.image(sh("ingame"), 1166, 748, 1520, 890, border=False)
    S.panel(1154, 906, 1532, 1000, "Informations Techniques")
    info = [("Durée Totale", f"~ {stats['duration']}s"), ("Triangles (Total)", f"~ {stats['tris']:,} tris".replace(",", " ")),
            ("Draw Calls", f"~ {stats['draws']}"), ("Particules", f"~ {stats['emitters']} émetteurs"),
            ("Textures", "10 × ≤1024² (peintes)"), ("Compatibilité", "Roblox (R6 / R15)")]
    for i, (k, v) in enumerate(info):
        r, c = divmod(i, 3)
        S.text(1166 + c * 122, 932 + r * 32, k, 11, "SemiBold")
        S.text(1166 + c * 122, 946 + r * 32, v, 10.5, "Regular", DIM)
    return S.save(out_path)
