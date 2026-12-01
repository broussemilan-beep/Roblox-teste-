--!nonstrict
-- GÉNÉRÉ par jeu_simple/outils/json_vers_luau.py depuis tutoriel.json : ne pas éditer à la main.
return {
	["version"] = 1,
	["langues"] = {
		"fr",
		"en",
	},
	["glossaire"] = {
		["Force"] = {
			["fr"] = "Force",
			["en"] = "Strength",
		},
		["Puissance"] = {
			["fr"] = "Puissance",
			["en"] = "Power",
		},
		["Noyau"] = {
			["fr"] = "Noyau",
			["en"] = "Core",
		},
		["Pieces"] = {
			["fr"] = "Pieces",
			["en"] = "Coins",
		},
		["Perfect"] = {
			["fr"] = "PERFECT",
			["en"] = "PERFECT",
		},
	},
	["config"] = {
		["cadence_comptee_max"] = 2,
		["jauge_duree_montee_s"] = 1.2,
		["perfect_bas"] = 0.9,
		["critique_ms"] = 30,
		["tolerance_latence_ms"] = 150,
		["inactif_s"] = {
			8,
			20,
			45,
			90,
		},
		["absence_s"] = 180,
		["offres_interdites_avant_s"] = 900,
		["contextuel_ecart_min_s"] = 180,
		["distance_sac_max_studs"] = 8,
		["cadeau_incubation_s"] = 10,
		["cadeau_rarete"] = "Rare",
		["cadeau_choix"] = {
			"COUP_TONNERRE",
			"MARTEAU_DE_GLACE",
			"POING_TORNADE",
		},
		["cadeau_choix_defaut"] = "MARTEAU_DE_GLACE",
		["cadeau_choix_timeout_s"] = 15,
		["boss_tuto_perfect_requis"] = 10,
		["boss_tuto_bpm"] = 80,
		["particules_max_coup"] = 150,
		["passer_visible_des"] = "S05",
		["passer_perfect_min"] = 2,
	},
	["aide_perfect"] = {
		{
			["apres_rates"] = 0,
			["vitesse"] = 0.6,
			["perfect_bas"] = 0.8,
			["effet"] = "dore_pulse",
		},
		{
			["apres_rates"] = 1,
			["vitesse"] = 0.5,
			["perfect_bas"] = 0.8,
			["effet"] = "ralenti_dore_0.4",
		},
		{
			["apres_rates"] = 3,
			["vitesse"] = 0.5,
			["perfect_bas"] = 0.7,
			["effet"] = "texte_presque",
		},
		{
			["apres_rates"] = 5,
			["vitesse"] = 0.5,
			["perfect_bas"] = 0.7,
			["effet"] = "flash_maintenant",
		},
		{
			["apres_rates"] = 8,
			["vitesse"] = 0.5,
			["perfect_bas"] = 0.7,
			["effet"] = "perfect_assiste",
		},
	},
	["etapes"] = {
		{
			["id"] = "S00",
			["num"] = 0,
			["nom"] = "CHARGEMENT",
			["suivante"] = "S01",
			["sortie"] = {
				["type"] = "temps_s",
				["valeur"] = 2.5,
				["ou_tap"] = true,
			},
			["cibles"] = {},
			["camera"] = "plan_lune",
			["verif_serveur"] = {
				"sauvegarde_chargee",
				"version_tuto",
			},
			["analytique"] = "tuto_s00",
		},
		{
			["id"] = "S01",
			["num"] = 1,
			["nom"] = "PREMIERE_FRAPPE",
			["suivante"] = "S02",
			["sortie"] = {
				["type"] = "frappes_min",
				["valeur"] = 1,
			},
			["texte"] = {
				["fr"] = "Tape le sac !",
				["en"] = "Tap the bag!",
			},
			["cibles"] = {
				{
					["chemin"] = "Workspace.Dojo.SacEntrainement_1",
					["type"] = "main_animee",
					["geste"] = "tap",
				},
				{
					["chemin"] = "PlayerGui.HUD.BoutonFrapper",
					["type"] = "pulsation",
				},
			},
			["ui_visible"] = {
				"BoutonFrapper",
				"CompteurForce",
			},
			["camera"] = "verrou_sac",
			["verif_serveur"] = {
				"distance_sac",
				"cadence",
			},
			["analytique"] = "tuto_s01",
		},
		{
			["id"] = "S02",
			["num"] = 2,
			["nom"] = "ENTRAINEMENT",
			["suivante"] = "S03",
			["sortie"] = {
				["type"] = "force_min",
				["valeur"] = 20,
			},
			["texte"] = {
				["fr"] = "Encore ! Gagne 20 Force",
				["en"] = "Keep going! Get 20 Strength",
			},
			["cibles"] = {
				{
					["chemin"] = "PlayerGui.HUD.BarreObjectif",
					["type"] = "barre",
					["max"] = 20,
				},
			},
			["camera"] = "verrou_sac",
			["verif_serveur"] = {
				"force_serveur",
			},
			["analytique"] = "tuto_s02",
		},
		{
			["id"] = "S03",
			["num"] = 3,
			["nom"] = "PREMIER_LANCER",
			["suivante"] = "S04",
			["sortie"] = {
				["type"] = "lancers_min",
				["valeur"] = 1,
			},
			["texte"] = {
				["fr"] = "Va au tremplin !",
				["en"] = "Go to the launch pad!",
			},
			["texte_2"] = {
				["fr"] = "Maintiens... puis relache !",
				["en"] = "Hold... then release!",
			},
			["texte_2_quand"] = "sur_tremplin",
			["cibles"] = {
				{
					["chemin"] = "Workspace.Dojo.Tremplin_1",
					["type"] = "fleche_sol",
				},
				{
					["chemin"] = "PlayerGui.HUD.BoutonLancer",
					["type"] = "main_animee",
					["geste"] = "maintien",
				},
			},
			["ui_visible"] = {
				"BoutonLancer",
				"Jauge",
			},
			["plancher_resultat"] = "Bien",
			["camera"] = "suivi_sac",
			["verif_serveur"] = {
				"sur_tremplin",
				"duree_charge_0.1_6",
				"un_sac_en_vol",
			},
			["analytique"] = "tuto_s03",
		},
		{
			["id"] = "S04",
			["num"] = 4,
			["nom"] = "PERFECT",
			["suivante"] = "S05",
			["sortie"] = {
				["type"] = "perfect_min",
				["valeur"] = 1,
			},
			["texte"] = {
				["fr"] = "Relache dans le DORE = PERFECT",
				["en"] = "Release in the GOLD = PERFECT",
			},
			["cibles"] = {
				{
					["chemin"] = "PlayerGui.HUD.Jauge",
					["type"] = "agrandir",
					["echelle"] = 1.4,
				},
			},
			["aide"] = "aide_perfect",
			["verif_serveur"] = {
				"perfect_plausible",
			},
			["analytique"] = "tuto_s04",
		},
		{
			["id"] = "S05",
			["num"] = 5,
			["nom"] = "NOYAU_CADEAU",
			["suivante"] = "S06",
			["sortie"] = {
				["type"] = "noyau_place",
				["valeur"] = "tuto",
			},
			["texte"] = {
				["fr"] = "Ton Noyau couve...",
				["en"] = "Your Core is hatching...",
			},
			["bandeau"] = {
				["fr"] = "CADEAU DE BIENVENUE",
				["en"] = "WELCOME GIFT",
			},
			["cibles"] = {
				{
					["chemin"] = "Workspace.Dojo.Incubateur_1",
					["type"] = "contour",
				},
			},
			["ui_visible"] = {
				"CompteurPieces",
			},
			["recompense"] = {
				["type"] = "noyau_cadeau",
				["id"] = "tuto-{UserId}",
				["rarete"] = "Rare",
				["incubation_s"] = 10,
				["lie"] = true,
				["compte_garantie"] = false,
			},
			["verif_serveur"] = {
				"cadeau_jamais_donne_atomique",
			},
			["analytique"] = "tuto_s05",
		},
		{
			["id"] = "S06",
			["num"] = 6,
			["nom"] = "PREMIER_ACHAT",
			["suivante"] = "S07",
			["sortie"] = {
				["type"] = "achat",
				["valeur"] = "TOILE_II",
			},
			["texte"] = {
				["fr"] = "Achete ton 2e sac !",
				["en"] = "Buy your 2nd bag!",
			},
			["cibles"] = {
				{
					["chemin"] = "PlayerGui.HUD.BoutonAmeliorer",
					["type"] = "pulsation",
				},
				{
					["chemin"] = "PlayerGui.Boutique.Carte_TOILE_II",
					["type"] = "contour",
					["etiquette"] = {
						["fr"] = "MEILLEUR CHOIX",
						["en"] = "BEST PICK",
					},
				},
			},
			["ui_visible"] = {
				"BoutonAmeliorer",
			},
			["prime_si_manque"] = true,
			["verif_serveur"] = {
				"pieces_suffisantes",
				"palier_courant_1",
			},
			["analytique"] = "tuto_s06",
		},
		{
			["id"] = "S07",
			["num"] = 7,
			["nom"] = "REVELATION",
			["suivante"] = "S08",
			["entree"] = {
				["type"] = "minuteur_fini",
				["valeur"] = "tuto",
			},
			["sortie"] = {
				["type"] = "coup_choisi",
				["valeur"] = "cadeau",
			},
			["texte"] = {
				["fr"] = "Ouvre ton Noyau !",
				["en"] = "Open your Core!",
			},
			["texte_2"] = {
				["fr"] = "Choisis ton coup special",
				["en"] = "Pick your special move",
			},
			["cibles"] = {
				{
					["chemin"] = "Workspace.Dojo.Incubateur_1",
					["type"] = "main_animee",
					["geste"] = "tap",
				},
			},
			["revelation_duree_s"] = 4,
			["choix"] = "cadeau_choix",
			["verif_serveur"] = {
				"choix_autorise",
				"ecriture_immediate",
			},
			["analytique"] = "tuto_s07",
		},
		{
			["id"] = "S08",
			["num"] = 8,
			["nom"] = "COUP_SPECIAL",
			["suivante"] = "S09",
			["sortie"] = {
				["type"] = "special_utilise",
				["valeur"] = 1,
			},
			["texte"] = {
				["fr"] = "Lance avec ton coup special !",
				["en"] = "Launch with your special move!",
			},
			["cibles"] = {
				{
					["chemin"] = "PlayerGui.HUD.BoutonSpecial",
					["type"] = "pulsation",
				},
			},
			["ui_visible"] = {
				"BoutonSpecial",
				"Emplacement_1",
			},
			["verif_serveur"] = {
				"coup_equipe",
				"recharge_zero",
			},
			["analytique"] = "tuto_s08",
		},
		{
			["id"] = "S09",
			["num"] = 9,
			["nom"] = "FORCE_100",
			["suivante"] = "S10",
			["sortie"] = {
				["type"] = "force_min",
				["valeur"] = 100,
			},
			["texte"] = {
				["fr"] = "Entraine-toi : 100 Force",
				["en"] = "Train up: 100 Strength",
			},
			["cibles"] = {
				{
					["chemin"] = "PlayerGui.HUD.BarreObjectif",
					["type"] = "barre",
					["max"] = 100,
					["jalon"] = 50,
				},
			},
			["verif_serveur"] = {
				"force_serveur",
			},
			["analytique"] = "tuto_s09",
		},
		{
			["id"] = "S10",
			["num"] = 10,
			["nom"] = "BOSS_TOILE",
			["suivante"] = "S11",
			["sortie"] = {
				["type"] = "boss_vaincu",
				["valeur"] = "MAITRE_TOILE_TUTO",
			},
			["texte"] = {
				["fr"] = "Bats-le : que des PERFECT !",
				["en"] = "Beat him: PERFECTS only!",
			},
			["boss"] = {
				["id"] = "MAITRE_TOILE_TUTO",
				["instance"] = "personnelle",
				["pv"] = "perfect_requis_x_degats",
				["attaque"] = false,
			},
			["cibles"] = {
				{
					["chemin"] = "PlayerGui.HUD.Jauge",
					["type"] = "tempo",
					["bpm"] = 80,
				},
			},
			["aide"] = "aide_perfect",
			["recompense"] = {
				["type"] = "boss_zone_1",
				["noyau"] = "Epique+",
				["essence"] = 10,
				["badge"] = "PREMIER_COUP",
			},
			["verif_serveur"] = {
				"boss_lie_joueur",
				"degats_serveur",
			},
			["analytique"] = "tuto_s10",
		},
		{
			["id"] = "S11",
			["num"] = 11,
			["nom"] = "INCUBATION",
			["suivante"] = "S12",
			["sortie"] = {
				["type"] = "ou",
				["valeur"] = {
					{
						["type"] = "perfect_min",
						["valeur"] = 1,
					},
					{
						["type"] = "temps_s",
						["valeur"] = 25,
					},
				},
			},
			["texte"] = {
				["fr"] = "Chaque PERFECT = -20 s",
				["en"] = "Each PERFECT = -20 s",
			},
			["sous_texte"] = {
				["fr"] = "Il couve meme si tu quittes le jeu",
				["en"] = "It hatches even when you leave",
			},
			["cibles"] = {
				{
					["chemin"] = "Workspace.Dojo.Incubateur_2",
					["type"] = "contour",
				},
			},
			["verif_serveur"] = {
				"reduction_plafond_60",
			},
			["analytique"] = "tuto_s11",
		},
		{
			["id"] = "S12",
			["num"] = 12,
			["nom"] = "OBJECTIF_ZONE2",
			["suivante"] = "S13",
			["sortie"] = {
				["type"] = "zone_min",
				["valeur"] = 2,
			},
			["texte"] = {
				["fr"] = "Zone 2 : atteins 500 Force",
				["en"] = "Zone 2: reach 500 Strength",
			},
			["cibles"] = {
				{
					["chemin"] = "Workspace.Dojo.PorteZone2",
					["type"] = "contour",
				},
				{
					["chemin"] = "PlayerGui.HUD.BarreObjectif",
					["type"] = "barre",
					["max"] = 500,
				},
			},
			["astuces"] = {
				{
					["quand"] = "bande_min_5",
					["fr"] = "Plus loin = plus de Chance",
					["en"] = "Farther = more Luck",
				},
				{
					["quand"] = "premier_critique",
					["fr"] = "CRITIQUE ! Sommet exact",
					["en"] = "CRITICAL! Dead top",
				},
			},
			["verif_serveur"] = {
				"force_seuil_zone2",
			},
			["analytique"] = "tuto_s12",
		},
		{
			["id"] = "S13",
			["num"] = 13,
			["nom"] = "ZONE2",
			["suivante"] = "S14",
			["sortie"] = {
				["type"] = "ou",
				["valeur"] = {
					{
						["type"] = "achat",
						["valeur"] = "TOILE_III",
					},
					{
						["type"] = "temps_s",
						["valeur"] = 10,
					},
				},
			},
			["texte"] = {
				["fr"] = "Bienvenue en Ville !",
				["en"] = "Welcome to the City!",
			},
			["cibles"] = {
				{
					["chemin"] = "PlayerGui.Boutique.Carte_TOILE_III",
					["type"] = "contour",
				},
			},
			["verif_serveur"] = {},
			["analytique"] = "tuto_s13",
		},
		{
			["id"] = "S14",
			["num"] = 14,
			["nom"] = "BILAN",
			["suivante"] = "S15",
			["sortie"] = {
				["type"] = "ou",
				["valeur"] = {
					{
						["type"] = "tap_ui",
						["valeur"] = "Continuer",
					},
					{
						["type"] = "temps_s",
						["valeur"] = 8,
					},
				},
			},
			["texte"] = {
				["fr"] = "Bien joue ! La Lune t'attend.",
				["en"] = "Well done! The Moon is waiting.",
			},
			["proposer_notifications"] = true,
			["verif_serveur"] = {},
			["analytique"] = "tuto_s14",
		},
		{
			["id"] = "S15",
			["num"] = 15,
			["nom"] = "FIN",
			["texte"] = {
				["fr"] = "Prochain : Zone 3 - 1,25 K",
				["en"] = "Next: Zone 3 - 1.25K",
			},
			["active"] = {
				"contextuels",
				"quetes",
			},
			["verif_serveur"] = {
				"tuto_etat_fin",
			},
			["analytique"] = "tuto_s15",
		},
	},
	["transversaux"] = {
		{
			["id"] = "X_MONSTRE",
			["priorite"] = 1,
			["pause_etape"] = true,
			["texte"] = {
				["fr"] = "Un monstre ! Frappe-le avec tout le monde",
				["en"] = "A monster! Hit it with everyone",
			},
		},
		{
			["id"] = "X_SAC_ROI",
			["priorite"] = 3,
			["pause_etape"] = false,
			["mode"] = "bandeau_discret",
		},
		{
			["id"] = "X_INACTIF",
			["priorite"] = 2,
			["pause_etape"] = false,
			["texte"] = {
				["fr"] = "Besoin d'aide ?",
				["en"] = "Need help?",
			},
		},
		{
			["id"] = "X_REPRISE",
			["priorite"] = 1,
			["texte"] = {
				["fr"] = "On reprend !",
				["en"] = "Let's continue!",
			},
		},
		{
			["id"] = "X_PASSER",
			["priorite"] = 4,
			["texte"] = {
				["fr"] = "Passer",
				["en"] = "Skip",
			},
			["garde_cadeau"] = true,
			["va_a"] = "S12",
		},
	},
	["contextuels"] = {
		{
			["id"] = "CTX_ZONE_SUIVANTE",
			["declencheur"] = "force_80pc_seuil_suivant",
			["bulles"] = {
				{
					["fr"] = "Zone {z} bientot !",
					["en"] = "Zone {z} almost there!",
				},
			},
		},
		{
			["id"] = "CTX_SAC_ROI",
			["declencheur"] = "premiere_fenetre_sac_roi",
			["bulles"] = {
				{
					["fr"] = "Le Sac Roi est la ! 60 s",
					["en"] = "The King Bag is here! 60 s",
				},
				{
					["fr"] = "Meilleur coup = couronne",
					["en"] = "Best hit = crown",
				},
			},
		},
		{
			["id"] = "CTX_MONSTRE",
			["declencheur"] = "premier_monstre_apres_tuto",
			["bulles"] = {
				{
					["fr"] = "Monstre ! Frappez ensemble",
					["en"] = "Monster! Hit it together",
				},
				{
					["fr"] = "Aide assez = Noyau gagne",
					["en"] = "Help enough = earn a Core",
				},
			},
		},
		{
			["id"] = "CTX_PASSAGER",
			["declencheur"] = "premiere_fois_sous_seuil_session_2plus",
			["bulles"] = {
				{
					["fr"] = "Il faut 5 % pour un Noyau",
					["en"] = "You need 5% for a Core",
				},
				{
					["fr"] = "PERFECT et points faibles comptent !",
					["en"] = "PERFECTS and weak spots count!",
				},
			},
		},
		{
			["id"] = "CTX_BOSS_ZONE",
			["declencheur"] = "zone_avec_boss_non_battu",
			["bulles"] = {
				{
					["fr"] = "Un boss t'attend ici",
					["en"] = "A boss awaits here",
				},
			},
		},
		{
			["id"] = "CTX_CHANCE",
			["declencheur"] = "bande_min_6",
			["bulles"] = {
				{
					["fr"] = "Plus loin = plus de Chance",
					["en"] = "Farther = more Luck",
				},
			},
		},
		{
			["id"] = "CTX_INCUB_PLEIN",
			["declencheur"] = "noyau_incubateurs_pleins",
			["bulles"] = {
				{
					["fr"] = "Incubateurs pleins",
					["en"] = "Incubators full",
				},
			},
		},
		{
			["id"] = "CTX_NOYAU_PRET",
			["declencheur"] = "retour_noyau_mur_hors_ligne",
			["bulles"] = {
				{
					["fr"] = "Ton Noyau est pret !",
					["en"] = "Your Core is ready!",
				},
			},
		},
		{
			["id"] = "CTX_VARIANTE",
			["declencheur"] = "premiere_variante_argent_plus",
			["bulles"] = {
				{
					["fr"] = "{variante} ! Plus fort que normal",
					["en"] = "{variante}! Stronger than normal",
				},
			},
		},
		{
			["id"] = "CTX_EVOLUTION",
			["declencheur"] = "premier_doublon_ou_50_eclats",
			["bulles"] = {
				{
					["fr"] = "Tu peux faire evoluer un coup",
					["en"] = "You can evolve a move",
				},
			},
		},
		{
			["id"] = "CTX_DEMONTAGE",
			["declencheur"] = "inventaire_50",
			["bulles"] = {
				{
					["fr"] = "Demonte pour des Eclats",
					["en"] = "Dismantle for Shards",
				},
			},
		},
		{
			["id"] = "CTX_RENAISSANCE",
			["declencheur"] = "renaissance_1_disponible",
			["validation"] = "maintien_2s",
			["bulles"] = {
				{
					["fr"] = "Renaissance disponible !",
					["en"] = "Rebirth available!",
				},
				{
					["fr"] = "Force x1,5 pour toujours",
					["en"] = "x1.5 Strength forever",
				},
			},
		},
		{
			["id"] = "CTX_ECHANGE",
			["declencheur"] = "trade_actif_et_eligible",
			["bulles"] = {
				{
					["fr"] = "Les echanges sont ouverts",
					["en"] = "Trading is open",
				},
				{
					["fr"] = "Personne du staff ne demande tes objets",
					["en"] = "Staff never asks for your items",
				},
			},
		},
		{
			["id"] = "CTX_MARCHE",
			["declencheur"] = "marche_actif_et_eligible",
			["bulles"] = {
				{
					["fr"] = "Le Marche est ouvert",
					["en"] = "The Market is open",
				},
				{
					["fr"] = "Taxe 8 %",
					["en"] = "8% tax",
				},
			},
		},
		{
			["id"] = "CTX_AUTEL",
			["declencheur"] = "poussiere_500",
			["bulles"] = {
				{
					["fr"] = "L'Autel : un Divin garanti",
					["en"] = "The Altar: a guaranteed Divine",
				},
			},
		},
		{
			["id"] = "CTX_FRAGMENTS",
			["declencheur"] = "zone_min_25",
			["bulles"] = {
				{
					["fr"] = "5 Fragments = Cle Lunaire",
					["en"] = "5 Fragments = Moon Key",
				},
			},
		},
		{
			["id"] = "CTX_RAID",
			["declencheur"] = "cle_lunaire",
			["bulles"] = {
				{
					["fr"] = "Le Raid de la Lune t'attend",
					["en"] = "The Moon Raid awaits",
				},
			},
		},
	},
}
