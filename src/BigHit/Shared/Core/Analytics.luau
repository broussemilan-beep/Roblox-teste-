--!nonstrict
-- Analytics.luau : télémétrie BIG HIT (module PUR, aucune écriture réelle).
-- Sources : axe 01 §13 (journal tuto_*, entonnoir S01..S12, seuils de santé §13.3),
-- axe 05 §13 (noms génériques pour AnalyticsService), axe 10 §6 (seuils d'alerte).
-- L'heure (evt.t, en secondes) et l'aléa (rng() -> [0,1)) sont injectés.
-- Toutes les fonctions renvoient de nouvelles tables ; les entrées ne sont jamais modifiées.

local M = {}

M.LONGUEUR_MAX_TEXTE = 64
M.OFFRE_DELAI_MIN = 300 -- 5:00 de session (règle V2/V3)
M.SEUIL_ACTIF = 0.05 -- contribution minimale d'un « Actif » (seuil de 5 %)
M.MIN_MONSTRES_MVP = 4 -- [P] échantillon minimal (serveur, heure) pour l'alerte « même MVP »

local INF = math.huge

local function estFini(x)
	return type(x) == "number" and x == x and x ~= INF and x ~= -INF
end

local function copie(v)
	if type(v) ~= "table" then
		return v
	end
	local r = {}
	for k, x in pairs(v) do
		r[k] = copie(x)
	end
	return r
end

local function ensemble(liste)
	local s = {}
	for _, v in ipairs(liste) do
		s[v] = true
	end
	return s
end

local function compter(s)
	local n = 0
	for _ in pairs(s) do
		n += 1
	end
	return n
end

local function mediane(liste)
	local n = #liste
	if n == 0 then
		return nil
	end
	local c = {}
	for i, v in ipairs(liste) do
		c[i] = v
	end
	table.sort(c)
	if n % 2 == 1 then
		return c[(n + 1) / 2]
	end
	return (c[n / 2] + c[n / 2 + 1]) / 2
end

-- Constructeurs de spécifications de champ
local function I(min, max, opt)
	return { type = "int", min = min, max = max, opt = opt }
end
local function N(min, max, opt)
	return { type = "number", min = min, max = max, opt = opt }
end
local function S(opt)
	return { type = "string", opt = opt }
end
local function B(opt)
	return { type = "boolean", opt = opt }
end
local function E(valeurs, opt)
	return { type = "enum", valeurs = ensemble(valeurs), liste = valeurs, opt = opt }
end

M.APPAREILS = { "telephone", "tablette", "ordinateur", "console" }
M.MOBILES = { telephone = true, tablette = true }
M.RARETES = { "Commun", "Rare", "Epique", "Legendaire", "Mythique", "Divin" }
M.MONNAIES = { "Pieces", "Eclats", "Essence", "Jetons" }

-- Fonction AnalyticsService visée par catégorie (signatures à recontrôler, axe 05 §13.1)
M.FONCTIONS_ROBLOX = {
	onboarding = "LogOnboardingFunnelStepEvent",
	progression = "LogProgressionEvent",
	economie = "LogEconomyEvent",
	custom = "LogCustomEvent",
}

local CATALOGUE = {}
local NOMS = {}

-- def(nom, catégorie, taux d'échantillonnage, critique (jamais plafonné ni échantillonné), champs, contrôle croisé)
local function def(nom, categorie, taux, critique, champs, verif)
	local carte = {}
	for _, c in ipairs(champs) do
		carte[c[1]] = c[2]
	end
	CATALOGUE[nom] = {
		nom = nom,
		categorie = categorie,
		taux = taux,
		critique = critique,
		champs = champs,
		carte = carte,
		verif = verif,
	}
	table.insert(NOMS, nom)
end

local ETAPE = I(1, 16)

-- 1..9 : entrée en jeu (axe 01 §13.1)
def("onboarding_etape", "onboarding", 1, true, { { "etape", ETAPE }, { "nom", S() }, { "duree", N(0, nil, true) } })
def("tuto_etape", "custom", 1, false, {
	{ "id", S() },
	{ "entree", N(0) },
	{ "sortie", N(0) },
	{ "duree", N(0) },
	{ "aide_max", I(0, 3) },
	{ "appareil", E(M.APPAREILS) },
	{ "orientation", E({ "portrait", "paysage" }) },
	{ "fps_moyen", N(0, 1000) },
}, function(c)
	if c.sortie < c.entree then
		return "sortie_avant_entree"
	end
	return nil
end)
def("tuto_perfect_essai", "custom", 1, false, {
	{ "essai", I(1, 100) },
	{ "zone_jauge", E({ "rate", "bon", "dore" }) },
	{ "assiste", B() },
})
def("tuto_cadeau_choix", "custom", 1, false, { { "coup_id", S() }, { "temps_decision", N(0) }, { "par_defaut", B() } })
def("tuto_interruption", "custom", 1, false, { { "cause", E({ "monstre", "sac_roi" }) }, { "etape", ETAPE } })
def("tuto_abandon", "custom", 1, false, { { "etape", ETAPE }, { "etat", S(true) } })
def("tuto_passer", "custom", 1, false, { { "etape", ETAPE } })
def("tuto_reprise", "custom", 1, false, { { "etape", ETAPE } })
def("monstre_premier", "custom", 1, false, { { "contribution", N(0, 1) }, { "palier", I(0, 10) }, { "noyau_recu", B() } })
-- 10..23 : progression, économie et événements custom (axe 05 §13.1)
def("zone_reached", "progression", 1, false, { { "zone", I(1, 30) }, { "temps_cumule", N(0) }, { "boosts", I(0, 50) } })
def("renaissance", "progression", 1, false, { { "niveau", I(1, 1000000) }, { "zone", I(1, 30) } })
def("economie", "economie", 0.5, false, {
	{ "monnaie", E(M.MONNAIES) },
	{ "sens", E({ "source", "puits" }) },
	{ "montant", I(1, 1e15) },
	{ "raison", S() },
})
def("noyau_drop", "custom", 1, false, { { "rarete", E(M.RARETES) }, { "zone", I(1, 30) }, { "annonce", B() } })
def("noyau_open", "custom", 1, false, { { "rarete", E(M.RARETES) }, { "coup_id", S() } })
def("pity_trigger", "custom", 1, false, { { "compteur", I(0, 1e9) }, { "rarete", E(M.RARETES) } })
def("retour_pour_noyau", "custom", 1, false, { { "revenu", B() } })
def("boss_fin", "custom", 1, false, {
	{ "p_chapeau", N(0, 1) },
	{ "palier", I(0, 10) },
	{ "n", I(1, 100) },
	{ "victoire", B() },
	{ "passagers", I(0, 100) },
	{ "mvp", I(1, 1e15, true) },
}, function(c)
	if c.passagers > c.n then
		return "passagers_superieurs_a_n"
	end
	return nil
end)
def("roi_evenement", "custom", 1, false, { { "phase", E({ "apparition", "vaincu", "fuite" }) }, { "zone", I(1, 30) } })
def("boost_purchase", "custom", 1, false, {
	{ "boost_id", S() },
	{ "prix", I(0, 1e12) },
	{ "monnaie", E({ "Pieces", "Eclats", "Essence", "Jetons", "Robux" }) },
})
def("suspicion", "custom", 1, false, { { "regle", S() }, { "score", N(0, 1) } })
def("verrou_perdu", "custom", 1, false, { { "cause", E({ "conflit", "expiration", "battement" }) }, { "connexion", B() } })
def("creneau_saute", "custom", 1, false, { { "creneau", I(0, 1e9) } })
def("quarantaine", "custom", 1, true, { { "uuid", S() }, { "raison", S() } })
-- 24..30 : indicateurs des seuils d'alerte (axe 10 §6)
def("sauvegarde", "custom", 1, true, { { "ok", B() }, { "essai", I(1, 10) } })
def("session", "custom", 1, true, {
	{ "phase", E({ "debut", "fin" }) },
	{ "duree", N(0, nil, true) },
	{ "plateforme", E(M.APPAREILS) },
	{ "version", S() },
	{ "inattendue", B(true) },
})
def("offre_montree", "custom", 1, true, { { "offre_id", S() }, { "temps_session", N(0) } })
def("perf_echantillon", "custom", 0.1, false, {
	{ "plateforme", E(M.APPAREILS) },
	{ "fps_p5", N(0, 1000) },
	{ "fps_median", N(0, 1000) },
	{ "coup_special", B() },
	{ "particules", I(0, 100000, true) },
})
def("recu_achat", "custom", 1, true, { { "produit_id", S() }, { "accorde", B() } })
def("inventaire_plein", "custom", 1, false, { { "capacite", I(0, 100000) } })
def("anomalie", "custom", 1, true, {
	{ "type", E({ "uuid_double", "couronne_survente", "plainte_ip" }) },
	{ "detail", S(true) },
})

M.CATALOGUE = CATALOGUE
M.NOMS = NOMS
M.NB_EVENEMENTS = #NOMS

-- Valide un champ ; renvoie un code d'erreur ou nil
local function validerChamp(spec, v)
	if v == nil then
		if spec.opt then
			return nil
		end
		return "manquant"
	end
	local t = spec.type
	if t == "int" or t == "number" then
		if not estFini(v) then
			return "type"
		end
		if t == "int" and math.floor(v) ~= v then
			return "entier"
		end
		if (spec.min and v < spec.min) or (spec.max and v > spec.max) then
			return "bornes"
		end
	elseif t == "string" then
		if type(v) ~= "string" then
			return "type"
		end
		if #v == 0 or #v > M.LONGUEUR_MAX_TEXTE then
			return "longueur"
		end
	elseif t == "boolean" then
		if type(v) ~= "boolean" then
			return "type"
		end
	elseif t == "enum" then
		if type(v) ~= "string" then
			return "type"
		end
		if not spec.valeurs[v] then
			return "valeur"
		end
	end
	return nil
end

-- Valide les champs d'un événement : ok, liste d'erreurs « champ:code » (ordre déterministe)
function M.valider(nom, champs)
	local d = CATALOGUE[nom]
	if d == nil then
		return false, { "evenement_inconnu:" .. tostring(nom) }
	end
	if type(champs) ~= "table" then
		return false, { "champs_invalides" }
	end
	local erreurs = {}
	for _, c in ipairs(d.champs) do
		local code = validerChamp(c[2], champs[c[1]])
		if code then
			table.insert(erreurs, c[1] .. ":" .. code)
		end
	end
	local inconnus = {}
	for k in pairs(champs) do
		if type(k) ~= "string" or d.carte[k] == nil then
			table.insert(inconnus, tostring(k) .. ":inconnu")
		end
	end
	table.sort(inconnus)
	for _, e in ipairs(inconnus) do
		table.insert(erreurs, e)
	end
	if #erreurs == 0 and d.verif then
		local e = d.verif(champs)
		if e then
			table.insert(erreurs, e)
		end
	end
	return #erreurs == 0, erreurs
end

-- Crée un événement enveloppé (t, joueur, serveur) ; nil + erreurs si invalide
function M.creer(nom, champs, meta)
	local ok, erreurs = M.valider(nom, champs)
	if type(meta) ~= "table" then
		table.insert(erreurs, "meta:absente")
		return nil, erreurs
	end
	if not estFini(meta.t) or meta.t < 0 then
		table.insert(erreurs, "meta:t")
	end
	if not estFini(meta.joueur) or meta.joueur < 0 or math.floor(meta.joueur) ~= meta.joueur then
		table.insert(erreurs, "meta:joueur") -- 0 = événement du serveur
	end
	if meta.serveur ~= nil and type(meta.serveur) ~= "string" then
		table.insert(erreurs, "meta:serveur")
	end
	if not ok or #erreurs > 0 then
		return nil, erreurs
	end
	return {
		nom = nom,
		categorie = CATALOGUE[nom].categorie,
		t = meta.t,
		joueur = meta.joueur,
		serveur = meta.serveur,
		champs = copie(champs),
	}, nil
end

-- Descripteur d'appel AnalyticsService (le serveur fait l'appel réel)
function M.versRoblox(evt)
	local d = type(evt) == "table" and CATALOGUE[evt.nom]
	if not d then
		return nil
	end
	local r = {
		fonction = M.FONCTIONS_ROBLOX[d.categorie],
		nom = evt.nom,
		joueur = evt.joueur,
		champs = copie(evt.champs),
	}
	if d.categorie == "onboarding" and type(evt.champs) == "table" then
		r.etape = evt.champs.etape
		r.nomEtape = evt.champs.nom
	end
	return r
end

-- ===================== Échantillonnage et plafond par minute =====================

M.LIMITEUR = { plafondParMinute = 120, plafondParNomParMinute = 40 }

function M.nouveauLimiteur()
	return { minute = nil, total = 0, critiques = 0, parNom = {}, rejets = { plafond = 0, echantillon = 0 } }
end

-- Renvoie admis, nouvelEtat, (événement pondéré | raison du rejet).
-- Ordre : critique (toujours admis) -> plafond (sans tirage) -> échantillonnage (1 tirage si 0 < taux < 1).
function M.admettre(etat, evt, rng, config)
	config = config or M.LIMITEUR
	etat = etat or M.nouveauLimiteur()
	local d = type(evt) == "table" and CATALOGUE[evt.nom]
	if not d or not estFini(evt.t) then
		return false, etat, "evenement_invalide"
	end
	local minute = math.floor(evt.t / 60)
	local n = {
		minute = etat.minute,
		total = etat.total,
		critiques = etat.critiques,
		parNom = {},
		rejets = { plafond = etat.rejets.plafond, echantillon = etat.rejets.echantillon },
	}
	if n.minute == nil or minute > n.minute then
		n.minute = minute
		n.total = 0
		n.critiques = 0
	else
		-- temps rétrograde ou même minute : on reste dans la fenêtre courante
		for k, v in pairs(etat.parNom) do
			n.parNom[k] = v
		end
	end
	local nb = n.parNom[evt.nom] or 0
	if d.critique then
		n.critiques += 1
		n.parNom[evt.nom] = nb + 1
		local sortie = copie(evt)
		sortie.poids = 1
		return true, n, sortie
	end
	local plafond = config.plafondParMinute or INF
	local plafondNom = (config.plafondNom and config.plafondNom[evt.nom]) or config.plafondParNomParMinute or INF
	if n.total >= plafond or nb >= plafondNom then
		n.rejets.plafond += 1
		return false, n, "plafond"
	end
	local taux = (config.taux and config.taux[evt.nom]) or d.taux
	if not estFini(taux) or taux <= 0 then
		n.rejets.echantillon += 1
		return false, n, "echantillon"
	end
	if taux < 1 then
		local r = rng()
		if r >= taux then
			n.rejets.echantillon += 1
			return false, n, "echantillon"
		end
	else
		taux = 1
	end
	n.total += 1
	n.parNom[evt.nom] = nb + 1
	local sortie = copie(evt)
	sortie.poids = 1 / taux
	return true, n, sortie
end

-- ===================== Entonnoir d'entrée en jeu S01..S12 =====================

M.ENTONNOIR = {
	{ num = 1, code = "S01", nom = "premiere_frappe", cible = 0.98, alerte = 0.95, dureeVisee = 3 },
	{ num = 2, code = "S02", nom = "force_20", cible = 0.97, alerte = 0.93, dureeVisee = 12 },
	{ num = 3, code = "S03", nom = "premier_lancer", cible = 0.95, alerte = 0.90, dureeVisee = 15 },
	{ num = 4, code = "S04", nom = "perfect", cible = 0.92, alerte = 0.85, dureeVisee = 15 },
	{ num = 5, code = "S05", nom = "noyau_place", cible = 0.92, alerte = 0.85, dureeVisee = nil }, -- automatique
	{ num = 6, code = "S06", nom = "achat", cible = 0.90, alerte = 0.82, dureeVisee = 10 },
	{ num = 7, code = "S07", nom = "coup_choisi", cible = 0.89, alerte = 0.80, dureeVisee = 12 },
	{ num = 8, code = "S08", nom = "special_utilise", cible = 0.87, alerte = 0.78, dureeVisee = 8 },
	{ num = 9, code = "S09", nom = "force_100", cible = 0.84, alerte = 0.75, dureeVisee = 40 },
	{ num = 10, code = "S10", nom = "boss_vaincu", cible = 0.80, alerte = 0.70, dureeVisee = 45 },
	{ num = 11, code = "S11", nom = "incubation_comprise", cible = 0.79, alerte = 0.68, dureeVisee = 20 },
	{ num = 12, code = "S12", nom = "zone_2", cible = 0.75, alerte = 0.62, dureeVisee = 270 },
}

-- Agrège les événements onboarding_etape. Base = joueurs ayant S01 ; un joueur n'est compté
-- qu'une fois par étape (première occurrence en temps) ; les joueurs hors cohorte S01 sont ignorés.
function M.agregerEntonnoir(evenements)
	local atteint = {}
	for k = 1, #M.ENTONNOIR do
		atteint[k] = {}
	end
	for _, e in ipairs(evenements) do
		if e.nom == "onboarding_etape" and type(e.champs) == "table" and e.joueur ~= nil then
			local k = e.champs.etape
			local t = estFini(e.t) and e.t or 0
			if type(k) == "number" and atteint[k] then
				local a = atteint[k][e.joueur]
				if a == nil or t < a.t then
					atteint[k][e.joueur] = { t = t, duree = e.champs.duree }
				end
			end
		end
	end
	local cohorte = atteint[1]
	local base = compter(cohorte)
	local horsCohorte = {}
	local etapes, alertes = {}, {}
	for k, ref in ipairs(M.ENTONNOIR) do
		local joueurs, durees = 0, {}
		for j, a in pairs(atteint[k]) do
			if cohorte[j] then
				joueurs += 1
				if estFini(a.duree) then
					table.insert(durees, a.duree)
				end
			else
				horsCohorte[j] = true
			end
		end
		local taux = base > 0 and joueurs / base or nil
		local med = mediane(durees)
		local ligne = {
			num = ref.num,
			code = ref.code,
			nom = ref.nom,
			joueurs = joueurs,
			taux = taux,
			cible = ref.cible,
			alerte = ref.alerte,
			enAlerte = taux ~= nil and taux < ref.alerte,
			sousCible = taux ~= nil and taux < ref.cible,
			dureeMediane = med,
			dureeVisee = ref.dureeVisee,
			lent = med ~= nil and ref.dureeVisee ~= nil and med > ref.dureeVisee,
		}
		table.insert(etapes, ligne)
		if ligne.enAlerte then
			table.insert(alertes, { code = ref.code, taux = taux, seuil = ref.alerte })
		end
	end
	return { base = base, etapes = etapes, alertes = alertes, horsCohorte = compter(horsCohorte) }
end

-- ===================== Indicateurs calculés à partir d'événements =====================
-- La fenêtre (15 min, 1 h, 24 h...) est choisie par l'appelant qui fournit les événements.
-- opts = { pDivin, dureeHeures, minMonstresMvp, ecartPerfectPlateformes, surcoutAbandonMonstre }

function M.calculerIndicateurs(evenements, opts)
	opts = opts or {}
	local ind = {}
	local actifs = {}
	local uuid, couronnes, plaintes, offres5 = 0, 0, 0, 0
	local sTot, sEch = 0, 0
	local connexions, conflits = 0, 0
	local fins, inatt = 0, 0
	local durees = {}
	local rTot, rNon, produits = 0, 0, {}
	local mTot, mBas = 0, 0
	local partMax = nil
	local fpsS08 = {}
	local drops, divins, annonces = 0, 0, 0
	local jours = {}
	local nTot, pTot = 0, 0
	local groupesMvp = {}
	local macro, inv = {}, {}
	local retTot, retOui = 0, 0
	local premiers, premiersActifs = 0, 0
	local joueursEssai, perfects = {}, {}
	local passer, debutTuto = {}, {}

	for _, e in ipairs(evenements) do
		local w = estFini(e.poids) and e.poids or 1
		local c = type(e.champs) == "table" and e.champs or {}
		local j = e.joueur
		if type(j) == "number" and j > 0 then
			actifs[j] = true
		end
		local nom = e.nom
		local t = estFini(e.t) and e.t or 0
		if nom == "anomalie" then
			if c.type == "uuid_double" then
				uuid += w
			elseif c.type == "couronne_survente" then
				couronnes += w
			elseif c.type == "plainte_ip" then
				plaintes += w
			end
		elseif nom == "sauvegarde" then
			sTot += w
			if c.ok == false then
				sEch += w
			end
		elseif nom == "session" then
			if c.phase == "debut" then
				connexions += w
			elseif c.phase == "fin" then
				fins += w
				if c.inattendue == true then
					inatt += w
				end
				if estFini(c.duree) then
					table.insert(durees, c.duree)
				end
			end
		elseif nom == "verrou_perdu" then
			if c.cause == "conflit" then
				conflits += w
			end
		elseif nom == "recu_achat" then
			rTot += w
			if c.accorde == false then
				rNon += w
				if type(c.produit_id) == "string" then
					produits[c.produit_id] = true
				end
			end
		elseif nom == "offre_montree" then
			if estFini(c.temps_session) and c.temps_session < M.OFFRE_DELAI_MIN then
				offres5 += w
			end
		elseif nom == "perf_echantillon" then
			if M.MOBILES[c.plateforme] and estFini(c.fps_p5) then
				mTot += w
				if c.fps_p5 < 20 then
					mBas += w
				end
			end
			if estFini(c.particules) and (partMax == nil or c.particules > partMax) then
				partMax = c.particules
			end
			if c.plateforme == "telephone" and c.coup_special == true and estFini(c.fps_median) then
				table.insert(fpsS08, c.fps_median)
			end
		elseif nom == "noyau_drop" then
			drops += w
			if c.rarete == "Divin" then
				divins += w
				if c.annonce == true then
					annonces += w
				end
			end
		elseif nom == "boss_fin" then
			local jour = math.floor(t / 86400)
			local a = jours[jour]
			if a == nil then
				a = { n = 0, v = 0 }
				jours[jour] = a
			end
			a.n += w
			if c.victoire == true then
				a.v += w
			end
			if estFini(c.n) then
				nTot += c.n * w
				pTot += (estFini(c.passagers) and c.passagers or 0) * w
			end
			local cle = tostring(e.serveur or "?") .. "#" .. tostring(math.floor(t / 3600))
			local g = groupesMvp[cle]
			if g == nil then
				g = { total = 0, par = {} }
				groupesMvp[cle] = g
			end
			g.total += 1
			if c.mvp ~= nil then
				g.par[c.mvp] = (g.par[c.mvp] or 0) + 1
			end
		elseif nom == "suspicion" then
			if c.regle == "T34" and j ~= nil then
				macro[j] = true
			end
		elseif nom == "inventaire_plein" then
			if j ~= nil then
				inv[j] = true
			end
		elseif nom == "retour_pour_noyau" then
			retTot += w
			if c.revenu == true then
				retOui += w
			end
		elseif nom == "monstre_premier" then
			premiers += w
			if estFini(c.contribution) and c.contribution >= M.SEUIL_ACTIF then
				premiersActifs += w
			end
		elseif nom == "tuto_perfect_essai" then
			if j ~= nil then
				joueursEssai[j] = true
				if c.zone_jauge == "dore" and estFini(c.essai) then
					local p = perfects[j]
					if p == nil or c.essai < p.essai then
						perfects[j] = { essai = c.essai, assiste = c.assiste == true }
					end
				end
			end
		elseif nom == "tuto_passer" then
			if j ~= nil then
				passer[j] = true
			end
		elseif nom == "onboarding_etape" then
			if c.etape == 1 and j ~= nil then
				debutTuto[j] = true
			end
		end
	end

	ind.uuidDoubles = uuid
	ind.anomaliesCouronnes = couronnes
	ind.plaintesIP = plaintes
	ind.offresAvant5min = offres5
	if sTot > 0 then
		ind.tauxEchecSauvegarde = sEch / sTot
	end
	if connexions > 0 then
		ind.tauxConflitVerrou = conflits / connexions
	end
	if fins > 0 then
		ind.tauxCoupures = inatt / fins
	end
	local med = mediane(durees)
	if med then
		ind.sessionMedianeMin = med / 60
	end
	if rTot > 0 then
		ind.tauxRecusNonAccordes = rNon / rTot
		local l = {}
		for p in pairs(produits) do
			table.insert(l, p)
		end
		table.sort(l)
		ind.produitsNonAccordes = l
	end
	if mTot > 0 then
		ind.partFpsMobileBas = mBas / mTot
	end
	ind.particulesMax = partMax
	ind.fpsMedianTelephoneS08 = mediane(fpsS08)
	local p = opts.pDivin
	if drops > 0 and estFini(p) and p > 0 and p < 1 then
		local mu = drops * p
		local sd = math.sqrt(drops * p * (1 - p))
		ind.ecartDivinsZ = (divins - mu) / sd
	end
	if estFini(opts.dureeHeures) and opts.dureeHeures > 0 then
		ind.annoncesDivineParHeure = annonces / opts.dureeHeures
	end
	local listeJours = {}
	for jour, a in pairs(jours) do
		if a.n > 0 then
			table.insert(listeJours, { jour = jour, taux = a.v / a.n })
		end
	end
	table.sort(listeJours, function(a, b)
		return a.jour < b.jour
	end)
	if #listeJours > 0 then
		ind.victoiresParJour = listeJours
	end
	if nTot > 0 then
		ind.partPassagers = pTot / nTot
	end
	local minM = opts.minMonstresMvp or M.MIN_MONSTRES_MVP
	local pire = nil
	for _, g in pairs(groupesMvp) do
		if g.total >= minM then
			for _, nb in pairs(g.par) do
				local part = nb / g.total
				if pire == nil or part > pire then
					pire = part
				end
			end
		end
	end
	ind.partMvpDominant = pire
	local nbActifs = compter(actifs)
	if nbActifs > 0 then
		ind.tauxMacro = compter(macro) / nbActifs
		ind.tauxInventairePlein = compter(inv) / nbActifs
	end
	if retTot > 0 then
		ind.tauxRetourNoyau = retOui / retTot
	end
	if premiers > 0 then
		ind.tauxActifsPremierMonstre = premiersActifs / premiers
	end
	local nE = compter(joueursEssai)
	if nE > 0 then
		local ok12, nD, assistes = 0, 0, 0
		for _, pf in pairs(perfects) do
			nD += 1
			if pf.essai <= 2 then
				ok12 += 1
			end
			if pf.assiste then
				assistes += 1
			end
		end
		ind.tauxPerfect12 = ok12 / nE
		if nD > 0 then
			ind.tauxPerfectAssistes = assistes / nD
		end
	end
	local nDeb = compter(debutTuto)
	if nDeb > 0 then
		local nP = 0
		for jj in pairs(passer) do
			if debutTuto[jj] then
				nP += 1
			end
		end
		ind.tauxPasser = nP / nDeb
	end
	-- Indicateurs mesurés ailleurs (comparaisons de cohortes), transmis par l'appelant
	if estFini(opts.ecartPerfectPlateformes) then
		ind.ecartPerfectPlateformes = opts.ecartPerfectPlateformes
	end
	if estFini(opts.surcoutAbandonMonstre) then
		ind.surcoutAbandonMonstre = opts.surcoutAbandonMonstre
	end
	return ind
end

-- ===================== Seuils d'alerte (axe 10 §6 + axe 01 §13.3) =====================

M.SEUILS = {
	{ id = "uuid_double", categorie = "economie", ind = "uuidDoubles", op = ">=", seuil = 1,
		action = "Coupure immédiate TRADE_ENABLED et MARKET_ENABLED, audit", coupeFlags = { "TRADE_ENABLED", "MARKET_ENABLED" } },
	{ id = "echecs_sauvegarde", categorie = "donnees", ind = "tauxEchecSauvegarde", op = ">", seuil = 0.01,
		action = "Mode prudent (échanges et Renaissance bloqués), enquête" },
	{ id = "conflits_verrou", categorie = "donnees", ind = "tauxConflitVerrou", op = ">", seuil = 0.005,
		action = "Vérifier l'expiration et le battement du verrou" },
	{ id = "recus_non_accordes", categorie = "economie", ind = "tauxRecusNonAccordes", op = ">", seuil = 0.005,
		action = "Stopper les ventes du produit concerné" },
	{ id = "offre_avant_5min", categorie = "ethique", ind = "offresAvant5min", op = ">=", seuil = 1,
		action = "Bug éthique : corriger sous 24 h" },
	{ id = "coupures", categorie = "technique", ind = "tauxCoupures", op = ">", seuil = 0.05,
		action = "Comparer par plateforme et par version" },
	{ id = "fps_mobile", categorie = "technique", ind = "partFpsMobileBas", op = ">", seuil = 0.20,
		action = "Baisser la qualité des VFX par défaut" },
	{ id = "particules", categorie = "technique", ind = "particulesMax", op = ">", seuil = 150,
		action = "Correctif du coup" },
	{ id = "divins_ecart", categorie = "economie", ind = "ecartDivinsZ", op = "abs>", seuil = 3,
		action = "Contrôle du générateur et de la table" },
	{ id = "annonces_divine", categorie = "economie", ind = "annoncesDivineParHeure", op = ">", seuil = 20,
		action = "Contrôle de la Chance et des exploits" },
	{ id = "victoires_monstres", categorie = "equilibrage", ind = "victoiresParJour", op = "hors2j", seuil = { 0.60, 0.75 },
		action = "Ajuster les PV (k)" },
	{ id = "passagers", categorie = "equilibrage", ind = "partPassagers", op = ">", seuil = 0.30,
		action = "Vérifier C15, C16 et le seuil de 5 %" },
	{ id = "meme_mvp", categorie = "equilibrage", ind = "partMvpDominant", op = ">", seuil = 0.50,
		action = "Enquête « domination »" },
	{ id = "macro", categorie = "antitriche", ind = "tauxMacro", op = ">", seuil = 0.005,
		action = "Recaler T34 (faux positifs probables)" },
	{ id = "inventaire_plein", categorie = "equilibrage", ind = "tauxInventairePlein", op = ">", seuil = 0.10,
		action = "Revoir le débit de Noyaux (C4)" },
	{ id = "couronnes", categorie = "economie", ind = "anomaliesCouronnes", op = ">=", seuil = 1,
		action = "Arrêt du drop" },
	{ id = "session_mediane", categorie = "retention", ind = "sessionMedianeMin", op = "<", seuil = 9.8,
		action = "Recul de la dernière mise à jour" },
	{ id = "retour_noyau", categorie = "retention", ind = "tauxRetourNoyau", op = "<", seuil = 0.45,
		action = "Voir critères V3 K.4" },
	{ id = "plainte_ip", categorie = "juridique", ind = "plaintesIP", op = ">=", seuil = 1,
		action = "Plan de 24 h (§8.4)" },
	-- Santé de l'entrée en jeu (axe 01 §13.3)
	{ id = "perfect_12", categorie = "sante", ind = "tauxPerfect12", op = "<", seuil = 0.40,
		action = "Élargir la zone dorée de 10 points" },
	{ id = "perfect_assistes", categorie = "sante", ind = "tauxPerfectAssistes", op = ">", seuil = 0.10,
		action = "Problème de latence ou de compréhension" },
	{ id = "ecart_perfect_plateformes", categorie = "sante", ind = "ecartPerfectPlateformes", op = ">", seuil = 25,
		action = "Élargir la fenêtre sur mobile" },
	{ id = "actifs_premier_monstre", categorie = "sante", ind = "tauxActifsPremierMonstre", op = "<", seuil = 0.60,
		action = "La parade du §8.3 ne suffit pas" },
	{ id = "abandon_monstre", categorie = "sante", ind = "surcoutAbandonMonstre", op = ">", seuil = 2,
		action = "Retarder le monstre pour les nouveaux" },
	{ id = "passer", categorie = "sante", ind = "tauxPasser", op = ">", seuil = 0.25,
		action = "Le tutoriel est trop long" },
	{ id = "fps_s08", categorie = "sante", ind = "fpsMedianTelephoneS08", op = "<", seuil = 30,
		action = "Alléger le coup spécial sur mobile" },
}

local function hors(s, x)
	return x < s.seuil[1] or x > s.seuil[2]
end

local function declenche(s, v)
	if s.op == "hors2j" then
		if type(v) ~= "table" then
			return false
		end
		for i = 2, #v do
			local a, b = v[i - 1], v[i]
			if estFini(a.taux) and estFini(b.taux) and b.jour == a.jour + 1 and hors(s, a.taux) and hors(s, b.taux) then
				return true
			end
		end
		return false
	end
	if not estFini(v) then
		return false
	end
	if s.op == ">=" then
		return v >= s.seuil
	elseif s.op == ">" then
		return v > s.seuil
	elseif s.op == "<" then
		return v < s.seuil
	elseif s.op == "abs>" then
		return math.abs(v) > s.seuil
	end
	return false
end

-- Évalue les seuils ; un indicateur absent (nil) n'est pas évalué. Ordre = ordre de M.SEUILS.
function M.evaluerAlertes(ind)
	local alertes = {}
	ind = ind or {}
	for _, s in ipairs(M.SEUILS) do
		local v = ind[s.ind]
		if v ~= nil and declenche(s, v) then
			table.insert(alertes, {
				id = s.id,
				categorie = s.categorie,
				valeur = copie(v),
				seuil = copie(s.seuil),
				action = s.action,
				coupeFlags = copie(s.coupeFlags),
			})
		end
	end
	return alertes
end

return M
