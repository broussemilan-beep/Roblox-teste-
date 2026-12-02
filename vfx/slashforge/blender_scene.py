"""Partie Blender (bpy) de SlashForge : meshes, matériaux, scène, rendus, export.

S'exécute dans Blender (testé sur 4.5 LTS) :
    blender -b -P vfx/build.py -- --preset vfx/presets/slash_evolution_v11.json
"""
from __future__ import annotations

import math
import os
import random

import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

from . import geometry as G
from . import timeline as TL

# ------------------------------------------------------------------ utils ----

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for c in list(bpy.data.collections):
        bpy.data.collections.remove(c)


def collection(name: str, parent=None):
    col = bpy.data.collections.get(name) or bpy.data.collections.new(name)
    if col.name not in (parent or bpy.context.scene.collection).children:
        (parent or bpy.context.scene.collection).children.link(col)
    return col


def link(obj, col):
    for c in obj.users_collection:
        c.objects.unlink(obj)
    col.objects.link(obj)
    return obj


def load_image(path: str, non_color=False):
    img = bpy.data.images.load(path, check_existing=True)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    return img


def mesh_from_arrays(name, verts, faces, uvs=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], [tuple(f) for f in faces])
    if uvs is not None:
        uvl = me.uv_layers.new(name="UVMap")
        for poly in me.polygons:
            for li, vi in zip(poly.loop_indices, poly.vertices):
                uvl.data[li].uv = tuple(uvs[vi])
    me.validate(); me.update()
    for p in me.polygons:
        p.use_smooth = True
    return me


# --------------------------------------------------------------- matériaux ---
# Chaque matériau VFX expose des entrées pilotées par la timeline :
#   Reveal (0..1, part tracée de l'arc), Erode (0..1), Glow (émission), et UOffset.

def _nodes(mat):
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    return nt, nt.nodes, nt.links


def _value(nodes, name, val, loc):
    n = nodes.new("ShaderNodeValue"); n.name = n.label = name
    n.outputs[0].default_value = val; n.location = loc
    return n


def _math(nodes, links, op, a, b=None, loc=(0, 0), clamp=False):
    n = nodes.new("ShaderNodeMath"); n.operation = op; n.location = loc; n.use_clamp = clamp
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[i].default_value = v
        else:
            links.new(v, n.inputs[i])
    return n.outputs[0]


