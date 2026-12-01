# BIG HIT v1 : premier jeu « pour faire de l'argent » — conception

Date : 2026-12-01. Auteur : session Claude du Mac de Milan. Dépôt : `broussemilan-beep/Roblox-teste-`.

## 1. Intention (le pourquoi)
Milan veut un **premier jeu Roblox qui rapporte** : simple, attirant, assez « viral » pour viser
**~500 joueurs simultanés**, en reprenant **les recettes qui marchent** dans les simulateurs
« lancer loin » (référence étudiée : Launch a Wheel ; aussi Steal an Egg). Ce n'est pas un projet
d'art : c'est un **premier essai commercial**. On sort vite, on mesure, on améliore ou on passe au suivant.

Sources de la démarche (recherche du 01/12) : `GUIDE_MAP_UI_BIGHIT.md` (Drive `bighit/`) et 5 TikToks
de 4stume / dreamspiredev :
- l'idée fait 80 % : **core fantasy en 1 phrase**, **core loop en 3 verbes** ;
- l'algorithme regarde **la rétention J1** et **le temps de jeu par session** (repère : ~50 %) ;
- **ne pas perfectionner** : 1 seule map suffit pour entrer dans l'algorithme, le reste en mises à jour ;
- premiers joueurs = pubs Roblox (~100 € / 10 jours, 25 miniatures) ou série TikTok ; sinon revente.

## 2. Le jeu
- **Core fantasy** : *« Frappe ton sac si fort qu'il atteint la Lune — et bats le record du serveur. »*
  (le moteur a déjà 30 zones, de « Dojo » à « LA LUNE »).
- **Core loop (3 verbes)** : **Frapper** (gagner de la Force) → **Lancer** (jauge, viser le Perfect) →
  **Améliorer** (gants/coups, pets, Renaissance) → relancer plus loin.
- **Ce qui fait partager** : barre de distance commune avec les avatars de tous les joueurs ;
  annonce « record du serveur » à tout le monde ; chaque zone franchie = nouvelle couleur/décor
  (Dojo → Plage → Désert → … → espace → Lune) ; « PERFECT! » spectaculaire (moment à clipper).

### Première minute (onboarding)
1. Apparition face au sac, flèches au sol, carte « ÉTAPE 1 : FRAPPE ! ».
2. ~10 frappes, Force qui monte vite, chiffres qui volent.
3. Premier lancer avant 30 s, Perfect facile (fenêtre élargie par le tutoriel existant).
4. Gain affiché en grand, première amélioration achetée, **météorite gratuite** à ouvrir.

### Argent (Robux)
Gamepasses v1 (déjà gérés par `Achats`) : Force ×2 (`force_x2`), Argent ×2 (`pieces_x2`),
pack de départ (`pack_depart`) ; produits : boosts de Chance serveur, ouverture payante de météorite
(Noyau). Auto-frappe et Zone Perfect élargie : **repoussés** (nouveaux effets de jeu). (Le moteur `Achats`/`Politique` gère déjà reçus et règles d'âge/pays ;
les IDs réels seront créés par Milan sur son compte.)

## 3. Objectifs / non-objectifs / anti-objectifs
- **Objectifs v1** : jouable de bout en bout dans Studio sans erreur rouge ; piste et hub lisibles et
  colorés ; HUD du genre complet (gauche boutons, droite compteurs, bas barre de distance, centre jauge) ;
  2-3 popups (Boutique, Pets, Renaissance) ; tutoriel première minute ; miniature + icône du jeu ;
  publiable par Milan.
- **Non-objectifs v1** : monde 2, nouveaux systèmes de jeu (sauf les compagnons, voulus par Milan), coups spéciaux animés, sons travaillés,
  équilibrage fin, mobile parfait (testé mais pas peaufiné).
- **Anti-objectifs (échec même si « ça marche »)** : copier noms, logos, images ou l'apparence exacte d'un
  jeu existant ; scripts de la boîte à outils non lus ; casser les 3 315 tests ; une UI incohérente écran
  par écran ; un jeu plus beau mais où le premier lancer arrive après 1 minute.

## 4. Contraintes
- Code dans ce dépôt, Rojo (`bighit.project.json`), Luau. Les tests purs restent verts
  (`python3 tests/bighit/tout.py`, exécutable `luau` ou Lune via `LUAU=`).
