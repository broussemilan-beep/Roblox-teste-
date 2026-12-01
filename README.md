# Roblox-teste- : prototype jouable de BIG HIT

Petit jeu Roblox : on **frappe un sac** pour gagner de la Force, puis on **charge et relâche au bon moment (Perfect)** pour **lancer le sac le plus loin possible**.
Rien de tout ça n'a encore été lancé dans Roblox Studio : des erreurs sont possibles, et c'est le but de ce dépôt (tester).

## Tester en 2 minutes (sans rien installer d'autre que Roblox Studio)
1. Télécharger **`BigHit_prototype.rbxlx`** (bouton « Download raw file » sur sa page GitHub).
2. L'ouvrir avec **Roblox Studio** (double-clic, ou File > Open from File).
3. Appuyer sur **Play** (F5).
4. Dans le jeu :
   - **FRAPPER** (bouton bleu, ou touche **F**) : donne de la Force (en haut à gauche).
   - **TIRER** (bouton rouge, ou maintenir la barre **Espace**) : la jauge monte puis redescend ; **relâcher quand elle est pleine** (la zone verte devient blanche) = PERFECT. Le sac part le long de la piste, la caméra le suit.
5. Ouvrir la fenêtre **Output** (View > Output) : y a-t-il des lignes **rouges** ? Si oui, les copier.

Sans « accès aux services API » dans Studio, le jeu se lance en **mode test** (aucune sauvegarde, profil neuf à chaque partie) : c'est normal.
Pour R6 (avatar à 6 blocs) : Home > Game Settings > Avatar > Avatar Type : R6 (non obligatoire pour ce test).

## Ce qui est dedans
- `src/BigHit/Shared/Core/` : le moteur du jeu (24 modules en Luau pur : Force, Perfect, Lancer, Noyaux, monstres, sauvegarde, achats, anti-triche...). **3 315 tests** réussis hors de Roblox : `python3 tests/bighit/tout.py`.
- `src/BigHit/Server/` : branchement serveur (`Main.server.luau`, **non testé dans Roblox**) et la piste de test (`MondeProto.server.luau`).
- `src/BigHit/ClientRun/Main.client.luau` : l'interface du prototype (**non testée dans Roblox**).
- `bighit.project.json` : projet Rojo (`rojo build bighit.project.json -o BigHit_prototype.rbxlx` reconstruit le fichier de jeu).

## Limites connues
- Décor : des blocs simples (les vraies pistes sont en cours de travail dans un autre dépôt).
- Pas d'animations ni d'effets des coups spéciaux, pas de sons.
- Les pièces affichées ne sont pas rechargées depuis la sauvegarde.
- La jauge est calée sur l'heure du serveur : un décalage de quelques dizaines de millisecondes est possible (à mesurer).