def vfx_material(name: str, image_path: str, mode: str = "ADD", strength: float = 4.0,
                 u_tiles: float = 1.0, erode_noise_scale: float = 22.0, tint=(1, 1, 1),
                 flip_cell=None, core_boost: float = 0.0):
    """Matériau VFX texturé.

    mode ADD   : feu additif (Transparent + Emission) -> éclaire la scène.
    mode ALPHA : matière sombre en alpha-blend (occulte ce qui est derrière).
    mode INK   : aplat « cel » opaque (alpha-blend, émission ~1 = la couleur de la texture, sans néon).
                 C'est le rendu TSB / battlegrounds : formes nettes, contours encrés, glow minimal.
    flip_cell  : (grille, index) pour afficher une case d'un flipbook.
    """
    mat = bpy.data.materials.new(name)
    mat.blend_method = "BLEND" if hasattr(mat, "blend_method") else None
    nt, nodes, links = _nodes(mat)
    out = nodes.new("ShaderNodeOutputMaterial"); out.location = (1200, 0)
    uv = nodes.new("ShaderNodeUVMap"); uv.location = (-1200, 0)
    sep = nodes.new("ShaderNodeSeparateXYZ"); sep.location = (-1000, 0)
    links.new(uv.outputs["UV"], sep.inputs[0])
    reveal = _value(nodes, "Reveal", 1.0, (-1000, 300))
    erode = _value(nodes, "Erode", 0.0, (-1000, 400))
    glow = _value(nodes, "Glow", 1.0, (-1000, 500))
    uoff = _value(nodes, "UOffset", 0.0, (-1000, 600))
    tail = _value(nodes, "Tail", 0.0, (-1000, 700))      # rétraction de la queue (mort)
    thin = _value(nodes, "Thin", 0.0, (-1000, 800))      # les flammes se consument vers le cœur (mort)
    # coordonnées de texture (défilement U, ou case de flipbook)
    comb = nodes.new("ShaderNodeCombineXYZ"); comb.location = (-700, 0)
    if flip_cell:
        g, idx = flip_cell; r, c = divmod(idx, g)
        x = _math(nodes, links, "MULTIPLY_ADD", sep.outputs[0], 1.0 / g, loc=(-850, 50))
        x.node.inputs[2].default_value = c / g
        y = _math(nodes, links, "MULTIPLY_ADD", sep.outputs[1], 1.0 / g, loc=(-850, -50))
        y.node.inputs[2].default_value = (g - 1 - r) / g
        links.new(x, comb.inputs[0]); links.new(y, comb.inputs[1])
    else:
        links.new(_math(nodes, links, "ADD", sep.outputs[0], uoff.outputs[0], loc=(-850, 50)), comb.inputs[0])
        links.new(sep.outputs[1], comb.inputs[1])
    tex = nodes.new("ShaderNodeTexImage"); tex.location = (-500, 0)
    tex.image = load_image(image_path)
    tex.extension = "CLIP" if flip_cell else "REPEAT"
    tex.interpolation = "Linear"
    links.new(comb.outputs[0], tex.inputs[0])
    alpha = tex.outputs["Alpha"]
    # NAISSANCE / MORT (bandes) — même logique que ArcMath.luau côté Roblox :
    #   s = position le long de l'arc (0 départ, 1 pointe) ; dv = distance au bord intérieur (0 = cœur, 1 = pointes)
    #   tête douce (10 % de l'arc), largeur qui POUSSE derrière la tête (cœur seul -> ruban complet sur 30 %),
    #   queue qui se rétracte (Tail), flammes qui se consument vers le cœur (Thin).
    if not flip_cell:
        s = _math(nodes, links, "DIVIDE", sep.outputs[0], u_tiles, loc=(-700, 300))
        dv = _math(nodes, links, "SUBTRACT", 1.0, sep.outputs[1], loc=(-700, 150))
        d = _math(nodes, links, "SUBTRACT", reveal.outputs[0], s, loc=(-550, 300))
        head = _math(nodes, links, "DIVIDE", d, 0.10, loc=(-400, 300), clamp=True)
        wf = _math(nodes, links, "DIVIDE", d, 0.30, loc=(-400, 220), clamp=True)
        wf = _math(nodes, links, "POWER", wf, 0.6, loc=(-300, 220))
        grow = _math(nodes, links, "SUBTRACT", _math(nodes, links, "MULTIPLY_ADD", wf, 1.0, loc=(-250, 180)), dv, loc=(-200, 180))
        grow.node.inputs[0].links[0].from_node.inputs[2].default_value = 0.12   # le cœur est visible dès le départ
        grow = _math(nodes, links, "MULTIPLY", grow, 14.0, loc=(-120, 180), clamp=True)
        tm = _math(nodes, links, "SUBTRACT", s, tail.outputs[0], loc=(-550, 80))
        tm = _math(nodes, links, "DIVIDE", tm, 0.12, loc=(-400, 80), clamp=True)
        keep = _math(nodes, links, "MULTIPLY_ADD", thin.outputs[0], -1.05, loc=(-550, 0))
        keep.node.inputs[2].default_value = 1.08
        keep = _math(nodes, links, "SUBTRACT", keep, dv, loc=(-400, 0))
        keep = _math(nodes, links, "MULTIPLY", keep, 10.0, loc=(-300, 0), clamp=True)
        m = _math(nodes, links, "MULTIPLY", head, grow, loc=(-250, 300))
        m = _math(nodes, links, "MULTIPLY", m, tm, loc=(-200, 300))
        m = _math(nodes, links, "MULTIPLY", m, keep, loc=(-150, 300))
        alpha = _math(nodes, links, "MULTIPLY", alpha, m, loc=(-100, 250))
    # érosion : seuil sur bruit (dissolution « brûlée »)
    nz = nodes.new("ShaderNodeTexNoise"); nz.location = (-700, -400)
    nz.inputs["Scale"].default_value = erode_noise_scale
    nz.inputs["Detail"].default_value = 6.0
    links.new(uv.outputs["UV"], nz.inputs["Vector"])
    e = _math(nodes, links, "MULTIPLY_ADD", erode.outputs[0], 1.15, loc=(-500, -400))
    e.node.inputs[2].default_value = 0.0
    k = _math(nodes, links, "SUBTRACT", nz.outputs["Fac"], e, loc=(-350, -400))
    k = _math(nodes, links, "MULTIPLY", k, 5.0, loc=(-200, -400))
    k = _math(nodes, links, "ADD", k, 1.0, loc=(-100, -400), clamp=True)
    alpha = _math(nodes, links, "MULTIPLY", alpha, k, loc=(0, 200))
    col = tex.outputs["Color"]
    if tint != (1, 1, 1):
        mix = nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.blend_type = "MULTIPLY"
        mix.inputs[0].default_value = 1.0; mix.location = (-200, 0)
        links.new(col, mix.inputs[6]); mix.inputs[7].default_value = (*tint, 1)
        col = mix.outputs[2]
    transp = nodes.new("ShaderNodeBsdfTransparent"); transp.location = (600, 200)
    em = nodes.new("ShaderNodeEmission"); em.location = (600, 0)
    links.new(col, em.inputs["Color"])
    if mode == "ADD":
        st = _math(nodes, links, "MULTIPLY", alpha, glow.outputs[0], loc=(300, -150))
        st = _math(nodes, links, "MULTIPLY", st, strength, loc=(450, -150))
        links.new(st, em.inputs["Strength"])
        add = nodes.new("ShaderNodeAddShader"); add.location = (900, 0)
        links.new(transp.outputs[0], add.inputs[0]); links.new(em.outputs[0], add.inputs[1])
        links.new(add.outputs[0], out.inputs["Surface"])
    else:  # ALPHA et INK : alpha-blend, la couleur ne s'additionne pas
        st = _math(nodes, links, "MULTIPLY", glow.outputs[0], strength, loc=(450, -150))
        if core_boost > 0:
            # glow SÉLECTIF : seuls les blancs du cœur dépassent 1 (et déclenchent le bloom),
            # le reste garde sa couleur exacte -> pas de néon, mais une lame qui « brûle »
            bw = nodes.new("ShaderNodeRGBToBW"); bw.location = (150, -300)
            links.new(col, bw.inputs[0])
            mr = nodes.new("ShaderNodeMapRange"); mr.location = (300, -300)
            mr.interpolation_type = "SMOOTHSTEP"
            mr.inputs["From Min"].default_value = 0.80; mr.inputs["From Max"].default_value = 0.97
            mr.inputs["To Min"].default_value = 1.0; mr.inputs["To Max"].default_value = 1.0 + core_boost
            links.new(bw.outputs[0], mr.inputs["Value"])
            st = _math(nodes, links, "MULTIPLY", st, mr.outputs[0], loc=(600, -200))
        links.new(st, em.inputs["Strength"])
        mix = nodes.new("ShaderNodeMixShader"); mix.location = (900, 0)
        links.new(alpha, mix.inputs[0])
        links.new(transp.outputs[0], mix.inputs[1]); links.new(em.outputs[0], mix.inputs[2])
        links.new(mix.outputs[0], out.inputs["Surface"])
    mat["vfx_mode"] = mode
    return mat


def set_mat_inputs(mat, **vals):
    for k, v in vals.items():
        n = mat.node_tree.nodes.get(k)
        if n:
            n.outputs[0].default_value = float(v)


