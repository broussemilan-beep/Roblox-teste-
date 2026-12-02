"""Mini-studio d'animation R6 (numpy pur) : rig exact, keyframes, FK, export KeyframeSequence.

Principe repris de l'écosystème Blender <-> Roblox (Cautioned/Blender-Animations-Plugin,
TK-DZ/Roblox-IK-R15) : une animation Roblox = une KeyframeSequence dont chaque Pose.CFrame
est le Motor6D.Transform de l'articulation. On calcule ici EXACTEMENT ce que fait le moteur :

    Part1.CFrame = Part0.CFrame * C0 * Transform * C1:Inverse()

avec les C0/C1 standard d'un rig R6. Le même calcul pilote le rendu Blender et l'export :
ce qu'on voit dans les rendus est ce que l'Animator jouera.

Repère Roblox : X droite, Y haut, -Z avant (LookVector). Angles en degrés.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field
from xml.sax.saxutils import escape

import numpy as np


def cf(x, y, z, *r):
    m = np.eye(4)
    m[:3, 3] = (x, y, z)
    if r:
        m[:3, :3] = np.array(r, float).reshape(3, 3)
    return m


def angles(rx=0.0, ry=0.0, rz=0.0):
    """CFrame.Angles(rx, ry, rz) en degrés (= Rx * Ry * Rz, comme Roblox)."""
    a, b, c = (math.radians(v) for v in (rx, ry, rz))
    X = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
    Y = np.array([[math.cos(b), 0, math.sin(b)], [0, 1, 0], [-math.sin(b), 0, math.cos(b)]])
    Z = np.array([[math.cos(c), -math.sin(c), 0], [math.sin(c), math.cos(c), 0], [0, 0, 1]])
    return X @ Y @ Z


def inv(m):
    r = np.eye(4); R = m[:3, :3]
    r[:3, :3] = R.T; r[:3, 3] = -R.T @ m[:3, 3]
    return r


# --- rig R6 standard (tailles en studs, C0/C1 des Motor6D d'un R6 de Roblox) ---
PARTS = {
    "HumanoidRootPart": (2, 2, 1), "Torso": (2, 2, 1), "Head": (2, 1, 1),
    "Left Arm": (1, 2, 1), "Right Arm": (1, 2, 1), "Left Leg": (1, 2, 1), "Right Leg": (1, 2, 1),
}
_RJ = (-1, 0, 0, 0, 0, 1, 0, 1, 0)
_RS = (0, 0, 1, 0, 1, 0, -1, 0, 0)
_LS = (0, 0, -1, 0, 1, 0, 1, 0, 0)
JOINTS = {  # nom du Motor6D : (Part0, Part1, C0, C1)
    "RootJoint": ("HumanoidRootPart", "Torso", cf(0, 0, 0, *_RJ), cf(0, 0, 0, *_RJ)),
    "Neck": ("Torso", "Head", cf(0, 1, 0, *_RJ), cf(0, -0.5, 0, *_RJ)),
    "Right Shoulder": ("Torso", "Right Arm", cf(1, 0.5, 0, *_RS), cf(-0.5, 0.5, 0, *_RS)),
    "Left Shoulder": ("Torso", "Left Arm", cf(-1, 0.5, 0, *_LS), cf(0.5, 0.5, 0, *_LS)),
    "Right Hip": ("Torso", "Right Leg", cf(1, -1, 0, *_RS), cf(0.5, 1, 0, *_RS)),
    "Left Hip": ("Torso", "Left Leg", cf(-1, -1, 0, *_LS), cf(-0.5, 1, 0, *_LS)),
}
ORDER = ["RootJoint", "Neck", "Right Shoulder", "Left Shoulder", "Right Hip", "Left Hip"]
SHORT = {"Root": "RootJoint", "Neck": "Neck", "RS": "Right Shoulder", "LS": "Left Shoulder",
         "RH": "Right Hip", "LH": "Left Hip"}


def transform_for(joint: str, rx=0.0, ry=0.0, rz=0.0, t=(0.0, 0.0, 0.0)) -> np.ndarray:
    """Transform du Motor6D pour une rotation exprimée dans le repère de Part0 (intuitif).

    Ex. bras : rx > 0 lève le bras vers l'avant, rz > 0 l'écarte vers la droite du perso.
    Pour une rotation R autour du pivot (position de C0) : Transform = Rc0ᵀ · R · Rc0.
    `t` : translation dans le repère de Part0 (sert au RootJoint : accroupi, élan).
    """
    Rc0 = JOINTS[joint][2][:3, :3]
    m = np.eye(4)
    m[:3, :3] = Rc0.T @ angles(rx, ry, rz) @ Rc0
    m[:3, 3] = Rc0.T @ np.array(t, float)
    return m


def fk(transforms: dict, hrp: np.ndarray) -> dict:
    """CFrame monde de chaque partie (cinématique directe, exactement comme le moteur)."""
    world = {"HumanoidRootPart": hrp}
    for j in ORDER:
        p0, p1, c0, c1 = JOINTS[j]
        world[p1] = world[p0] @ c0 @ transforms.get(j, np.eye(4)) @ inv(c1)
    return world


# --------------------------------------------------------------- keyframes --
def _quat(R):
    w = math.sqrt(max(0.0, 1 + R[0, 0] + R[1, 1] + R[2, 2])) / 2
    x = math.copysign(math.sqrt(max(0.0, 1 + R[0, 0] - R[1, 1] - R[2, 2])) / 2, R[2, 1] - R[1, 2])
    y = math.copysign(math.sqrt(max(0.0, 1 - R[0, 0] + R[1, 1] - R[2, 2])) / 2, R[0, 2] - R[2, 0])
    z = math.copysign(math.sqrt(max(0.0, 1 - R[0, 0] - R[1, 1] + R[2, 2])) / 2, R[1, 0] - R[0, 1])
    q = np.array([w, x, y, z]); return q / np.linalg.norm(q)


def _mat(q):
    w, x, y, z = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def _slerp(a, b, t):
    d = float(np.dot(a, b))
    if d < 0:
        b, d = -b, -d
    if d > 0.9995:
        q = a + t * (b - a); return q / np.linalg.norm(q)
    th = math.acos(d)
    return (math.sin((1 - t) * th) * a + math.sin(t * th) * b) / math.sin(th)


EASE = {
    "linear": lambda x: x,
    "out": lambda x: 1 - (1 - x) ** 3,             # coup qui part sec puis freine (slash)
    "in": lambda x: x ** 3,                         # armé qui accélère
    "inout": lambda x: 3 * x * x - 2 * x ** 3,
    "snap": lambda x: 1 - (1 - x) ** 5,             # coup ultra sec (anime / battlegrounds)
}


@dataclass
class Key:
    t: float
    pose: dict                    # {"RS": (rx, ry, rz), "Root": (rx, ry, rz, tx, ty, tz), ...}
    ease: str = "inout"           # easing du segment qui ARRIVE à cette clé
    marker: str | None = None     # KeyframeMarker (déclencheur de VFX)
    transforms: dict | None = None  # Motor6D.Transform déjà calculés (mocap) : prioritaires sur `pose`


@dataclass
class Animation:
    name: str
    keys: list
    fps: int = 30
    loop: bool = False
    meta: dict = field(default_factory=dict)

    @property
    def length(self):
        return self.keys[-1].t

    def _tf(self, key: Key, joint_short: str):
        if key.transforms is not None:
            return key.transforms.get(SHORT[joint_short], np.eye(4))
        v = key.pose.get(joint_short, (0, 0, 0))
        j = SHORT[joint_short]
        return transform_for(j, *v[:3], t=tuple(v[3:6]) if len(v) > 3 else (0, 0, 0))

    def sample(self, t: float) -> dict:
        """Transforms de chaque Motor6D à l'instant t (slerp + easing par segment)."""
        ks = self.keys
        t = min(max(t, ks[0].t), ks[-1].t)
        i = max(0, min(len(ks) - 2, next((k for k in range(len(ks) - 1) if ks[k + 1].t >= t), len(ks) - 2)))
        a, b = ks[i], ks[i + 1]
        u = 0.0 if b.t <= a.t else EASE[b.ease]((t - a.t) / (b.t - a.t))
        out = {}
        for js in SHORT:
            ma, mb = self._tf(a, js), self._tf(b, js)
            q = _slerp(_quat(ma[:3, :3]), _quat(mb[:3, :3]), u)
            m = np.eye(4); m[:3, :3] = _mat(q); m[:3, 3] = ma[:3, 3] + (mb[:3, 3] - ma[:3, 3]) * u
            out[SHORT[js]] = m
        return out

    def markers(self):
        """(temps, nom) des marqueurs, AVANCÉS de la « lead » de leur VFX (voir COMBO_VFX)."""
        lead = {m: l for m, _, l in COMBO_VFX}
        return [(round(k.t - lead.get(k.marker, 0.0), 4), k.marker) for k in self.keys if k.marker]


