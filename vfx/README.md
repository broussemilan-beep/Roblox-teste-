# SlashForge : outil VFX Roblox appuyé sur Blender

Fabrique un **Asset Pack VFX Roblox complet** à partir d'un seul preset JSON, en une commande. Le pack contient :
- textures et flipbooks ;
- meshes OBJ/FBX ;
- rendus et planche de présentation ;
- contrôleur Luau prêt à jouer ;
- place de test.

```
python3 vfx/build.py            # tout (≈ 3 min sur 4 cœurs CPU)
python3 vfx/build.py --quick    # itération rapide (≈ 1 min)
python3 vfx/build.py --quick --only hero   # un seul rendu (≈ 20 s) pour régler le look
python3 tests/vfx/test_slashforge.py       # tests Python (textures, géométrie, timeline, export)
python3 tests/vfx/run_luau.py              # tests Luau purs (nécessite le binaire luau)
```

Prérequis : Blender **4.5 LTS** (`blender` dans le PATH, ou `BLENDER=/chemin`), Python 3 avec numpy et Pillow. Le rendu se fait en Cycles CPU, aucun GPU n'est nécessaire.

## Ce que produit `vfx/out/`

| Fichier | Rôle |
|---|---|
| `V11_SlashEvolution_sheet.png` | planche « Asset Pack » : héros, 6 vues, séquence, silhouettes, couches, meshes, textures, structure, infos |
| `V11_SlashEvolution_hero.png` | rendu héros 1920×1080 |
| `V11_SlashEvolution_anim.gif`, `…_anim_x025.gif` | le **combo animé** (perso R6, 2 slashs enfants, gros slash) à 24 i/s, et au ralenti ×0,25 |
| `V11_SlashCombo_R6.rbxmx` | l'animation R6 du combo (`KeyframeSequence` et marqueurs) |
| `textures/*.png` | 10 textures (bandes peintes tuilables, flipbooks 4×4, sprite), toutes ≤ 1024 px et en puissance de 2 |
| `renders/meshes/*.obj, *.fbx` | `Mesh_Main`, `Mesh_Flow`, `Mesh_Dark` (unités = studs, Y vers le haut) |
| `V11_SlashEvolution.rbxmx` | le pack à glisser dans Studio (ModuleScript + modules) |
| `V11_SlashEvolution_TestPlace.rbxlx` | place de test : sol sombre, Bloom ; **E** ou clic = slash, **R** = ralenti ×0.25 |
| `renders/V11_SlashEvolution.blend` | la scène Blender, ouvrable pour retoucher à la main |

## Studio d'animation R6 (`slashforge/r6.py`)

SlashForge anime aussi le personnage. Le combo **V11** enchaîne garde, petit slash horizontal, petit slash montant (miroir), armé, gros slash et retour en garde, en environ 2,4 s.

- **Rig R6 exact**
  - 6 parties aux tailles Roblox et Motor6D avec les C0/C1 standard.
  - La cinématique est celle du moteur : `Part1 = Part0 · C0 · Transform · C1⁻¹`.
  - Le **même calcul** pose le perso dans Blender et produit l'animation Roblox. Ce que montrent les rendus est ce que l'Animator joue.
- **Chorégraphie en keyframes** (`slash_combo()`)
  - Les angles sont exprimés dans le repère du parent, ce qui est intuitif : `rx` lève le bras devant, `rz` l'écarte.
  - Easings `snap`, `out`, `in`, `inout`.
  - Règles d'animation pro : anticipation, coup sec, hitstop, follow-through.
- **Export `KeyframeSequence`**
  - Cuit à 30 i/s : `vfx/out/V11_SlashCombo_R6.rbxmx`, aussi présent dans le pack (dossier `Animations`).
  - Trois `KeyframeMarker` : `Slash1`, `Slash2`, `BigSlash`.
  - Ils sont placés 0,10 s **avant** l'impact pour que la phase de tracé de la VFX tombe pile sur la frame du coup.