def solid_material(name, color, rough=0.6, metal=0.0, emission=None, em_strength=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    b = mat.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emission:
        b.inputs["Emission Color"].default_value = (*emission, 1)
        b.inputs["Emission Strength"].default_value = em_strength
    return mat


def vfx_object_settings(obj):
    """Les couches VFX ne projettent pas d'ombre et ne se voient pas en diffus entre elles."""
    obj.visible_shadow = False
    obj.visible_diffuse = True
    obj.visible_glossy = True


# ------------------------------------------------------------------ stage ----

def build_stage(cfg):
    col = collection("Stage")
    # sol en dalles sombres, légèrement brillant (reflets du feu)
    bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, 0))
    floor = link(bpy.context.object, col); floor.name = "Floor"
    m = bpy.data.materials.new("M_Floor"); m.use_nodes = True
    nt = m.node_tree; N_ = nt.nodes; L_ = nt.links
    b = N_["Principled BSDF"]
    tc = N_.new("ShaderNodeTexCoord")
    br = N_.new("ShaderNodeTexBrick")
    br.inputs["Scale"].default_value = 1.0 / cfg.get("tile_size", 4.0)
    br.offset = 0.0; br.squash = 1.0
    br.inputs["Mortar Size"].default_value = 0.035
    br.inputs["Brick Width"].default_value = 1.0
    br.inputs["Row Height"].default_value = 1.0
    br.inputs["Color1"].default_value = (0.048, 0.044, 0.044, 1)
    br.inputs["Color2"].default_value = (0.036, 0.033, 0.033, 1)
    br.inputs["Mortar"].default_value = (0.012, 0.011, 0.011, 1)
    br.inputs["Bias"].default_value = 0.0
    L_.new(tc.outputs["Object"], br.inputs["Vector"])
    L_.new(br.outputs["Color"], b.inputs["Base Color"])
    rough = N_.new("ShaderNodeMapRange")
    L_.new(br.outputs["Fac"], rough.inputs["Value"])
    rough.inputs["To Min"].default_value = 0.28; rough.inputs["To Max"].default_value = 0.6
    L_.new(rough.outputs[0], b.inputs["Roughness"])
    b.inputs["Specular IOR Level"].default_value = 0.6
    floor.data.materials.append(m)
    # monde : noir chaud très sombre (l'horizon de la ref est gris-brun foncé)
    w = bpy.data.worlds.new("W"); bpy.context.scene.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (*cfg.get("world_color", (0.010, 0.008, 0.008)), 1)
    bg.inputs["Strength"].default_value = 1.0
    # brume volumique légère : fond qui se perd dans le noir + halo autour du feu
    if cfg.get("fog_density", 0) > 0:
        vol = w.node_tree.nodes.new("ShaderNodeVolumeScatter")
        vol.inputs["Density"].default_value = cfg["fog_density"]
        vol.inputs["Color"].default_value = (0.9, 0.85, 0.8, 1)
        w.node_tree.links.new(vol.outputs[0], w.node_tree.nodes["World Output"].inputs["Volume"])
    # lumière de remplissage très faible (lit le perso de dos)
    bpy.ops.object.light_add(type="AREA", location=(4, 10, 12))
    fill = link(bpy.context.object, col); fill.data.energy = cfg.get("fill_energy", 120)
    fill.data.size = 10; fill.data.color = (0.75, 0.8, 1.0)
    fill.rotation_euler = (math.radians(-35), math.radians(15), math.radians(180))
    # lumière de découpe (rim) derrière le perso + petite clé froide : il se lit même hors des flashs
    bpy.ops.object.light_add(type="AREA", location=(-3, 9, 9))
    rim = link(bpy.context.object, col); rim.data.energy = cfg.get("rim_energy", 900); rim.data.size = 4
    rim.data.color = (1.0, 0.85, 0.8)
    rim.rotation_euler = (Vector((0, 0, 3.5)) - rim.location).to_track_quat("-Z", "Y").to_euler()
    bpy.ops.object.light_add(type="AREA", location=(7, -9, 8))
    key = link(bpy.context.object, col); key.data.energy = cfg.get("key_energy", 250); key.data.size = 6
    key.data.color = (0.8, 0.85, 1.0)
    key.rotation_euler = (Vector((0, 0, 3)) - key.location).to_track_quat("-Z", "Y").to_euler()
    return floor


C_R2B = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))   # Roblox -> Blender
C_B2R = C_R2B.inverted()


def r2b(v):
    """Vecteur Roblox (x, y, z) -> Blender (x, -z, y)."""
    return Vector((v[0], -v[2], v[1]))