# ------------------------------------------------------------------ export --
def _cf_xml(name, m):
    p = m[:3, 3]; R = m[:3, :3]
    rs = "".join(f"<R{i}{j}>{R[i, j]:.6f}</R{i}{j}>" for i in range(3) for j in range(3))
    return f'<CoordinateFrame name="{name}"><X>{p[0]:.6f}</X><Y>{p[1]:.6f}</Y><Z>{p[2]:.6f}</Z>{rs}</CoordinateFrame>'


_REF = [0]


def _ref():
    _REF[0] += 1
    return f"RBXKF{_REF[0]:06d}"


def _pose(name, m, children, weight=1.0):
    props = (f'<string name="Name">{escape(name)}</string>{_cf_xml("CFrame", m)}'
             f'<token name="EasingDirection">0</token><token name="EasingStyle">0</token>'
             f'<float name="Weight">{weight}</float>')
    return f'<Item class="Pose" referent="{_ref()}"><Properties>{props}</Properties>{"".join(children)}</Item>'


def keyframe_sequence_item(anim: Animation, priority: int = 2) -> str:
    """KeyframeSequence « cuite » à anim.fps (easing Linear entre images : robuste, sans ambiguïté
    d'enum d'easing). Hiérarchie R6 : HumanoidRootPart > Torso > Head / bras / jambes.
    priority : AnimationPriority (2 = Action).
    """
    frames = []
    n = int(round(anim.length * anim.fps))
    marks = {round(t * anim.fps): name for t, name in anim.markers()}
    for f in range(n + 1):
        t = f / anim.fps
        tr = anim.sample(t)
        limbs = [_pose(p1, tr[j], []) for j in ORDER[1:] for p1 in [JOINTS[j][1]]]
        torso = _pose("Torso", tr["RootJoint"], limbs)
        hrp = _pose("HumanoidRootPart", np.eye(4), [torso], weight=0.0)
        kids = [hrp]
        if f in marks:
            kids.append(f'<Item class="KeyframeMarker" referent="{_ref()}"><Properties>'
                        f'<string name="Name">{escape(marks[f])}</string><string name="Value"></string>'
                        f'</Properties></Item>')
        frames.append(f'<Item class="Keyframe" referent="{_ref()}"><Properties><string name="Name">Keyframe</string>'
                      f'<float name="Time">{t:.5f}</float></Properties>{"".join(kids)}</Item>')
    props = (f'<string name="Name">{escape(anim.name)}</string><bool name="Loop">{str(anim.loop).lower()}</bool>'
             f'<token name="Priority">{priority}</token>')
    return f'<Item class="KeyframeSequence" referent="{_ref()}"><Properties>{props}</Properties>{"".join(frames)}</Item>'


