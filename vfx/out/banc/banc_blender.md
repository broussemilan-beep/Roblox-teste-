# Banc Blender — pipeline de suivi R6 sur le combo V11

Modèles : `models_onnx/r6_det_int8.onnx`, `models_onnx/r6_pose_int8.onnx`. Vérité terrain exacte (pose connue).

| Mesure | Sans VFX | Avec VFX |
|---|---|---|
| Images | 37 | 37 |
| Rappel détecteur (IoU ≥ 0,5) % | 91.89 | 40.54 |
| Faux positifs / image | 4.22 | 5.27 |
| PCK@0,10 chaîne % | 28.63 | 17.82 |
| PCK@0,05 chaîne % | 8.91 | 5.55 |
| PCK@0,10 oracle (vraie boîte) % | 35.72 | 43.1 |
| PCK@0,05 oracle % | 13.37 | 17.31 |
| 3D (caler3d) depuis la chaîne : erreur médiane ° | 83.54 | 67.77 |
| 3D (caler3d) depuis la chaîne : p90 ° | 145.88 | 155.0 |
| 3D depuis la 2D exacte (contrôle) : erreur médiane ° | 1.04 | 1.04 |
| 3D depuis la 2D exacte (contrôle) : p90 ° | 1.49 | 1.49 |

PCK normalisé par la diagonale de la vraie boîte. « Oracle » = pose estimée dans la vraie boîte (isole le modèle de pose du détecteur). Erreur 3D = angle géodésique par rotule, repère du Torso.
