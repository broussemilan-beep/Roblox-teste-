# Recherche GitHub : Blender et VFX Roblox (2 décembre 2026)

Recherche faite via l'API REST GitHub. Les étoiles sont celles du jour. Les lignes marquées ✔ ont été vérifiées en lisant le README.

**À éviter :**
- les résultats « roblox beam » sont surtout des outils de vol de compte (« beaming »), pas de la VFX ;
- les dépôts titrés « Best … 2026 » aux étoiles gonflées ressemblent à des leurres.

## Runtime Roblox
| Dépôt | ★ | Ce qu'on en retient |
|---|---|---|
| vfx-forge/module ✔ | 22 | Module `Emit` du plugin VFX Forge : rafales pilotées par attributs (`EmitCount`, `EmitDelay`). **C'est le modèle des rafales de notre contrôleur.** |
| SamyBlue/Lightning-Beams ✔ | 88 | Beams sur courbes de Bézier et bruit superposé. **Même principe que nos arcs chaînés.** |
| Mqxsyy/Lumina | 30 | système de particules custom avec éditeur de graphes |
| sebasvcx/ViewportStencil | 93 | fissures et trous au sol via ViewportFrame (piste pour un impact au sol) |
| 1nird/roblox-vfx-v2, TabooHarmony/roblox-headless-renderer | 5 / 11 | construction et prévisualisation de VFX sans Studio |
| ShakAsante/vfx-lib, rbxrootx/Spark, VuxSussy/EasyVFX | – | bibliothèques et plugins d'émission |

## Outillage Blender et textures
| Dépôt | ★ | Ce qu'on en retient |
|---|---|---|
| nezuo/roblox-flipbook-packer ✔ | 5 | repack en grilles 2x2, 4x4 ou 8x8 de 1024 px. **Nous générons directement à ces formats.** |
| stylerhall/flipbook-packer ✔ | 19 | atlas Pillow, packing par canaux RGBA |
| shady-poly/Blender-Flipbook-Maker ✔ | 0 | timeline Blender vers flipbook |
| theloneplant/blender-spritesheets, FreezingMoon/Spritify, bgivenb/blender-spritesheet | 269 / 61 / 8 | rendu vers spritesheet |
| PurgatoryMP/Sequenced_Bake | 12 | bake de matériaux procéduraux animés en séquence |
| KomikusAdha/SVFXT, osamalvzx/Epic-Creator-Suite | 0 | add-ons Blender de VFX anime (expérimentaux) |

## Références de technique (autres moteurs)
| Dépôt | ★ | Ce qu'on en retient |
|---|---|---|
| sparklecatta-lang/XSXB-Slash ✔ | 40 | générateur de traînées de lame : corps en croissant, masques d'érosion (cracks, ink, burn) |
| Frxctured/roblox-vfxmith ✔ | 15 | environ 1 200 effets Roblox open source avec les valeurs exactes de chaque couche. **Meilleure source pour copier des réglages pro.** |
| xuwupeng2000/procedural-slash-vfx, gcj2450/ground-slash-vfx-unity | 0 | silhouettes de slash procédurales ; slash au sol en mesh, decal et VFX Graph |
| kanaworksai-hue/kanaworks-sakuga-vfx, MirzaBeig/Anime-Speed-Lines | 40 / 321 | vocabulaire visuel anime (sakuga, lignes de vitesse) |

## Formats de fichiers Roblox
- La référence est rojo-rbx/rbx-dom (Rust) ; pour scripter, Lune.
- Aucune bibliothèque Python mature n'écrit le `.rbxmx`.
- **Notre choix :** écrire un XML minimal (dossiers et scripts) et créer toutes les instances VFX *au runtime* depuis `Config.luau`. Aucune propriété binaire fragile à encoder.

## Contraintes Roblox confirmées (documentation et DevForum)
- **Flipbooks :**
  - `ParticleEmitter.FlipbookLayout` : None, Grid2x2, Grid4x4, Grid8x8 (et Custom, en bêta) ;
  - textures de 8 à 1024 px, en puissance de 2 ;
  - `FlipbookMode` : Loop, OneShot (joue une fois sur la durée de vie, ignore le framerate), PingPong, Random.
- **Meshes :** 20 000 triangles par mesh au maximum.
- **Textures :** viser 1024 px pour la VFX.
- **Pas de défilement UV** sur MeshPart ni SurfaceAppearance. Le défilement passe par Beam/Trail `TextureSpeed`, par Texture `OffsetStudsU` ou par flipbook.
- **Glow :** `LightEmission = 1` (additif) et `LightInfluence = 0`. Pour le style TSB, on **baisse** `LightEmission` vers 0,2 afin de garder les couleurs.

## Animation Blender et Roblox (recherche complémentaire, pour le studio R6)
| Dépôt | ★ | Ce qu'on en retient |
|---|---|---|
| Cautioned/Blender-Animations-Plugin ✔ | 128 | Add-on de référence pour importer et exporter des animations entre Blender et Roblox, avec synchro live par un serveur local et des os vus comme des Motor6D. **Modèle du principe : une animation = une `KeyframeSequence` de `Motor6D.Transform`.** |
| TK-DZ/Roblox-IK-R15 | 28 | rig IK R15 pour Blender, à utiliser avec RbxAnimations |
| Chrrxs/kimodo-r15-retarget | 10 | retarget BVH vers `KeyframeSequence` `.rbxmx` (R15) |
| dillydog580/animate-roblox-characters | 57 | skill d'animation R6/R15 sous Blender, avec rigs authentiques |

**Notre choix :** pas de dépendance à un plugin Studio. `r6.py` refait le rig R6 avec les C0/C1 du moteur, en cinématique directe, et écrit lui-même la `KeyframeSequence`. Le même code pose le rendu Blender, donc rendu et jeu ne peuvent pas diverger.