# --------------------------------------------------------- chorégraphie ----
def slash_combo() -> Animation:
    """Combo « V11 » : garde, petit slash horizontal, petit slash montant, gros slash.

    Règles d'animation pro appliquées : anticipation (armé à l'opposé), coup en « snap »
    (ease-out très sec), hitstop (clé tenue juste après l'impact), follow-through
    (le corps continue après la lame), puis retour en garde amorti.
    """
    # Repères : Root (rx, ry, rz, tx, ty, tz) dans le repère du HumanoidRootPart.
    #   rx < 0 = buste penché EN AVANT (dans le coup), tz < 0 = déplacement vers l'avant, ty < 0 = accroupi.
    # Jambes (repère Torso) : rx > 0 = jambe vers l'avant, rx < 0 = jambe en arrière ; garde décalée.
    G = dict(Root=(-4, -15, 0, 0, -0.35, 0), Neck=(4, 12, 0), RS=(35, 0, 18), LS=(18, 0, -14),
             RH=(-14, 0, 6), LH=(18, 0, -6))
    K = [
        Key(0.00, G),
        # --- slash 1 : DIAGONALE DESCENDANTE (haut-droite -> bas-gauche), petit pas en avant
        Key(0.16, dict(Root=(6, 35, 0, 0, -0.4, 0.15), Neck=(0, -20, 0), RS=(160, 0, 35), LS=(30, 0, -30),
                       RH=(-18, 0, 10), LH=(22, 0, -10)), "in"),
        Key(0.26, dict(Root=(-18, -40, 0, 0, -0.6, -0.55), Neck=(8, 25, 0), RS=(55, 0, -62), LS=(10, 0, -50),
                       RH=(-28, 0, 12), LH=(32, 0, -8)), "snap", "Slash1"),
        Key(0.36, dict(Root=(-16, -44, 0, 0, -0.6, -0.6), Neck=(8, 27, 0), RS=(50, 0, -66), LS=(10, 0, -52),
                       RH=(-28, 0, 12), LH=(32, 0, -8)), "linear"),
        # --- slash 2 : DIAGONALE MONTANTE inverse (bas-gauche -> haut-droite), repart d'où A s'est fini
        Key(0.50, dict(Root=(-18, -52, 0, 0, -0.85, -0.6), Neck=(10, 30, 0), RS=(38, 0, -70), LS=(30, 0, -20),
                       RH=(-30, 0, 14), LH=(40, 0, -10)), "in"),
        Key(0.60, dict(Root=(6, 34, 0, 0, -0.2, -1.1), Neck=(-10, -16, 0), RS=(170, 0, 40), LS=(40, 0, -42),
                       RH=(-8, 0, 10), LH=(14, 0, -8)), "snap", "Slash2"),
        Key(0.70, dict(Root=(6, 38, 0, 0, -0.2, -1.15), Neck=(-10, -18, 0), RS=(165, 0, 46), LS=(42, 0, -44),
                       RH=(-8, 0, 10), LH=(14, 0, -8)), "linear"),
        # --- gros slash : SPIN SLASH. Bras tendu sur le côté, lame dans l'axe ; c'est le buste (Root ry)
        #     + l'épaule autour de la verticale (RS ry) qui balaient -> la pointe trace un grand cercle autour du corps
        Key(1.02, dict(Root=(10, 60, 0, 0, -1.0, -0.6), Neck=(-8, -40, 0), RS=(15, -50, 95), LS=(40, 0, -30),
                       RH=(-38, 0, 22), LH=(42, 0, -20)), "inout"),
        Key(1.12, dict(Root=(12, 66, 0, 0, -1.05, -0.5), Neck=(-8, -42, 0), RS=(15, -56, 98), LS=(42, 0, -30),
                       RH=(-40, 0, 24), LH=(44, 0, -22)), "linear"),
        # FENTE pendant le balayage : le corps se jette en avant, buste penché dans le coup
        Key(1.22, dict(Root=(-16, -78, 0, 0, -1.2, -2.6), Neck=(14, 44, 0), RS=(18, 60, 92), LS=(55, 0, -60),
                       RH=(-50, 0, 18), LH=(55, 0, -16)), "snap", "BigSlash"),
        Key(1.32, dict(Root=(-18, -82, 0, 0, -1.25, -2.75), Neck=(14, 46, 0), RS=(18, 64, 90), LS=(55, 0, -64),
                       RH=(-50, 0, 18), LH=(55, 0, -16)), "linear"),   # hitstop : on tient
        Key(1.62, dict(Root=(-10, -92, 0, 0, -1.05, -2.9), Neck=(8, 50, 0), RS=(25, 70, 80), LS=(40, 0, -55),
                       RH=(-42, 0, 16), LH=(46, 0, -14)), "out"),      # follow-through
        Key(2.25, dict(G, Root=(-4, -15, 0, 0, -0.35, -2.9)), "inout"),  # retour en garde, là où la fente l'a mené
    ]
    # Convention Roblox : ry > 0 sur le RootJoint/Neck tourne le perso vers SA GAUCHE.
    # La chorégraphie ci-dessus est écrite « ry > 0 = vers la droite » (plus lisible) : on inverse.
    for k in K:
        k.pose = {j: ((v[0], -v[1]) + tuple(v[2:])) if j in ("Root", "Neck") else v for j, v in k.pose.items()}
    return Animation("V11_SlashCombo_R6", K, meta={"guard": G})


