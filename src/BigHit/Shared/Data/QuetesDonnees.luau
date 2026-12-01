--!nonstrict
-- QuetesDonnees : données de l'axe 07 (§1 quêtes, §2 séries, §3 succès).
-- Table pure, sans logique. Elle est lue par Core/Quetes et validée par Quetes.validerDonnees.
-- Récompenses : table « clé -> quantité ». Les cosmétiques et titres sont dans `objets`
-- sous la forme « type:Nom ». Les pièces sont en MINUTES de revenu de la zone (clé pieces_min).

local D = {
	version = 1,

	regles = {
		quetesParJour = 3,
		quetesParSemaine = 3,
		sessionsAvantDifficiles = 2, -- les modèles « apresSession2 » sortent à partir de la session 3
		modelePrioritaire = 11, -- actions utiles, tirée en priorité chez les petits niveaux
		ecartZonePrioritaire = 3, -- zone < z_maj - 3
		debitNoyauxParHeureDefaut = 10,
		relancesGratuitesParJour = 1,
		grandeSemaineJoursMin = 5, -- 5 jours sur 7, voulu (§1.4)
		tamponsParRelique = 4,
		frappesAutoParSeconde = 2, -- hypothèse §1.5
		badgesAttendus = 15,
	},

	-- Groupes de tirage (§1.3) : jamais deux quêtes du même groupe le même jour.
	groupes = {
		frappe = { 1, 2, 3 },
		lancer = { 4, 5, 6, 7 },
		monstres = { 8, 9, 10, 11 },
		noyaux = { 12, 13 },
		economie = { 14, 15, 20 },
		special = { 16, 17, 18, 19 },
	},

	-- 20 modèles. Par format : difficulte, evenement, objectif (ou facteurDebit), mode
	-- ("somme" par défaut, "max" pour une valeur de série), condition {champ, min}, apresSession2.
	modeles = {
		{ id = 1, nom = "Frapper le sac d'entraînement", groupe = "frappe",
			quotidien = { difficulte = "F", evenement = "frappe", objectif = 300 },
			hebdo = { difficulte = "F", evenement = "frappe", objectif = 5000 } },
		{ id = 2, nom = "Réussir des Perfect", groupe = "frappe",
			quotidien = { difficulte = "F", evenement = "perfect", objectif = 40 },
			hebdo = { difficulte = "F", evenement = "perfect", objectif = 600 } },
		{ id = 3, nom = "Enchaîner des Perfect d'affilée", groupe = "frappe",
			quotidien = { difficulte = "M", evenement = "serie_perfect", objectif = 5, mode = "max" },
			hebdo = { difficulte = "M", evenement = "serie_perfect", objectif = 15, mode = "max" } },
		{ id = 4, nom = "Lancer le sac", groupe = "lancer",
			quotidien = { difficulte = "F", evenement = "lancer", objectif = 25 },
			hebdo = { difficulte = "F", evenement = "lancer", objectif = 300 } },
		{ id = 5, nom = "Atteindre la bande k", groupe = "lancer",
			quotidien = { difficulte = "M", evenement = "lancer", objectif = 3, condition = { champ = "bande", min = 5 } },
			hebdo = { difficulte = "M", evenement = "lancer", objectif = 10, condition = { champ = "bande", min = 8 } } },
		{ id = 6, nom = "Toucher des cibles", groupe = "lancer",
			quotidien = { difficulte = "M", evenement = "cible", objectif = 5 },
			hebdo = { difficulte = "M", evenement = "cible", objectif = 60 } },
		{ id = 7, nom = "Atteindre 90 % de son record de zone", groupe = "lancer",
			quotidien = { difficulte = "D", evenement = "lancer", objectif = 1, condition = { champ = "ratioRecord", min = 0.9 } },
			hebdo = { difficulte = "D", evenement = "lancer", objectif = 5, condition = { champ = "ratioRecord", min = 0.9 } } },
		{ id = 8, nom = "Participer en Actif à des monstres", groupe = "monstres",
			quotidien = { difficulte = "M", evenement = "monstre_actif", objectif = 3 },
			hebdo = { difficulte = "M", evenement = "monstre_actif", objectif = 30 } },
		{ id = 9, nom = "Finir dans le Top 3 d'un monstre", groupe = "monstres",
			quotidien = { difficulte = "D", evenement = "monstre_top3", objectif = 1, apresSession2 = true },
			hebdo = { difficulte = "D", evenement = "monstre_top3", objectif = 5, apresSession2 = true } },
		{ id = 10, nom = "Participer à des Frappes Unies", groupe = "monstres",
			quotidien = { difficulte = "M", evenement = "frappe_unie", objectif = 1 },
			hebdo = { difficulte = "M", evenement = "frappe_unie", objectif = 10 } },
		{ id = 11, nom = "Faire des actions utiles", groupe = "monstres",
			quotidien = { difficulte = "M", evenement = "action_utile", objectif = 3 },
			hebdo = { difficulte = "M", evenement = "action_utile", objectif = 25 } },
		{ id = 12, nom = "Ouvrir des Noyaux", groupe = "noyaux",
			quotidien = { difficulte = "F", evenement = "noyau_ouvert", facteurDebit = 0.8 },
			hebdo = { difficulte = "F", evenement = "noyau_ouvert", facteurDebit = 12 } },
		{ id = 13, nom = "Incuber des Noyaux Rare+", groupe = "noyaux",
			quotidien = { difficulte = "M", evenement = "incubation_rare", objectif = 2 },
			hebdo = { difficulte = "M", evenement = "incubation_rare", objectif = 20 } },
		{ id = 14, nom = "Gagner des minutes de revenu", groupe = "economie",
			quotidien = { difficulte = "F", evenement = "revenu_minutes", objectif = 10 },
			hebdo = { difficulte = "F", evenement = "revenu_minutes", objectif = 120 } },
		{ id = 15, nom = "Acheter des améliorations de sac", groupe = "economie",
			quotidien = { difficulte = "F", evenement = "amelioration_sac", objectif = 1 },
			hebdo = { difficulte = "F", evenement = "amelioration_sac", objectif = 5 } },
		{ id = 16, nom = "Utiliser des coups spéciaux", groupe = "special",
			quotidien = { difficulte = "F", evenement = "coup_special", objectif = 10 },
			hebdo = { difficulte = "F", evenement = "coup_special", objectif = 120 } },
		{ id = 17, nom = "Sac Roi", groupe = "special",
			quotidien = { difficulte = "M", evenement = "sac_roi_participation", objectif = 2 },
			hebdo = { difficulte = "D", evenement = "sac_roi_couronne", objectif = 1, apresSession2 = true } },
		{ id = 18, nom = "Jouer avec un ami ou en équipe", groupe = "special", sociale = true,
			quotidien = { difficulte = "M", evenement = "minutes_social", objectif = 10 },
			hebdo = { difficulte = "M", evenement = "minutes_social", objectif = 60 } },
		{ id = 19, nom = "Vaincre un boss de zone", groupe = "special",
			quotidien = { difficulte = "D", evenement = "boss_zone", objectif = 1, apresSession2 = true },
			hebdo = { difficulte = "D", evenement = "boss_zone", objectif = 5, apresSession2 = true } },
		{ id = 20, nom = "Démonter des coups / Évoluer", groupe = "economie",
			quotidien = { difficulte = "F", evenement = "demontage", objectif = 5 },
			hebdo = { difficulte = "M", evenement = "evolution", objectif = 1 } },
	},

	-- Récompenses des quêtes (§1.2, §1.4).
	recompenses = {
		quotidienne = { noyau_zone = 1, xp_saison = 250 },
		piecesMinParDifficulte = { F = 2, M = 4, D = 6 },
		troisQuotidiennes = { sablier = 1, eclats = 15 },
		hebdoQuete = { xp_saison = 1500, jetons = 17, essence = 3 },
		troisHebdo = { noyau_epique_plus = 1, tampon_relique = 1 },
		grandeSemaine = { tampon_relique = 1, objets = { "cadre:Assidu (semaine)" } },
	},

	-- Calendrier de 7 jours en boucle (§2.1).
	calendrier = {
		{ jour = 1, recompense = { pieces_min = 10 } },
		{ jour = 2, recompense = { noyau_zone = 1, poussiere = 50 } },
		{ jour = 3, recompense = { sablier = 1 } },
		{ jour = 4, recompense = { eclats = 20, noyau_zone = 1 } },
		{ jour = 5, recompense = { boost_force_x2_min = 15 } },
		{ jour = 6, recompense = { sablier = 1 } },
		{ jour = 7, recompense = { noyau_legendaire_plus = 1, xp_saison = 500 } },
	},

	-- Règles anti-stress (§2.2).
	reglesSerie = {
		minutesActives = 5,
		reculJourManque = 2,
		joursEntreBoucliers = 7,
		joursGrace = 7, -- première semaine : une absence ne pénalise rien
	},

	-- Paliers de série longue, cosmétiques uniquement (§2.3).
	paliersSerie = {
		{ seuil = 7, objets = { "titre:Régulier" } },
		{ seuil = 14, objets = { "trainee:Flamme bleue" } },
		{ seuil = 30, objets = { "gant:Calendrier", "badge:Série 30 jours" } },
		{ seuil = 60, objets = { "aura:Braise tranquille" } },
		{ seuil = 100, objets = { "titre:Centurion", "cadre:Classement doré" } },
	},

	-- 50 succès (§3.2). compteur = statistique cumulée (ou max) fournie par l'appelant.
	succes = {
		{ id = 1, nom = "Premier Contact", categorie = "frappe", compteur = "frappes", seuil = 1, recompense = { objets = { "titre:Débutant" } }, badge = true },
		{ id = 2, nom = "Échauffement", categorie = "frappe", compteur = "frappes", seuil = 1000, recompense = { noyau_zone = 1 } },
		{ id = 3, nom = "Poings d'Acier", categorie = "frappe", compteur = "frappes", seuil = 25000, recompense = { poussiere = 100 } },
		{ id = 4, nom = "La Machine", categorie = "frappe", compteur = "frappes", seuil = 250000, recompense = { objets = { "gant:Ruban usé" } } },
		{ id = 5, nom = "Perfectionniste", categorie = "frappe", compteur = "perfect", seuil = 100, recompense = { sablier = 1 } },
		{ id = 6, nom = "Métronome", categorie = "frappe", compteur = "serie_perfect_max", seuil = 10, recompense = { objets = { "titre:Métronome" } } },
		{ id = 7, nom = "Sans Faute", categorie = "frappe", compteur = "serie_perfect_max", seuil = 50, recompense = { objets = { "aura:Tempo" } }, badge = true },
		{ id = 8, nom = "CRITIQUE !", categorie = "frappe", compteur = "critiques", seuil = 1, recompense = { poussiere = 50 } },

		{ id = 9, nom = "Premier Envol", categorie = "lancer", compteur = "lancers", seuil = 1, recompense = { noyau_zone = 1 } },
		{ id = 10, nom = "Porte Ouverte", categorie = "lancer", compteur = "bande_max", seuil = 8, recompense = { objets = { "titre:Portier" } } },
		{ id = 11, nom = "Survol", categorie = "lancer", compteur = "zones_survolees_max", seuil = 1, recompense = { poussiere = 100 } },
		{ id = 12, nom = "Triple Survol", categorie = "lancer", compteur = "zones_survolees_max", seuil = 3, recompense = { objets = { "trainee:Comète" } }, badge = true },
		{ id = 13, nom = "Archiviste", categorie = "lancer", compteur = "records_zone", seuil = 25, recompense = { sablier = 1 } },
		{ id = 14, nom = "Étincelle Lunaire", categorie = "lancer", compteur = "etincelle_lune", seuil = 1, recompense = { objets = { "titre:Clin d'œil" } } },
		{ id = 15, nom = "Tireur d'Élite", categorie = "lancer", compteur = "cibles", seuil = 100, recompense = { objets = { "gant:Mire" } } },

		{ id = 16, nom = "Citadin", categorie = "zones", compteur = "zone_max", seuil = 2, recompense = { noyau_rare_plus = 1 } },
		{ id = 17, nom = "Nomade", categorie = "zones", compteur = "zone_max", seuil = 5, recompense = { objets = { "gant:Bandelettes" } }, badge = true },
		{ id = 18, nom = "Renaissance", categorie = "zones", compteur = "renaissances", seuil = 1, recompense = { objets = { "cinematique:Teaser Lune" } }, badge = true },
		{ id = 19, nom = "Glaciaire", categorie = "zones", compteur = "zone_max", seuil = 10, recompense = { objets = { "aura:Givre" } }, badge = true },
		{ id = 20, nom = "Toit du Monde", categorie = "zones", compteur = "zone_max", seuil = 15, recompense = { objets = { "gant:Écailles" } }, badge = true },
		{ id = 21, nom = "Souverain du Ciel", categorie = "zones", compteur = "zone_max", seuil = 20, recompense = { objets = { "aura:Couronne céleste" } }, badge = true },
		{ id = 22, nom = "Astronaute", categorie = "zones", compteur = "zone_max", seuil = 25, recompense = { objets = { "gant:Débris" } }, badge = true },
		{ id = 23, nom = "Face Cachée", categorie = "zones", compteur = "zone_max", seuil = 29, recompense = { objets = { "titre:Ombre lunaire" } } },
		{ id = 24, nom = "Cinq Vies", categorie = "zones", compteur = "renaissances", seuil = 5, recompense = { poussiere = 200 } },
		{ id = 25, nom = "Douze Vies", categorie = "zones", compteur = "renaissances", seuil = 12, recompense = { objets = { "titre:Phénix" } } },
		{ id = 26, nom = "Briseur de Lune", categorie = "zones", compteur = "raids_gagnes", seuil = 1, recompense = { objets = { "titre:Briseur de Lune", "trophee:Raid" } }, badge = true },

		{ id = 27, nom = "Éclosion", categorie = "noyaux", compteur = "noyaux_ouverts", seuil = 1, recompense = {} },
		{ id = 28, nom = "Couveur", categorie = "noyaux", compteur = "noyaux_ouverts", seuil = 100, recompense = { sablier = 1 } },
		{ id = 29, nom = "Grand Couveur", categorie = "noyaux", compteur = "noyaux_ouverts", seuil = 1000, recompense = { objets = { "incubateur:Nid" } } },
		{ id = 30, nom = "Pépinière", categorie = "noyaux", compteur = "noyaux_ouverts", seuil = 10000, recompense = { objets = { "titre:Pépiniériste" } } },
		{ id = 31, nom = "Légende", categorie = "noyaux", compteur = "legendaires", seuil = 1, recompense = { poussiere = 100 } },
		{ id = 32, nom = "Mythe", categorie = "noyaux", compteur = "mythiques", seuil = 1, recompense = { objets = { "cadre:Mythe" } } },
		{ id = 33, nom = "Céleste", categorie = "noyaux", compteur = "celestes", seuil = 1, recompense = { poussiere = 300 } },
		{ id = 34, nom = "Divin", categorie = "noyaux", compteur = "divins", seuil = 1, recompense = { objets = { "titre:Élu", "annonce:Divin" } }, badge = true },
		{ id = 35, nom = "Arc-en-ciel", categorie = "noyaux", compteur = "arc_en_ciel", seuil = 1, recompense = { objets = { "trainee:Arc-en-ciel" } }, badge = true },
		{ id = 36, nom = "Puissance MAX", categorie = "noyaux", compteur = "puissance_max", seuil = 100, recompense = { objets = { "titre:Parfait" } } },
		{ id = 37, nom = "Album de Zone", categorie = "noyaux", compteur = "zones_album_complet", seuil = 1, recompense = { noyau_epique_plus = 1 } },
		{ id = 38, nom = "Encyclopédie", categorie = "noyaux", compteur = "zones_album_complet", seuil = 10, recompense = { objets = { "gant:Archives" } } },
		{ id = 39, nom = "Éveil", categorie = "noyaux", compteur = "evolutions", seuil = 1, recompense = { eclats = 30 } },

		{ id = 40, nom = "Chasseur", categorie = "monstres", compteur = "monstres_actif", seuil = 1, recompense = { noyau_zone = 1 } },
		{ id = 41, nom = "MVP", categorie = "monstres", compteur = "mvp", seuil = 1, recompense = { objets = { "titre:MVP" } } },
		{ id = 42, nom = "Abonné au Podium", categorie = "monstres", compteur = "mvp", seuil = 10, recompense = { objets = { "aura:Podium" } } },
		{ id = 43, nom = "Le Dernier Mot", categorie = "monstres", compteur = "derniers_coups", seuil = 1, recompense = { jetons = 50 } },
		{ id = 44, nom = "Main dans la Main", categorie = "monstres", compteur = "frappes_unies", seuil = 1, recompense = { poussiere = 100 } },
		{ id = 45, nom = "Bestiaire", categorie = "monstres", compteur = "monstres_types_vaincus", seuil = 8, recompense = { objets = { "titre:Dompteur" } }, badge = true },
		{ id = 46, nom = "Alpha", categorie = "monstres", compteur = "alphas_actif", seuil = 1, recompense = { objets = { "cadre:Alpha" } } },

		{ id = 47, nom = "Roi d'un Jour", categorie = "social", compteur = "couronnes", seuil = 1, recompense = { objets = { "titre:Roi" } } },
		{ id = 48, nom = "Ensemble", categorie = "social", compteur = "minutes_ami", seuil = 30, recompense = { objets = { "emote:Check" } } },
		{ id = 49, nom = "Recruteur", categorie = "social", compteur = "invites_zone3", seuil = 3, recompense = { objets = { "gant:Parrain" } }, badge = true },
		{ id = 50, nom = "Fidèle", categorie = "social", compteur = "serie_longue_max", seuil = 30, recompense = { objets = { "gant:Calendrier" } }, badge = true },
	},
}

return D