def build_r6(cfg):
    """Avatar R6 (6 parties aux tailles Roblox) + accessoires (cheveux, X rouge, yeux, katana).

    Chaque partie a son origine au centre de la partie Roblox : on la place ensuite avec
    matrix_world = C_R2B · CFrame_Roblox · C_B2R (voir pose_r6). Les accessoires sont des enfants.
    """
    from . import r6 as R6
    col = collection("Character")
    cloth = solid_material("M_Cloth", (0.035, 0.032, 0.034), 0.55)
    cloth2 = solid_material("M_Cloth2", (0.06, 0.055, 0.058), 0.6)
    skin = solid_material("M_Face", (0.01, 0.01, 0.01), 0.5)
    hair = solid_material("M_Hair", (0.95, 0.95, 0.97), 0.4, 0, (1.0, 0.92, 0.88), 0.12)
    steel = solid_material("M_Blade", (0.6, 0.6, 0.62), 0.2, 1.0)
    edge = solid_material("M_BladeGlow", (1, 0.4, 0.1), 0.3, 0, (1.0, 0.45, 0.08), 25.0)
    accent = solid_material("M_Accent", (0.09, 0.012, 0.012), 0.6)
    mark = solid_material("M_Mark", (0.3, 0.0, 0.0), 0.5, 0, (1.0, 0.06, 0.02), 18.0)
    parts = {}
    mats = {"Torso": cloth, "Left Arm": cloth2, "Right Arm": cloth2, "Left Leg": cloth, "Right Leg": cloth}
    for name, (sx, sy, sz) in R6.PARTS.items():
        if name == "HumanoidRootPart":
            continue
        if name == "Head":
            bpy.ops.mesh.primitive_uv_sphere_add(radius=0.62, segments=24, ring_count=12)
            o = link(bpy.context.object, col); o.scale = (1.0, 1.0, 0.95)
            bpy.ops.object.transform_apply(scale=True); o.data.materials.append(skin)
        else:
            bpy.ops.mesh.primitive_cube_add(size=1)
            o = link(bpy.context.object, col); o.scale = (sx, sz, sy)
            bpy.ops.object.transform_apply(scale=True)
            bev = o.modifiers.new("bev", "BEVEL"); bev.width = 0.06; bev.segments = 2
            o.data.materials.append(mats[name])
        o.name = name; parts[name] = o

    def attach(part, obj, loc_r, rot_euler_b=(0, 0, 0)):
        obj.parent = parts[part]; obj.matrix_parent_inverse = Matrix.Identity(4)
        obj.location = r2b(loc_r); obj.rotation_euler = rot_euler_b
        return obj

    def cube(name, dims_b, mat):
        bpy.ops.mesh.primitive_cube_add(size=1)
        o = link(bpy.context.object, col); o.name = name; o.scale = dims_b
        bpy.ops.object.transform_apply(scale=True); o.data.materials.append(mat)
        return o

    # écharpe + X rouge lumineux sur le torse (face avant = -Z Roblox = +Y Blender) + yeux
    attach("Torso", cube("Scarf", (2.1, 1.15, 0.35), accent), (0, 0.85, 0))
    for sg in (-1, 1):
        attach("Torso", cube(f"MarkX{sg}", (0.14, 0.06, 1.1), mark), (0, 0.1, -0.53), (0, math.radians(38 * sg), 0))
        attach("Head", cube(f"Eye{sg}", (0.2, 0.05, 0.09), mark), (0.24 * sg, 0.05, -0.6))
    # cheveux : pics blancs vers le haut et l'arrière (+Z Roblox)
    rnd = random.Random(cfg.get("seed", 1))
    for i in range(26):
        th = rnd.uniform(0, 2 * math.pi); ph = rnd.uniform(0.15, 1.35)
        d = Vector((math.cos(th) * math.sin(ph), math.sin(th) * math.sin(ph), math.cos(ph)))  # Blender local
        d.y -= 0.25; d.normalize()
        bpy.ops.mesh.primitive_cone_add(vertices=5, radius1=rnd.uniform(0.2, 0.32), depth=rnd.uniform(0.55, 0.95))
        c = link(bpy.context.object, col); c.name = f"Hair{i:02d}"; c.data.materials.append(hair)
        c.parent = parts["Head"]; c.matrix_parent_inverse = Matrix.Identity(4)
        c.location = Vector((0, 0, 0.15)) + d * 0.78
        c.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    # katana : poignée dans la main, lame dans le PROLONGEMENT du bras, inclinée vers l'avant
    # (comme une vraie prise : quand le bras balaie, la lame balaie plus loin au lieu de pointer au ciel)
    from . import r6 as R6
    d_r = Vector(tuple(R6.BLADE_DIR))                             # direction de la lame : MÊME source que swing_fit
    hand = Vector(tuple(R6.HAND))
    q = r2b(d_r).to_track_quat("Y", "Z").to_euler()
    L = R6.BLADE_END - R6.BLADE_START; mid = (R6.BLADE_START + R6.BLADE_END) / 2
    for nm, dims, mat_, off in (("Blade", (0.07, L, 0.24), steel, mid), ("BladeEdge", (0.05, L * 0.98, 0.05), edge, mid),
                                ("Hilt", (0.16, 1.1, 0.16), cloth2, 0.05), ("Guard", (0.45, 0.08, 0.35), accent, 0.42)):
        attach("Right Arm", cube(nm, dims, mat_), tuple(hand + d_r * off), q)
    return parts


def pose_r6(parts, transforms: dict, hrp_r=None):
    """Applique les Motor6D.Transform (dict) au rig : même FK que le moteur Roblox."""
    from . import r6 as R6
    hrp = hrp_r if hrp_r is not None else R6.cf(0, 3, 0)
    world = R6.fk(transforms, hrp)
    for name, o in parts.items():
        o.matrix_world = C_R2B @ Matrix(world[name].tolist()) @ C_B2R
    bpy.context.view_layer.update()


# ------------------------------------------------------------------- VFX ----

# Vitesse d'écoulement de la matière le long de l'arc (répétitions de texture / s), vers la queue.
# Mêmes valeurs que Beam.TextureSpeed côté Roblox (roblox.LAYER_SPEED).
FLOW_SPEED = {"L1_Main": 0.6, "L2_Fire": 1.1, "L3_Fiber": 1.6, "L4_Dark": 0.4}
BOIL_FPS = 12
ON_TWOS = True


swell = TL.swell