# --- VFX déclenchées par les marqueurs (variants du même Asset Pack) ---
COMBO_VFX = [
    # marqueur, variant, avance (s) : la VFX démarre un peu AVANT l'impact pour que sa phase de tracé
    # (draw ~0.10 s après son début) tombe pile sur la frame du coup
    ("Slash1", "ChildA", 0.10),
    ("Slash2", "ChildB", 0.10),
    ("BigSlash", "Big", 0.10),
]


# ======================================================================================
# Pont avec le pipeline de suivi R6 (Drive : gemini_r6 — suivre.py / caler3d.py)
# ======================================================================================
# Schéma canonique à 37 points clés (identique à caler3d.py : pavé parent + position locale, studs)
KEYPOINTS_37 = [
    ("Neck", "Torso", (0, 1, 0)), ("Left Shoulder", "Torso", (-1, 0.5, 0)), ("Right Shoulder", "Torso", (1, 0.5, 0)),
    ("Left Hip", "Torso", (-1, -1, 0)), ("Right Hip", "Torso", (1, -1, 0)), ("Head Top", "Head", (0, 0.625, 0)),
    ("Torso Center", "Torso", (0, 0, 0)), ("Head Center", "Head", (0, 0, 0)), ("Left Arm Center", "Left Arm", (0, 0, 0)),
    ("Right Arm Center", "Right Arm", (0, 0, 0)), ("Left Leg Center", "Left Leg", (0, 0, 0)),
    ("Right Leg Center", "Right Leg", (0, 0, 0)), ("Torso Bottom", "Torso", (0, -1, 0)),
    ("Torso Front", "Torso", (0, 0, -0.5)), ("Torso Back", "Torso", (0, 0, 0.5)), ("Torso Left", "Torso", (-1, 0, 0)),
    ("Torso Right", "Torso", (1, 0, 0)), ("Head Front", "Head", (0, 0, -0.625)), ("Head Back", "Head", (0, 0, 0.625)),
    ("Head Left", "Head", (-0.625, 0, 0)), ("Head Right", "Head", (0.625, 0, 0)),
] + [(f"{limb} {end}", limb, loc) for limb in ("Left Arm", "Right Arm", "Left Leg", "Right Leg")
     for end, loc in (("Top", (0, 1, 0)), ("Bottom", (0, -1, 0)), ("Front", (0, 0, -0.5)), ("Back", (0, 0, 0.5)))]
