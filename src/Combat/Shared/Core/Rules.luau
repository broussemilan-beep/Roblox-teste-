--!nonstrict
-- Règles figées du combat (dossier v24 + décisions de Milan du 14-18/11/2026). Aucune dépendance Roblox : testable hors Studio.
-- Les valeurs marquées (prov.) sont des hypothèses à confirmer à l'équilibrage ou par Milan.
local Rules = {
	DT = 1 / 60, -- pas fixe du serveur

	-- Défense (v24)
	PARRY_WINDOW = 0.15, PARRY_STUN = 0.9,
	PARRY_SPAM_WITHIN = 0.5, PARRY_WINDOW_SPAM = 0.05, -- anti-spam (veille Sekiro, 27/11) : relever la garde moins de 0,5 s après l'avoir baissée ne donne qu'une fenêtre de parade de 0,05 s
	DODGE_CHARGES = 2, DODGE_WINDOW = 0.12,
	DODGE_REGEN_DMG = 6,       -- veille JJS 27/11 : +1 charge d'esquive parfaite par 6 PV infligés OU subis (jamais en restant passif) ; 0 = désactivé
	BLOCK_SLOW = 0.25, BLOCK_SLOW_CAP = 0.5, -- veille JJS 27/11 : un coup BLOQUÉ retarde le reste du combo de l'attaquant de 0,25 s (0,5 s au plus par action) pour qu'on puisse le punir ; 0 = désactivé
	RIPOSTE_WINDOW = 0.5, RIPOSTE_AFTER_PARRY = 2, RIPOSTE_AFTER_DODGE = 1, RIPOSTE_FAST = 0.12, RIPOSTE_FAST_MUL = 1.3,
	LATENCY_SLACK_CAP = 0.06, -- tolérance de latence ajoutée aux fenêtres de parade et d'esquive, plafonnée (anti-abus)
	CLASH_WINDOW = 0.10, CLASH_PUSH = 3.0, CLASH_STUN = 0.25,
	GUARD_REDUCTION = 0.85, GUARD_ARC_DEG = 160, GUARD_BREAK_HITS = 5, GUARD_BREAK_STUN = 1.4, GUARD_WALK = 8,

	-- Déplacement (v24)
	DASH_CHARGES = 2, DASH_RECHARGE = 3.0, DASH_DIST = 13.0, DASH_DIST_FORWARD = 18.0, DASH_TIME = 0.2, -- dash avant 18 studs (Milan, 27/11) ; latéral et arrière 13
	 DASH_RECOVERY = 0.25,
	SPRINT_AFTER = 1.0, SPRINT_SPEED = 28, COMBAT_TAG = 3.0, -- course HORS COMBAT (27/11) : après 1 s de marche sans combat depuis 3 s, on court à 28 studs/s ; frapper, encaisser ou garder l'arrête
	RESPAWN_SAFE = 30, -- arène ouverte : on revient au point de départ SÛR (aucun ennemi à moins de 30 studs) le plus proche de l'action
	DASH_STRIKE_BONUS = 2.0, BACKSTEP_BAN = 1.5, GETUP_ROLL_WINDOW = 0.18,
	JUMP_V0 = 50, GRAVITY = 196.2,

	-- Combat (v24 ; arènes réelles du jeu : environ 118 x 120 studs, murs aux bords)
	ARENA_HALF_X = 58, ARENA_HALF_Z = 58, BODY_RADIUS = 1.0,
	WALL_DMG = 6, WALL_STUN = 0.7,
	COMBO_EXIT_FROM = 3,              -- on peut sortir d'un combo après le 3e coup touché
	CHAIN_STUN_PAD = 0.08, CHAIN_STUN_CAP = 0.9, -- (prov.) un coup d'une chaîne étourdit jusqu'au coup suivant, 0,9 s au plus
	HITSTUN = 0.45, KNOCKBACK = 6.0, DOWN_TIME = 0.9, COMBO_RESET = 1.2,
	WHIFF_CUTS_CHAIN = true, WHIFF_RECOVERY = 0.25, -- (prov.) 1er coup dans le vide : le reste du combo est annulé
	BUFFER = 0.18,                    -- entrée mémorisée
	BODY_WIDTH = { melee = 2.5, proj = 1.5, grab = 1.0 }, -- demi-largeurs de hitbox (prov.) ; la saisie = 4 de large sur 6 de profondeur (annexe : GrabData 4x6x4) une fois le corps de 1 stud ajouté
	FILM_DIST = 2.6, FILM_END_OFFSET = 4.0, FILM_END_STUN = 0.6,
	GRAB_IMMUNITY = 1.5, -- après une PRISE (compétence de type prise), la victime ne peut plus être saisie par une prise pendant 1,5 s. Ne s'applique ni aux M1, ni aux autres coups, ni à l'ultime (Milan, 19/11)
	ARMOR_HITS = { R = { S3 = 1, S4 = 1 } }, -- armure d'un coup : Catapulte (S3) et Ricochet (S4) de Réplique
	ETAU_WALL_DIST = 11.5,            -- contrat §8

	-- Ultime (v24)
	ULT_NEED = 100, ULT_GAIN_TAKEN = 0.35, ULT_GAIN_DEALT = 0.15, ULT_GAIN_READ = 10, ULT_CARRY = 0.5,


	-- Chocs (décisions de Milan, 21/11/2026)
	-- Choc d'ULTIMES : deux ultimes presque en même temps -> confrontation (même touche, barre commune, matraquage). Le perdant perd son ultime
	-- (sans remboursement) ; le gagnant a ensuite un ultime plus fort de 15 %.
	ULT_CLASH_WINDOW = 0.25,  -- (prov.) les DÉCLENCHEMENTS (saisies) des deux ultimes tombent à +-0,25 s : c'est le timing du contre d'ultime
	ULT_CLASH_DURATION = 3.5, -- (prov.) 3 à 4 s
	ULT_CLASH_WIN_MUL = 1.15,
	CLASH_MASH_MAX_RATE = 10, -- appuis comptés par seconde et par joueur (au-delà : ignorés, anti-macro)
	CLASH_LOSER_STUN = 0.6,   -- (prov.)
	-- Choc de PRISES : deux prises dont les saisies tombent à +-0,10 s -> QTE de rapidité en chaîne (A, B, C, D...) de plus en plus vite.
	GRAB_CLASH_WINDOW = 0.10,
	-- QTE variable : à chaque tour, un « battement » tiré au hasard parmi plusieurs types, avec des touches tirées au hasard (jamais le même enchaînement).
	-- Les deux joueurs reçoivent le même battement. Symboles d'entrée (le jeu les relie aux touches PC, aux tapes ou glissés mobiles) :
	CLASH_KEYS = { "A", "B", "C", "D", "UP", "DOWN", "LEFT", "RIGHT" },
	-- type : dl = délai de base (s), min = délai minimum, from = tour minimum d'apparition, w = poids de tirage
	CLASH_BEATS = {
		TAP    = { dl = 1.0, min = 0.30, from = 1, w = 3 },              -- une touche
		DOUBLE = { dl = 1.4, min = 0.45, from = 1, w = 2 },              -- deux touches différentes, dans n'importe quel ordre
		SEQ2   = { dl = 1.6, min = 0.60, from = 2, w = 2 },              -- deux touches dans l'ordre
		ALT    = { dl = 1.5, min = 0.60, from = 3, w = 2, n = 6 },       -- deux touches en alternance, 6 appuis
		RING   = { dl = 1.2, min = 0.60, from = 3, w = 2 },              -- une touche à presser au bon instant (comme le cercle de Sparking)
		SEQ3   = { dl = 2.0, min = 0.90, from = 5, w = 2 },              -- trois touches dans l'ordre
	},
	CLASH_CHAIN_DECAY = 0.93, -- les délais raccourcissent à chaque tour (prov.)
	CLASH_CHAIN_TOL = 0.15,   -- (prov.) écart de temps toléré pour « presque au même rythme » ; au-delà, le plus rapide gagne
	CLASH_RING_TOL = 0.12,    -- (prov.) écart maximal au bon instant pour réussir un RING
	CLASH_RING_DIFF = 0.08,   -- (prov.) deux RING : si leurs écarts diffèrent de plus de 0,08 s, le plus précis gagne
	CLASH_CHAIN_MAXROUNDS = 40, -- sécurité : au-delà, le meilleur temps cumulé gagne
	GRAB_CLASH_TIE_DMG = 1,   -- égalité : les deux prises s'annulent, 1 PV chacun
	-- Choc de M1 : 8 petites scènes partagées selon le style de combat (corps / armes / magie / cyber), propositions
	CLASH_SCENES = {
		["corps|corps"] = "Choc_Corps", ["armes|corps"] = "Choc_CorpsArmes", ["corps|magie"] = "Choc_CorpsMagie", ["corps|cyber"] = "Choc_CorpsCyber",
		["armes|magie"] = "Choc_ArmesMagie", ["armes|cyber"] = "Choc_ArmesCyber", ["cyber|magie"] = "Choc_MagieCyber",
		["armes|armes"] = "Choc_Miroir", ["magie|magie"] = "Choc_Miroir", ["cyber|cyber"] = "Choc_Miroir",
	},
	CLASH_SCENE_DEFAULT = "Choc_Generique",

	-- V2 : coup parfait (M1 au rythme) et coups cachés (décisions de Milan, 23/11/2026 : « Oui à tout » au cahier V2)
	PERFECT_WINDOW = 0.06,    -- appui M1 à +-0,06 s d'un contact = coup parfait (plus la tolérance de latence, plafonnée à 0,06 s)
	PERFECT_MUL = 1.25,       -- dégâts du contact parfait
	PERFECT_GAUGE = 3,        -- petit gain de jauge d'ultime par contact parfait
	FAKE_BEFORE = 0.25, FAKE_AFTER = 0.15, -- appui « presque » (hors fenêtre) : le prochain contact perd son bonus (anti-matraquage)
	SECRET_DELAY = 0.12,      -- le combo parfait est jugé 0,12 s après l'avant-dernier contact (fenêtre 0,06 + latence 0,06) : le coup caché H1 démarre alors
	HIDDEN_AIR_WINDOW = 0.5,  -- Tremplin : l'adversaire est « lancé » pendant 0,5 s après un dernier coup d'une chaîne
	HIDDEN_DASH_WINDOW = 0.45, -- Bélier : un M1 lancé au plus 0,45 s après un dash vers l'avant
	HIDDEN_SECOND_CD = 3.0,   -- recharge minimale d'un coup caché (le même ne sort pas deux fois de suite)

	-- 2v2 (v24)
	SECOND_ATTACKER_MUL = 0.7,
	-- ULTIME À DEUX (Milan, 30/11 : « que des duos prévus », « l'un lance et l'autre confirme », les DEUX ultimes prêts)
	DUO_RANGE = 15,           -- les deux alliés à 15 studs au plus l'un de l'autre
	DUO_CONFIRM = 2.0,        -- le partenaire a 2 s pour confirmer
	DUO_DMG_MUL = 1.5,        -- dégâts = 1,5 x la moyenne des deux ultimes (pas 2 x : sinon un duo écrase tout)
	DUO_DURATION = 7.0,       -- film par défaut (chaque duo peut donner la sienne)
	DUO_GRAB_AT = 0.8,        -- mise en place esquivable / interruptible avant la saisie
	DUO_REACH = 14,

	-- Verrouillage de cible (conception du 18/11 : systeme_combat/LOCK_ON.md)
	LOCK_RANGE = 60, LOCK_BREAK_RANGE = 80, TURN_RATE_DEG = 720, AIM_ASSIST_DEG = 20,

	-- Entraînement
	TRAINING_HP_DUMMY = 1000,
}
return Rules