class SlashVFX:
    """Construit les 6 couches de la VFX à partir du preset et les pilote dans le temps."""

    def __init__(self, preset: dict, tex: dict, variant: dict | None = None, name: str = "Big"):
        preset = G.apply_variant(preset, variant)
        self.p = preset; self.tex = tex; self.name = name
        self.variant = variant or {}
        self.speed = self.variant.get("speed", 1.0)
        self.start = 0.0                       # instant (s) de déclenchement dans le combo
        self.root = bpy.data.objects.new(f"VFX_Root_{name}", None)
        self.col = collection(f"VFX_{name}")
        self.col.objects.link(self.root)
        self.root.location = Vector(preset["root"]["location"])
        self.root.rotation_euler = Euler([math.radians(a) for a in preset["root"]["rotation_deg"]])
        sc = self.variant.get("scale", 1.0)
        self.root.scale = (sc, sc, sc)
        self.layers: dict[str, list] = {k: [] for k in TL.LAYERS}  # couche -> [(obj, mat, base_scale)]
        self.boil: dict[str, list] = {}           # matériau -> [image, image_b1, image_b2]
        self.main_obj = None; self.main_params = None; self.head = None
        self.meshes: dict[str, list] = {}

    # -- arcs --
    def arc(self, name, layer, params: G.ArcParams, tex_key, mode="ADD", strength=4.0,
            offset=(0, 0, 0), rot=(0, 0, 0), tint=(1, 1, 1), core_boost=0.0):
        v, f, uv = G.arc_ribbon(params)
        me = mesh_from_arrays(name, v, f, uv)
        o = bpy.data.objects.new(name, me); self.col.objects.link(o)
        o.parent = self.root; o.location = offset
        o.rotation_euler = Euler([math.radians(a) for a in rot])
        mat = vfx_material("M_" + name, self.tex[tex_key], mode, strength, params.u_tiles, tint=tint,
                           core_boost=core_boost)
        me.materials.append(mat)
        vfx_object_settings(o)
        o["tris"] = G.tri_count(params); o["arc"] = str(params.to_dict())
        self.layers[layer].append((o, mat, o.scale.copy()))
        variants = [self.tex.get(tex_key + sfx) for sfx in ("", "_b1", "_b2")]
        if all(variants):                              # bouillonnement « sur les deux » (anime)
            self.boil[mat.name] = [load_image(v) for v in variants]
        mat["flow"] = FLOW_SPEED.get(layer, 0.0)
        if layer == "L1_Main" and self.main_obj is None:
            self.main_obj, self.main_params = o, params
        return o

    def build(self):
        P = self.p
        for spec in G.expand_arcs(P):
            prm = G.ArcParams(**spec["params"])
            o = self.arc(spec["name"], spec["layer"], prm, spec["texture"], spec.get("mode", "ADD"),
                         spec.get("strength", 4.0), tuple(spec.get("offset", (0, 0, 0))),
                         tuple(spec.get("rot", (0, 0, 0))), tuple(spec.get("tint", (1, 1, 1))),
                         spec.get("core_boost", 0.0))
            if spec.get("export_as"):
                self.meshes.setdefault(spec["export_as"], []).append(o)
        self._sprites()
        self.fire_lights()
        self._head_flare()
        self._fragments()
        return self

    def _fragments(self):
        """ÉCLATEMENT : à la mort, la matière se brise en morceaux de flamme projetés (au lieu de s'effacer)."""
        self.frags = []
        n = self.p["sprites"].get("fragments", 18)
        if self.main_obj is None or n <= 0 or not self.tex.get("TX_Ember"):
            return
        eg = self.p["sprites"].get("ember_grid", 4)
        mats = [vfx_material(f"M_Frag{i}_{self.name}", self.tex["TX_Ember"], "INK", 1.3, flip_cell=(eg, i))
                for i in range(eg * eg)]
        rnd = random.Random(hash(self.name) % 1000)
        for i in range(n):
            s = rnd.uniform(0.05, 0.95)
            p, tan = G.point_on_arc(self.main_params, s, rnd.uniform(0.1, 0.7))
            base = self.main_obj.matrix_local @ Vector(p)
            radial = Vector((p[0], p[1], 0)).normalized()
            vel = radial * rnd.uniform(5, 11) + Vector(tan) * rnd.uniform(2, 6) + Vector((0, 0, rnd.uniform(1, 4)))
            vel = self.main_obj.matrix_local.to_3x3() @ vel
            o = self._billboard(f"Frag{i:02d}_{self.name}", "L6_Embers", tuple(base), 1.0, rnd.choice(mats),
                                rnd.uniform(0, 6.28))
            self.layers["L6_Embers"].pop()
            o["spin"] = rnd.uniform(0, 6.28)
            self.frags.append((o, base, vel, rnd.uniform(1.2, 2.6), s, rnd.uniform(-9, 9)))

    def _update_fragments(self, t_local: float, tail: float):
        """Chaque fragment se détache quand la queue (mort) atteint sa position, puis vole et rétrécit."""
        for o, base, vel, size, s, spin in getattr(self, "frags", []):
            born = TL.LAYERS["L1_Main"]["tail"][0] + s * (TL.LAYERS["L1_Main"]["tail"][1] - TL.LAYERS["L1_Main"]["tail"][0])
            age = t_local - born
            if age < 0 or age > 0.38:
                o.hide_render = True
                continue
            o.hide_render = False
            drag = (1 - math.exp(-age * 6)) / 6
            o.location = base + vel * drag + Vector((0, 0, -3.0 * age * age))
            k = size * (1 - age / 0.38) ** 0.7 * (1.0 + 0.4 * math.exp(-age * 30))
            o.scale = (k, k, k)
            o["spin"] = o["spin"] + spin * 0.02

    def _head_flare(self):
        """Éclat lumineux qui suit la TÊTE du slash pendant le tracé (la lame « crache » de la lumière)."""
        if self.main_obj is None or not self.tex.get("TX_Spark"):
            return
        mat = vfx_material(f"M_Head_{self.name}", self.tex["TX_Spark"], "ADD", 6.0, flip_cell=(1, 0))
        self.head = self._billboard(f"HeadFlare_{self.name}", "L6_Embers", (0, 0, 0), 1.0, mat)
        self.layers["L6_Embers"].pop()             # piloté à part (pas par la timeline des braises)
        self.head_mat = mat

    def _update_head(self, reveal, t_local):
        if self.head is None:
            return
        on = 0.01 < reveal < 0.995
        late = reveal >= 0.995 and t_local < 0.45   # petit éclat qui s'éteint juste après la fin du tracé
        self.head.hide_render = not (on or late)
        if self.head.hide_render:
            return
        p, _ = G.point_on_arc(self.main_params, min(reveal, 1.0), 0.18)
        self.head.location = self.main_obj.matrix_local @ Vector(p)
        pulse = 1.0 + 0.35 * math.sin(t_local * 70.0)
        k = (4.0 if on else max(0.0, 4.0 * (1 - (t_local - 0.3) / 0.15))) * pulse
        self.head.scale = (k, k, k)

    # -- sprites (embers, étincelles, fumée) en billboards face caméra --
    def _billboard(self, name, layer, loc, size, mat, rot_z=0.0):
        me = bpy.data.meshes.get("BB_quad")
        if me is None:
            me = mesh_from_arrays("BB_quad", [(-.5, 0, -.5), (.5, 0, -.5), (.5, 0, .5), (-.5, 0, .5)], [(0, 1, 2, 3)],
                                  np.array([(0, 0), (1, 0), (1, 1), (0, 1)]))
        o = bpy.data.objects.new(name, me); self.col.objects.link(o)
        o.parent = self.root; o.location = loc; o.scale = (size, size, size)
        o.rotation_euler = (0, rot_z, 0)
        # matériau lié à l'objet (et non au mesh) : un seul quad partagé par tous les sprites
        if not me.materials:
            me.materials.append(None)
        o.material_slots[0].link = "OBJECT"; o.material_slots[0].material = mat
        vfx_object_settings(o)
        self.layers[layer].append((o, mat, o.scale.copy()))
        return o

    def _sprites(self):
        P = self.p; rnd = random.Random(P.get("seed", 7))
        main = G.ArcParams(**P["arcs"][0]["params"])
        eg = P["sprites"].get("ember_grid", 4)
        ember_mats = [vfx_material(f"M_Ember{i}", self.tex["TX_Ember"], P["sprites"].get("ember_mode", "ADD"),
                                   P["sprites"]["ember_strength"], flip_cell=(eg, i)) for i in range(eg * eg)]
        spark_mat = vfx_material("M_Spark", self.tex["TX_Spark"], "ADD", P["sprites"]["spark_strength"], flip_cell=(1, 0))
        smoke_mats = [vfx_material(f"M_Smoke{i}", self.tex["TX_Smoke"], "ALPHA", P["sprites"]["smoke_strength"],
                                   flip_cell=(4, i), tint=(1.0, 0.75, 0.7)) for i in (2, 5, 7, 9)]
        for i in range(P["sprites"]["embers"]):
            s = rnd.uniform(0.0, 1.0)
            t = rnd.uniform(0.4, 3.2)  # au-delà du bord : éclats éjectés vers l'extérieur
            (x, y, z), _ = G.point_on_arc(main, s, t)
            z += rnd.uniform(-1.5, 4.0)
            lo, hi = P["sprites"].get("ember_size", (0.3, 1.0))
            size = rnd.uniform(lo, hi) * (1.25 - 0.5 * s) * (1.6 if rnd.random() < 0.15 else 1.0)
            o = self._billboard(f"Ember{i:02d}", "L6_Embers", (x, y, z), size, rnd.choice(ember_mats), rnd.uniform(0, 6.28))
            o["s"] = s                                  # naissance décalée le long de l'arc (suit la tête)
            o["base"] = (x, y, z)
            o["drift"] = (x * 0.12, y * 0.12, rnd.uniform(0.3, 1.2))   # éjection vers l'extérieur + légère montée
        for i in range(P["sprites"]["sparks"]):
            (x, y, z), _ = G.point_on_arc(main, rnd.uniform(0, 1), rnd.uniform(0.2, 2.0))
            self._billboard(f"Spark{i:02d}", "L6_Embers", (x, y, z + rnd.uniform(-0.5, 2)), rnd.uniform(0.4, 1.0), spark_mat)
        for i in range(P["sprites"]["smoke"]):
            ang = rnd.uniform(0, 2 * math.pi); r = rnd.uniform(3.0, main.radius * 1.3)
            self._billboard(f"Smoke{i:02d}", "L5_Smoke", (r * math.cos(ang), r * math.sin(ang), rnd.uniform(0.5, 3.0)),
                            rnd.uniform(4.0, 8.0), rnd.choice(smoke_mats), rnd.uniform(0, 6.28))

    def fire_lights(self):
        """Lumières de feu le long de l'arc : le feu « éclaire » le sol, le perso, les cheveux.

        Équivalent Roblox : des PointLight sur les attachments de l'arc (Config.lights),
        animées par le glow de la timeline. Indispensable dès qu'on quitte l'additif (INK).
        """
        L = self.p.get("lights")
        if not L:
            return
        main = G.ArcParams(**self.p["arcs"][0]["params"])
        self.lights = []
        for i in range(L["count"]):
            s = (i + 0.5) / L["count"]
            (x, y, z), _ = G.point_on_arc(main, s, L.get("across", 0.35))
            ld = bpy.data.lights.new(f"FireLight{i}", "POINT")
            ld.color = L.get("color", (1.0, 0.36, 0.08)); ld.shadow_soft_size = L.get("radius", 1.2)
            o = bpy.data.objects.new(f"FireLight{i}", ld); self.col.objects.link(o)
            o.parent = self.root; o.location = (x, y, z + L.get("z", 0.5))
            o.visible_camera = False
            self.lights.append((o, s, L["energy"]))

    def face_camera(self, cam):
        """Oriente les billboards vers la caméra (en gardant leur rotation propre)."""
        bpy.context.view_layer.update()
        cam_loc = cam.matrix_world.translation
        extra = [(self.head, None, None)] if getattr(self, "head", None) is not None else []
        extra += [(f[0], None, None) for f in getattr(self, "frags", [])]
        for layer in ("L5_Smoke", "L6_Embers", "_head"):
            for o, _, _ in (extra if layer == "_head" else self.layers[layer]):
                spin = o.get("spin")
                if spin is None:
                    o["spin"] = spin = o.rotation_euler.y
                world = o.matrix_world.translation
                d = (cam_loc - world).normalized()
                q = d.to_track_quat("-Y", "Z")
                mw = q.to_matrix().to_4x4() @ Matrix.Rotation(spin, 4, "Y")
                parent_inv = o.parent.matrix_world.inverted().to_3x3().to_4x4()
                o.rotation_euler = (parent_inv @ mw).to_euler()

    def set_combo_time(self, T: float, only=None):
        """Temps GLOBAL du combo -> temps local de cette VFX (départ + vitesse propres).

        ANIME « SUR LES DEUX » : après le tracé, la VFX n'avance pas en continu, elle saute de dessin en
        dessin à 12 i/s (le tracé, action rapide, reste « en uns »). Le perso reste fluide (anim Roblox).
        """
        dt = T - self.start
        # règle des animateurs : action rapide (le tracé) en « uns », tenue et mort en « deux »
        draw_end = self.variant.get("reveal_curve", [[0.14, 1]])[-1][0]
        if ON_TWOS and dt > draw_end:
            dt = draw_end + math.floor((dt - draw_end) * BOIL_FPS + 1e-6) / BOIL_FPS
        self.set_time(dt * self.speed, only, reveal_real=dt)

    def _alive(self, t_real: float):
        """VIE de la matière : bouillonnement (variante de texture à 12 i/s) + écoulement vers la queue."""
        k = int(max(0.0, t_real) * BOIL_FPS) % 3
        for items in self.layers.values():
            for o, mat, _ in items:
                imgs = self.boil.get(mat.name)
                if imgs:
                    for n in mat.node_tree.nodes:
                        if n.type == "TEX_IMAGE":
                            n.image = imgs[k]
                if mat.get("flow"):
                    set_mat_inputs(mat, UOffset=mat["flow"] * max(0.0, t_real))

    REVEAL_LAG = {"L1_Main": 0.0, "L2_Fire": 0.02, "L3_Fiber": 0.035, "L4_Dark": 0.05}  # le sombre SUIT le feu

    def _curve_reveal(self, layer, t_real):
        """Avancée pilotée par la pointe du sabre (variante « follow ») ; None sinon."""
        curve = self.variant.get("reveal_curve")
        if not curve or layer not in self.REVEAL_LAG:
            return None
        x = t_real - self.REVEAL_LAG[layer]
        ts = [c[0] for c in curve]; ps = [c[1] for c in curve]
        return float(np.interp(x, ts, ps, left=0.0, right=1.0))

    def set_time(self, t: float, only=None, reveal_real=None):
        """Applique l'état de la timeline (TL) à l'instant t (temps local de la VFX)."""
        self._alive(reveal_real if reveal_real is not None else t)
        for layer, items in self.layers.items():
            st = TL.layer_state(layer, t)
            if reveal_real is not None:
                cr = self._curve_reveal(layer, reveal_real)
                if cr is not None:
                    st["reveal"] = cr
                    st["glow"] = TL.glow_of(layer, t, cr, st["erode"])   # sinon : feu « éteint » = masse noire
            if layer == "L1_Main":
                self._update_head(st["reveal"], t)
                self._update_fragments(t, st.get("tail", 0.0))
                if only is not None and "L1_Main" not in only:
                    for f in getattr(self, "frags", []):
                        f[0].hide_render = True
                if only is not None and "L1_Main" not in only and self.head is not None:
                    self.head.hide_render = True
            vis = only is None or layer in only
            if layer == "L1_Main":
                for o, s_, e in getattr(self, "lights", []):
                    head = min(1.0, max(0.0, (st["reveal"] - s_) * 6))
                    o.data.energy = e * head * st["glow"]
                    o.hide_render = not (only is None or "L1_Main" in only) or only is not None
            for o, mat, base in items:
                o.hide_render = not vis
                set_mat_inputs(mat, Reveal=st["reveal"], Erode=st["erode"], Glow=st["glow"],
                               Tail=st.get("tail", 0.0), Thin=st.get("thin", 0.0))
                if layer == "L6_Embers" and "s" in o:
                    # chaque éclat naît quand la tête du slash passe à sa hauteur, grossit en 0,12 s, puis dérive
                    born = TL.LAYERS["L6_Embers"]["draw"][0] + o["s"] * 0.15
                    age = t - born
                    grow = min(1.0, max(0.0, age / 0.12))
                    grow = 1 - (1 - grow) ** 3
                    o.scale = base * grow * (1 - 0.6 * st["erode"])
                    bx, by, bz = o["base"]; dx, dy, dz = o["drift"]
                    a_ = max(0.0, age)
                    o.location = (bx + dx * a_, by + dy * a_, bz + dz * a_)
                    o.hide_render = o.hide_render or grow <= 0.01 or st["erode"] >= 0.999
                elif layer in ("L5_Smoke", "L6_Embers"):
                    k = st["scale"] * (0.15 + 0.85 * min(1.0, st["reveal"] * 1.2))
                    o.scale = base * k
                    o.hide_render = o.hide_render or st["reveal"] <= 0.01
                else:
                    o.scale = base * st["scale"] * swell(t)
                    o.hide_render = o.hide_render or st["reveal"] <= 0.001