CALER_JOINTS = ["Neck", "Left Shoulder", "Right Shoulder", "Left Hip", "Right Hip"]


def keypoints_world(world: dict) -> np.ndarray:
    """37 points clés (repère monde Roblox) à partir des CFrames des parties (sortie de fk)."""
    return np.array([(world[p] @ np.array([*loc, 1.0]))[:3] for _, p, loc in KEYPOINTS_37])


def _rx(a):
    return angles(math.degrees(a), 0, 0)


def _ry(a):
    return angles(0, math.degrees(a), 0)


def _rz(a):
    return angles(0, 0, math.degrees(a))


def caler_joint_matrix(joint: str, ang_rad) -> np.ndarray:
    """Rotation d'une rotule telle que caler3d la définit (repère du Torso) : cou Y·X·Z, membres X·Z·Y."""
    rx, ry, rz = ang_rad
    if joint == "Neck":
        return _ry(ry) @ _rx(rx) @ _rz(rz)
    return _rx(rx) @ _rz(rz) @ _ry(ry)


def transform_from_matrix(joint: str, R: np.ndarray, t=(0.0, 0.0, 0.0)) -> np.ndarray:
    """Comme transform_for, mais à partir d'une matrice de rotation (repère de Part0)."""
    Rc0 = JOINTS[joint][2][:3, :3]
    m = np.eye(4)
    m[:3, :3] = Rc0.T @ R @ Rc0
    m[:3, 3] = Rc0.T @ np.asarray(t, float)
    return m