- **VFX enfants** = variantes du même pack (`"variants"` dans le preset) :
  - `ChildA` (échelle 0,62, horizontal) ;
  - `ChildB` (échelle 0,62, **miroir** : le coup part dans l'autre sens) ;
  - `Big`.
  - Les petits slashs n'ont que les couches L1, L2, L4 et L6, vont 1,4× plus vite et secouent moins la caméra.

En jeu :
```lua
Slash.PlayCombo(character)                                   -- animation R6 + VFX déclenchées sur les marqueurs
Slash.PlayCombo(character, { animationId = "rbxassetid://…" }) -- en jeu publié (anim uploadée)
Slash.Play(hrp, { variant = "ChildB" })                       -- une variante seule
Slash.BuildR6Dummy(CFrame.new(0, 3, -14))                     -- mannequin R6 de test
```
Sans `animationId`, `PlayCombo` enregistre la `KeyframeSequence` du pack via `KeyframeSequenceProvider`. **Cela ne marche que dans Studio.** Pour un jeu publié, importe `V11_SlashCombo_R6.rbxmx`, publie l'animation depuis l'Animation Editor et passe son id.

Dans la place de test :
- **E** : combo sur le mannequin R6 ;
- **F** : combo sur ton perso (avatar R6) ;
- **G** : gros slash seul ;
- **R** : ralenti.

## Pipeline de suivi R6 (Drive `gemini_r6`) : intégration et banc Blender

Le pipeline de suivi de pose R6 du Drive (`suivre.py`, `caler3d.py`, modèles `r6_det` / `r6_pose`) est branché sur SlashForge **sans modifier les fichiers du Drive** : les copies servent à l'exécution, rien n'est réécrit là-bas.

**1. Pont mocap.** Une vidéo de référence devient une animation Roblox.
```
python suivre.py  --video ref.mp4 --det-onnx r6_det.onnx --pose-onnx r6_pose.onnx --out-json suivi.json
python caler3d.py --in-json suivi.json --out-json poses3d_r6.json
python3 vfx/tools/mocap.py poses3d_r6.json --name MonCoup --preview
```
- `r6.from_caler3d` convertit chaque rotation de `caler3d` (repère du Torso, Euler Y·X·Z pour le cou, X·Z·Y pour les membres) en `Motor6D.Transform` **exact** : `Rc0ᵀ · E · Rc0`. C'est vérifié par les tests au 1e-9 près.
- La racine est remise droite : la verticale est estimée par le haut moyen du torse sur le clip, puis orientée selon le regard du torse à la première image.
- Un lissage léger (`--nettoyer`) enlève la gigue des détections 2D sans écraser les coups secs.

**2. Banc Blender** (`vfx/tools/banc_blender.py`). Les rendus du combo ont une vérité terrain exacte : 37 points projetés par la vraie caméra. Le banc mesure :
- le détecteur et le modèle de pose, en chaîne complète et en oracle (boîte vraie fournie) ;
- les mêmes images **avec et sans VFX**, ce qui chiffre directement le principal point faible du pipeline (VFX et auras devant le perso) ;
- l'aller-retour complet rendu → 2D → `caler3d` → animation, comparé aux angles vrais ;
- un contrôle sur la 2D exacte.
```
python3 vfx/build.py --banc --out vfx/out_banc
python -I vfx/tools/banc_blender.py --drive-dir <copie locale de gemini_r6> --renders vfx/out_banc/renders
```
Résultats dans `vfx/out/banc/banc_blender.md`.

## Brancher dans Roblox (5 étapes)
1. Ouvre `V11_SlashEvolution_TestPlace.rbxlx`, ou lance `rojo build vfx.project.json -o test.rbxlx`.
2. Importe les 10 PNG de `vfx/out/textures/` (Asset Manager > Bulk Import) et copie leurs ids.
3. Remplis `vfx/assets.json` sur ce modèle : `{"TX_Slash_Strip": "rbxassetid://…", …}`.
4. Lance `python3 vfx/build.py --assets vfx/assets.json`. Cela régénère `src/VFX/SlashEvolution/Config.luau`, le `.rbxmx` et la place.
5. *(Optionnel)* Importe les `.obj` avec le 3D Importer et range-les dans le dossier `Meshes` du ModuleScript. Le contrôleur les utilise alors en plus des Beams.

En jeu :
```lua
local Slash = require(ReplicatedStorage.VFX.V11_SlashEvolution)
Slash.Play(character.HumanoidRootPart)                  -- ~0.95 s
Slash.Play(hrp, { speed = 0.25, onPhase = print })      -- ralenti + phases
Slash.Play(hrp, { shake = false })                      -- sans tremblement / flash
```

## Comment ça marche : les techniques de pro, automatisées

| Couche | Blender (rendu) | Roblox (jeu) |
|---|---|---|
| L1 Lame principale | ruban d'arc en faux (bmesh), `TX_Slash_Strip` | Beams chaînés le long de l'arc (`CurveSize` = 4/3·tan(Δ/4)·r) |
| L2 Matière de feu | faisceau (`bundle`) de N rubans variés | idem, `TextureSpeed` pour faire couler la matière |
| L3 Fibres | rubans fins | Beams fins |
| L4 Soutien sombre | rubans alpha, **devant** le feu | Beams `LightEmission 0`, `ZOffset` supérieur au feu |
| L5 Fumée | rubans de volutes (`TX_Smoke_Strip`) et billboards | Beams alpha et ParticleEmitter Grid4x4 `OneShot` |
| L6 Résidus | éclats peints (16 variantes) et étincelles | ParticleEmitter Grid4x4 `Random`, `Emit()` en rafales |

- **Une seule source de vérité.** `vfx/slashforge/timeline.py` (rendus) et `src/VFX/SlashEvolution/SlashTimeline.luau` (jeu) appliquent les mêmes courbes. Les données passent par `Config.luau`, qui est généré.
- **Peinture vectorielle** (`strokes.py`) : chaque flamme est un trait de Bézier effilé (base épaisse, pointe en aiguille, crochet). Des dizaines de ces traits sont tamponnés sur des bandes tuilables, ce qui donne la matière peinte des VFX anime au lieu d'un bruit générique. Les éclats (atlas 4x4) et la fumée en volutes sont faits de la même façon.
- **Consistance** : un seul cœur chaud (L1) ; une sous-couche de masse (`TX_Mass_Strip`) placée derrière, qui soude les couches en un volume ; des rubans secondaires resserrés contre la lame. La VFX se lit ainsi comme une seule forme, y compris de profil.
- **Glow sélectif** (matériau INK + `core_boost`) : seuls les blancs du cœur dépassent 1 et déclenchent le bloom, le reste garde sa couleur.
- **Lumières de feu** : des lumières le long de l'arc éclairent sol, perso et cheveux. Dans Roblox, ce sont des `PointLight` animées par la timeline (`Config.lights`).
- **Textures de base** (`textures.py`) : bruit tuilable, puis profil d'épines asymétriques (flammes balayées), érosion par seuil (trous déchirés), **postérisation** en aplats, **contour encré** rouge-noir, et enfin rampe de couleurs (gradient map).
- **Style « battlegrounds / TSB »** (par défaut) :
  - matériaux `INK` en alpha-blend avec une émission d'environ 1 (pas de néon), `LightEmission` 0,2 sur les Beams ;
  - bloom limité au fil du tranchant ;
  - timing sec : tracé en ~0,1 s (ease-out expo), **hitstop** de 80 ms à l'impact, flash et tremblement caméra courts, dissipation rapide ;
  - pour un rendu plus « magique », passe les arcs en `"mode": "ADD"` dans le preset.
- **Piège classique** : un feu additif s'ajoute par-dessus tout, y compris les couches sombres. Les épines noires doivent donc être *devant* le feu : `ZOffset` côté Roblox, décalage côté Blender.
- **Pas de défilement UV sur les MeshParts Roblox.** Le tracé progressif passe donc par la `Transparency` des Beams (NumberSequence recalculée à chaque frame). Les meshes, eux, font un balayage en rotation.

## Fichiers
- `vfx/slashforge/` : `noise.py`, `strokes.py`, `textures.py`, `geometry.py`, `timeline.py` (sans Blender) ; `blender_scene.py`, `blender_main.py` (bpy) ; `sheet.py` (planche) ; `roblox.py` (Config, `.rbxmx`, `.rbxlx`).
- `vfx/presets/slash_evolution_v11.json` : **toute** la VFX (arcs, faisceaux, sprites, caméras, rendu). Copie-le pour créer une nouvelle VFX.
- `src/VFX/SlashEvolution/` : `init.luau` (contrôleur), `SlashTimeline.luau`, `ArcMath.luau` (purs, testés), `Config.luau` (généré).
- `src/VFX/Demo/` : scène et script de démo ; `vfx.project.json` : projet Rojo de test.
- `vfx/RECHERCHE.md` : dépôts GitHub explorés et ce qu'on en a tiré.

## Limites connues
- **Le contrôleur Luau n'a pas encore été joué dans Studio.** La timeline et la géométrie sont testées (Python ; spec Luau prête), mais le rendu des Beams et des émetteurs reste à valider à l'œil. Points à vérifier en premier :
  - le sens de `CurveSize1` ;
  - `TextureLength` en mode `Stretch`.
- **Animation R6 :**
  - Les easings sont cuits en images linéaires à 30 i/s : pas d'ambiguïté d'enum, mais un fichier plus lourd.
  - L'anim n'a pas encore été vue dans Studio. Les angles sont validés par les tests de cinématique et par les rendus, mais le ressenti en jeu reste à juger.
- Ids d'assets à `rbxassetid://0` tant que `assets.json` n'est pas rempli.