def build_dummy(loc=(10.0, 3.0, 0.0), yaw=-110):
    """Mannequin d'essai blanc (comme le « Dummy » de Studio) pour juger l'échelle in-game."""
    col = collection("Dummy")
    root = bpy.data.objects.new("DummyRoot", None); col.objects.link(root)
    white = solid_material("M_Dummy", (0.75, 0.75, 0.75), 0.6)
    parts = [((2, 1, 2), (0, 0, 3)), ((1, 1, 2), (-0.5, 0, 1)), ((1, 1, 2), (0.5, 0, 1)),
             ((1, 1, 2), (-1.5, 0, 3)), ((1, 1, 2), (1.5, 0, 3)), ((1.2, 1.2, 1.2), (0, 0, 4.6))]
    for size, l in parts:
        bpy.ops.mesh.primitive_cube_add(size=1, location=l)
        o = link(bpy.context.object, col); o.scale = size
        bev = o.modifiers.new("bev", "BEVEL"); bev.width = 0.05
        o.data.materials.append(white); o.parent = root
    root.location = loc; root.rotation_euler = (0, 0, math.radians(yaw))
    return col


def mesh_preview_objects(vfx: "SlashVFX", wire_color=(1.0, 0.08, 0.05)):
    """Copies grises (clay) + copies fil de fer des meshes exportables, pour la planche."""
    col = collection("MeshPreview")
    clay = solid_material("M_Clay", (0.55, 0.55, 0.58), 0.35, 0.3)
    wire = solid_material("M_Wire", (0, 0, 0), 1, 0, wire_color, 6.0)
    out = {}
    for name, objs in vfx.meshes.items():
        for kind in ("clay", "wire"):
            for o in objs:
                c = o.copy(); c.data = o.data.copy(); c.parent = vfx.root
                c.matrix_parent_inverse = o.matrix_parent_inverse
                c.data.materials.clear(); c.data.materials.append(clay if kind == "clay" else wire)
                col.objects.link(c); c.hide_render = True
                if kind == "wire":
                    m = c.modifiers.new("wf", "WIREFRAME"); m.thickness = 0.025; m.use_replace = True
                out.setdefault((name, kind), []).append(c)
    return out