def _yaw_frame(fwd: np.ndarray) -> np.ndarray:
    """Repère « HumanoidRootPart » : Y monde, regard = direction horizontale fwd (-Z local)."""
    f = np.array([fwd[0], 0.0, fwd[2]])
    if np.linalg.norm(f) < 1e-6:
        f = np.array([0.0, 0.0, -1.0])
    f /= np.linalg.norm(f)
    z = -f; y = np.array([0.0, 1.0, 0.0]); x = np.cross(y, z)
    return np.stack([x, y, z], axis=1)


def from_caler3d(poses3d: dict, track: str | None = None, name: str = "Mocap_R6", upright: bool = True,
                 keep_translation: bool = True, fps_out: int | None = None) -> Animation:
    """poses3d_r6.json (caler3d) -> Animation R6 (Motor6D.Transform exacts, prête pour l'export).

    - rotules : la rotation caler3d (repère du Torso) devient Transform = Rc0ᵀ · E · Rc0 ;
    - racine : caméra OpenCV (x droite, y bas, z avant) -> monde « Roblox » ; si `upright`, on
      redresse la verticale avec le « haut » moyen du torse sur le clip (caméra souvent penchée) ;
      le HumanoidRootPart regarde là où regarde le torse à la 1re image, la translation est relative.
    """
    tracks = poses3d["tracks"]
    tid = track or max(tracks, key=lambda k: tracks[k]["num_frames"])
    frames = tracks[tid]["frames"]
    fps = float(poses3d.get("fps", 30.0))
    M = np.diag([1.0, -1.0, -1.0])                                  # caméra OpenCV -> repère Roblox
    Rw = [M @ np.array(f["root_R_cam"]) for f in frames]
    tw = [M @ np.array(f["root_t_cam"]) for f in frames]
    G = np.eye(3)
    if upright:                                                      # aligne le haut moyen du torse sur +Y
        up = np.mean([R[:, 1] for R in Rw], axis=0); up /= np.linalg.norm(up)
        v = np.cross(up, [0, 1, 0]); s = np.linalg.norm(v); c = float(np.dot(up, [0, 1, 0]))
        if s > 1e-8:
            K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
            G = np.eye(3) + K + K @ K * ((1 - c) / (s * s))
    Rw = [G @ R for R in Rw]; tw = [G @ t for t in tw]
    H = _yaw_frame(Rw[0] @ np.array([0, 0, -1.0]))                  # orientation du HumanoidRootPart
    f0 = frames[0]["frame"]
    keys = []
    for f, R, t in zip(frames, Rw, tw):
        tr = {"RootJoint": transform_from_matrix("RootJoint", H.T @ R,
                                                 H.T @ (t - tw[0]) if keep_translation else (0, 0, 0))}
        for j in CALER_JOINTS:
            tr[j] = transform_from_matrix(j, caler_joint_matrix(j, f["joint_angles_rad"][j]))
        keys.append(Key((f["frame"] - f0) / fps, {}, "linear", transforms=tr))
    return Animation(name, keys, fps=fps_out or int(round(min(fps, 60))), meta={"source": "caler3d", "track": tid})