- Studio sur le Mac de Milan (PC peu puissant autrefois, ici MacBook Air M5) ; Milan teste aussi.
- Visuels **sans ChatGPT** : génération locale (mflux + modèle Z-Image Turbo ou FLUX.2 petit) et
  détourage (rembg) dans `~/imggen`, rien d'autre installé ; **Milan doit valider l'installation**.
- Assets publiés (images, icône) : upload sur le compte de Milan **avec son accord**.
- Le dépôt est **public** aujourd'hui ; Milan veut qu'il soit **privé** (réglage GitHub à faire par lui).

## 5. Approches considérées
1. **Construire sur le moteur BIG HIT existant** (CHOISIE par Milan) : moteur et tests déjà là ; on
   ajoute monde, HUD, visuels, et on fait tourner le collage serveur/client dans Studio.
2. Partir d'un kit « simulateur » de la boutique : visuels immédiats mais risque de scripts malveillants,
   tests perdus, jeu générique.
3. Tout refaire : aucun intérêt, la moitié du travail existe.

### Collection : météorites (Noyaux) et compagnons (pets) — décidé par Milan
- **Les Noyaux restent, mais habillés en « météorites »** (pas des œufs) : roches cosmiques lumineuses,
  fissurées, qui craquent pour donner un **coup spécial** (Technique) ; rang = couleur/aura de la roche.
  Cohérent avec le rêve « jusqu'à la Lune ». Aucun changement des règles du moteur Hatch/Incubation.
- **Nouveau système : compagnons (pets)** qui flottent derrière le joueur et donnent un multiplicateur
  (Force ou distance), obtenus en ouvrant des météorites ou en jalon de zone ; équipement limité
  (ex. 3 slots) ; rareté visible (couleur/aura). Module pur `Compagnons.luau` + tests, branché au profil
  (migration de sauvegarde). Designs : petites créatures cosmiques stylisées (générées, voir visuels).

### Décisions prises à la relecture (choix de la session, à vérifier par Milan)
- **Distance** : une distance **absolue** Dojo → Lune (zone + avancement convertis en mètres) ; c'est
  elle qui alimente la barre commune, le record du serveur et les classements. Chaque lancer se joue
  visuellement sur le tronçon de la zone du joueur.
- **Courbe de progression inchangée** (Renaissance en zone 7) : le bouton Renaissance montre
  « débloqué en zone 7 », pas de popup Renaissance en v1.
- **Pistes Blender d'un autre dépôt : abandonnées pour la v1** ; piste générée par code.
- **Serveur** : ajout de remotes pour diffuser la progression de chaque joueur et le record de session ;
  **2 classements persistants** (meilleure distance de tous les temps, total de frappes) en
  OrderedDataStore.
- **UI à images remplaçables** dès le départ : formes/couleurs provisoires, puis images générées
  branchées sans refaire l'UI.

## 6. Le comment (décidé)
- **Piste générée par code** (ce qui se génère bien) : segments droits, 30 zones = 30 couleurs/décors de
  bord, distance écrite en géant au sol (SurfaceGui), murs bas, « tours » au-delà d'une longueur fixe
  plutôt que piste infinie. Remplace `MondeProto.server.luau`.
- **Hub fait en modules** (ce qui se génère mal) : sac, départ de lancer (flèches au sol), boutique/œufs,
  2 classements 3D ; prix/conditions en BillboardGui vert/rouge.
- **UI** : un seul ModuleScript de style + animations ; police Fredoka One, UIStroke épais, UICorner,
  tailles en Scale, UIAspectRatioConstraint ; chiffres abrégés (7.5K, 1.2M) ; popups qui rebondissent.
- **Visuels générés** : 1 image de référence de style → découpe en éléments (cadres, boutons, icônes,
  œufs, pets) → l'UI n'utilise que ces éléments (méthode « dossier de référence »).
- **Ordre** : (1) faire tourner l'existant dans Studio et corriger, (2) piste, (3) barre de distance +
  compteur central, (4) hub, (5) module UI + HUD, (6) popups, (6b) compagnons, (7) tutoriel, (8) visuels + miniature,
  (9) gamepasses branchés, (10) passe de test complète.

## 7. Laissé au constructeur
Dimensions exactes, palette par zone, choix des décors de bord, mise en page fine, valeurs d'animation,
textes des cartes tutoriel, prompts d'images.