# ---------------------------------------------------------------- rendu ----

def setup_render(cfg, w, h, samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 4
    sc.cycles.transparent_max_bounces = 128
    sc.cycles.transmission_bounces = 2
    sc.cycles.diffuse_bounces = 2
    sc.cycles.glossy_bounces = 2
    sc.cycles.volume_bounces = 0
    sc.cycles.volume_step_rate = 4.0
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = False
    sc.view_settings.view_transform = cfg.get("view_transform", "AgX")
    try:
        sc.view_settings.look = cfg.get("look", "AgX - Punchy")
    except TypeError:
        pass
    sc.view_settings.exposure = cfg.get("exposure", 0.0)
    _compositor_glow(cfg)


def _compositor_glow(cfg):
    sc = bpy.context.scene
    sc.use_nodes = True
    nt = sc.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    rl = nt.nodes.new("CompositorNodeRLayers")
    comp = nt.nodes.new("CompositorNodeComposite")
    prev = rl.outputs["Image"]
    for gtype, mix, size, thr in cfg.get("glare", [("FOG_GLOW", 0.0, 9, 0.6), ("BLOOM", 0.0, 8, 0.9)]):
        g = nt.nodes.new("CompositorNodeGlare")
        try:
            g.glare_type = gtype
        except TypeError:
            g.glare_type = "FOG_GLOW"
        for attr, val in (("mix", mix), ("size", size), ("threshold", thr), ("quality", "HIGH")):
            try:
                setattr(g, attr, val)
            except (AttributeError, TypeError):
                pass
        nt.links.new(prev, g.inputs["Image"]); prev = g.outputs["Image"]
    try:  # vignette douce + ombres réchauffées : le « grade » des planches VFX
        cb = nt.nodes.new("CompositorNodeColorBalance")
        cb.correction_method = "LIFT_GAMMA_GAIN"
        cb.lift = (1.0, 0.96, 0.95); cb.gamma = (1.02, 1.0, 0.98); cb.gain = (1.04, 1.0, 0.96)
        nt.links.new(prev, cb.inputs["Image"]); prev = cb.outputs["Image"]
        em = nt.nodes.new("CompositorNodeEllipseMask")
        em.width, em.height = cfg.get("vignette", (0.95, 0.9))
        bl = nt.nodes.new("CompositorNodeBlur"); bl.filter_type = "FAST_GAUSS"
        bl.use_relative = True; bl.factor_x = bl.factor_y = 30.0
        nt.links.new(em.outputs["Mask"], bl.inputs["Image"])
        mr = nt.nodes.new("CompositorNodeMapRange")
        nt.links.new(bl.outputs["Image"], mr.inputs["Value"])
        mr.inputs["To Min"].default_value = cfg.get("vignette_strength", 0.55)
        mx = nt.nodes.new("CompositorNodeMixRGB"); mx.blend_type = "MULTIPLY"
        nt.links.new(prev, mx.inputs[1]); nt.links.new(mr.outputs["Value"], mx.inputs[2])
        prev = mx.outputs["Image"]
    except Exception as e:  # le grade est un bonus : jamais bloquant
        print("[slashforge] grade ignoré :", e)
    try:  # IMPACT FRAME : image en noir et blanc inversé (1-2 images au moment du coup)
        bw = nt.nodes.new("CompositorNodeRGBToBW")
        nt.links.new(prev, bw.inputs[0])
        ramp = nt.nodes.new("CompositorNodeValToRGB")
        ramp.color_ramp.interpolation = "CONSTANT"
        ramp.color_ramp.elements[0].color = (1, 1, 1, 1); ramp.color_ramp.elements[1].position = 0.10
        ramp.color_ramp.elements[1].color = (0, 0, 0, 1)
        nt.links.new(bw.outputs[0], ramp.inputs[0])
        val = nt.nodes.new("CompositorNodeValue"); val.name = val.label = "ImpactMix"
        val.outputs[0].default_value = 0.0
        mixi = nt.nodes.new("CompositorNodeMixRGB"); mixi.name = "ImpactMixNode"
        nt.links.new(val.outputs[0], mixi.inputs[0]); nt.links.new(prev, mixi.inputs[1])
        nt.links.new(ramp.outputs[0], mixi.inputs[2])
        prev = mixi.outputs["Image"]
    except Exception as e:
        print("[slashforge] impact frame ignoré :", e)
    nt.links.new(prev, comp.inputs["Image"])


def set_impact(on: bool):
    nt = bpy.context.scene.node_tree
    n = nt.nodes.get("ImpactMix") if nt else None
    if n:
        n.outputs[0].default_value = 1.0 if on else 0.0


def camera(name, loc, target, lens=35.0):
    cam = bpy.data.objects.get(name)
    if cam is None:
        cam = bpy.data.objects.new(name, bpy.data.cameras.new(name))
        bpy.context.scene.collection.objects.link(cam)
    cam.location = Vector(loc)
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    cam.data.clip_end = 1000
    bpy.context.scene.camera = cam
    return cam


def render_to(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return path


# --------------------------------------------------------------- export ----

def export_meshes(vfx: SlashVFX, out_dir: str) -> dict:
    """Exporte chaque mesh du pack en OBJ (unités = studs, Y vers le haut) et FBX.

    Les objets sont exportés dans leur repère local (sans la transfo du VFX_Root) :
    c'est le contrôleur Roblox qui oriente la VFX autour du personnage.
    """
    os.makedirs(out_dir, exist_ok=True)
    info = {}
    for name, objs in vfx.meshes.items():
        bpy.ops.object.select_all(action="DESELECT")
        tmp = []
        for o in objs:
            c = o.copy(); c.data = o.data.copy(); c.parent = None
            c.matrix_world = Matrix.Translation(o.location) @ Euler(o.rotation_euler).to_matrix().to_4x4()
            c.scale = (1, 1, 1)
            bpy.context.scene.collection.objects.link(c); tmp.append(c)
        bpy.context.view_layer.objects.active = tmp[0]
        for c in tmp:
            c.select_set(True)
        if len(tmp) > 1:
            bpy.ops.object.join()
        j = bpy.context.view_layer.objects.active; j.name = name
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        j.select_set(True)
        tris = sum(len(p.vertices) - 2 for p in j.data.polygons)
        obj_path = os.path.join(out_dir, name + ".obj")
        bpy.ops.wm.obj_export(filepath=obj_path, export_selected_objects=True, export_materials=False,
                              forward_axis="NEGATIVE_Z", up_axis="Y", export_triangulated_mesh=True)
        fbx_path = os.path.join(out_dir, name + ".fbx")
        bpy.ops.export_scene.fbx(filepath=fbx_path, use_selection=True, apply_unit_scale=True,
                                 axis_forward="-Z", axis_up="Y", mesh_smooth_type="FACE")
        bb = [j.matrix_world @ Vector(c) for c in j.bound_box]
        size = [max(v[i] for v in bb) - min(v[i] for v in bb) for i in range(3)]
        ctr = [(max(v[i] for v in bb) + min(v[i] for v in bb)) / 2 for i in range(3)]
        info[name] = dict(obj=obj_path, fbx=fbx_path, tris=tris,
                          size_studs=[round(size[0], 3), round(size[2], 3), round(size[1], 3)],  # X, Y(haut), Z
                          center_roblox=[round(ctr[0], 4), round(ctr[2], 4), round(-ctr[1], 4)])
        bpy.data.objects.remove(j, do_unlink=True)
    return info