def animation_to_json(anim: Animation, fps: int | None = None) -> dict:
    """Animation cuite (Transforms 4x4 par image) : format d'échange avec Blender / outils."""
    fps = fps or anim.fps
    n = int(round(anim.length * fps)) + 1
    return {"name": anim.name, "fps": fps, "length": anim.length, "markers": anim.markers(),
            "frames": [{"t": i / fps, "transforms": {j: m.tolist() for j, m in anim.sample(i / fps).items()}}
                       for i in range(n)]}


def animation_from_json(d: dict) -> Animation:
    keys = [Key(f["t"], {}, "linear", transforms={j: np.array(m) for j, m in f["transforms"].items()})
            for f in d["frames"]]
    return Animation(d["name"], keys, fps=d.get("fps", 30))


# ======================================================================================
# VFX qui SUIT le sabre : plan, centre, rayon, angle et sens du coup tirés de la trajectoire
# ======================================================================================
BLADE_DIR = np.array([0.0, -1.0, -0.3]) / np.linalg.norm([0.0, -1.0, -0.3])  # lame dans le prolongement du bras
HAND = np.array([0.0, -1.0, 0.0])
BLADE_START, BLADE_END = 0.45, 4.25                                               # garde -> pointe (studs)


def blade_points(anim: Animation, t: float, hrp=None):
    """(garde, pointe) du sabre en monde Roblox à l'instant t."""
    W = fk(anim.sample(t), hrp if hrp is not None else cf(0, 3, 0))["Right Arm"]
    p = lambda x: (W @ np.array([*(HAND + BLADE_DIR * x), 1.0]))[:3]  # noqa: E731
    return p(BLADE_START), p(BLADE_END)


def swing_fit(anim: Animation, t0: float, t1: float, n: int = 24) -> dict:
    """Plan + cercle qui épousent la trajectoire de la POINTE du sabre entre t0 et t1.

    Renvoie centre, base (u = direction du départ, v = sens du coup, nrm = normale), rayon de la
    pointe et de la garde, et l'angle balayé (positif dans le sens du coup). Repère monde Roblox.
    """
    ts = np.linspace(t0, t1, n)
    tips = np.array([blade_points(anim, t)[1] for t in ts])
    hilts = np.array([blade_points(anim, t)[0] for t in ts])
    c0 = tips.mean(axis=0)
    _, _, Vt = np.linalg.svd(tips - c0)
    nrm = Vt[2]
    e1 = Vt[0]; e2 = np.cross(nrm, e1)
    P = np.stack([(tips - c0) @ e1, (tips - c0) @ e2], axis=1)
    A = np.c_[2 * P, np.ones(len(P))]                                 # cercle (moindres carrés, Kåsa)
    b = (P ** 2).sum(axis=1)
    (cx, cy, k), *_ = np.linalg.lstsq(A, b, rcond=None)
    r_tip = float(np.sqrt(max(k + cx * cx + cy * cy, 1e-6)))
    center = c0 + cx * e1 + cy * e2
    u = tips[0] - center; u -= nrm * (u @ nrm); u /= np.linalg.norm(u)
    v = np.cross(nrm, u)
    ang = np.unwrap(np.arctan2((tips - center) @ v, (tips - center) @ u))
    if ang[-1] - ang[0] < 0:          # normale orientée dans le SENS du coup (angle croissant), quel que soit l'easing
        nrm = -nrm; v = np.cross(nrm, u)
        ang = np.unwrap(np.arctan2((tips - center) @ v, (tips - center) @ u))
    r_hilt = float(np.median(np.linalg.norm((hilts - center) - np.outer((hilts - center) @ nrm, nrm), axis=1)))
    return {"center": center, "u": u, "v": v, "nrm": nrm, "r_tip": r_tip, "r_hilt": r_hilt,
            "span_deg": float(np.degrees(ang[-1] - ang[0])), "tips": tips, "ts": ts,
            "progress": (ang - ang[0]) / max(ang[-1] - ang[0], 1e-6)}


def _euler_xyz_from_matrix(R: np.ndarray):
    """Euler Blender 'XYZ' (degrés) d'une matrice de rotation (R = Rz·Ry·Rx)."""
    sy = -R[2, 0]
    ry = math.asin(max(-1.0, min(1.0, sy)))
    if abs(math.cos(ry)) > 1e-6:
        rx = math.atan2(R[2, 1], R[2, 2]); rz = math.atan2(R[1, 0], R[0, 0])
    else:
        rx = math.atan2(-R[1, 2], R[1, 1]); rz = 0.0
    return [math.degrees(rx), math.degrees(ry), math.degrees(rz)]


def follow_variant(anim: Animation, window, main_params: dict, reach: float = 1.0, base: dict | None = None) -> dict:
    """Variante de VFX calée sur le coup de sabre `window` = (t0, t1).

    - racine = centre du cercle du coup, axes (u, v, normale) -> le plan XY local de l'arc = plan du coup ;
    - angle_map : l'arc principal (angle_start..angle_end) est remappé sur 0..span du sabre (même sens) ;
    - échelle : le bord intérieur de l'arc principal tombe sur la garde, × `reach` (TSB : effets surdimensionnés).
    """
    f = swing_fit(anim, *window)
    C2B = np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]], float)          # Roblox -> Blender
    R_b = C2B @ np.stack([f["u"], f["v"], f["nrm"]], axis=1)
    loc_b = C2B @ f["center"]
    outer = float(main_params["radius"]) * (1 + float(main_params.get("spiral", 0))) + float(main_params["width"]) * 0.55
    scale = max(0.2, f["r_tip"] * reach / outer)   # le bord extérieur de la matière arrive au niveau de la pointe
    v = dict(base or {})
    v.update({"location": [round(float(x), 4) for x in loc_b], "rotation_deg": [round(x, 3) for x in _euler_xyz_from_matrix(R_b)],
              "scale": round(scale, 4), "mirror": False,
              "angle_map": [float(main_params["angle_start"]), float(main_params["angle_end"] - main_params["angle_start"]),
                            0.0, round(f["span_deg"], 3)],
              "_fit": {"r_tip": round(f["r_tip"], 3), "r_hilt": round(f["r_hilt"], 3), "span_deg": round(f["span_deg"], 2)}})
    # avancée du slash = avancée ANGULAIRE de la pointe du sabre (temps relatif au début du coup, en s)
    # -> la tête de la VFX est collée à la lame, quel que soit l'easing de l'animation
    v["reveal_curve"] = [[round(float(t - window[0]), 4), round(float(min(1.0, max(0.0, p))), 4)]
                         for t, p in zip(f["ts"], f["progress"])]
    return v


# fenêtres des coups (début de l'armé fini -> fin du coup) : la VFX est calée dessus
COMBO_SWINGS = {"ChildA": (0.16, 0.28), "ChildB": (0.50, 0.62), "Big": (1.12, 1.26)}


def resolve_variants(preset: dict, anim: Animation | None = None) -> dict:
    """Variantes du preset avec, pour celles marquées `"follow": true`, plan/angles tirés du sabre."""
    anim = anim or slash_combo()
    from .geometry import expand_arcs
    main = next(a for a in expand_arcs(preset) if a["layer"] == "L1_Main")["params"]
    out = {}
    for name, v in preset.get("variants", {}).items():
        if v.get("follow") and name in COMBO_SWINGS:
            out[name] = follow_variant(anim, COMBO_SWINGS[name], main, v.get("reach", 1.0), v)
        else:
            out[name] = dict(v)
    return out
