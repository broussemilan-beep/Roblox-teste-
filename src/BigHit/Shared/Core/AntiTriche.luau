--!nonstrict
-- AntiTriche : suspicion statistique sur les lancers (AXE 05 §7.3) et anti-macro par
-- l'ÉCART AU BATTEMENT (décision de Milan : pas d'intervalle constant, car le jeu
-- récompense la régularité). JAMAIS de bannissement automatique : au plus une
-- exclusion des classements et une revue humaine.
-- Module PUR : chaque appel renvoie un NOUVEL état ; l'ancien n'est jamais modifié.
local M = {}

M.DEFAUTS = {
	fenetreLancers = 100, -- statistiques par blocs de 100 lancers
	seuilTauxPerfect = 0.92, -- > 92 % de Perfect (critique compris) : +1
	seuilEcartTypeS = 0.008, -- écart-type des écarts < 8 ms : +2
	seuilColleBorne = 0.50, -- > 50 % de relâchés collés à la tolérance : +1
	pointsTauxPerfect = 1,
	pointsEcartType = 2,
	pointsColleBorne = 1,
	fenetresRetenues = 2, -- la suspicion additionne les 2 derniers blocs de lancers
	fenetreFrappes = 20, -- anti-macro par blocs de 20 frappes
	seuilMacroEcartTypeS = 0.006, -- écart-type au battement < 6 ms : macro
	pointsMacro = 1,
	blocsFrappesRetenus = 5, -- un bloc macro compte pendant les 5 derniers blocs (100 frappes)
	seuilExclusion = 5,
	maxIds = 256, -- mémoire bornée des identifiants d'événements déjà vus
}

local function lire(cfg, cle)
	if type(cfg) == "table" and cfg[cle] ~= nil then
		return cfg[cle]
	end
	return M.DEFAUTS[cle]
end

local function fini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function copieListe(l)
	local r = {}
	for i, v in ipairs(l) do
		r[i] = v
	end
	return r
end

local function copieEtat(etat)
	local ids = {}
	for k, v in pairs(etat.ids) do
		ids[k] = v
	end
	return {
		lancers = copieListe(etat.lancers),
		frappes = copieListe(etat.frappes),
		fenetresLancers = copieListe(etat.fenetresLancers),
		blocsFrappes = copieListe(etat.blocsFrappes),
		nLancers = etat.nLancers,
		nFrappes = etat.nFrappes,
		signale = etat.signale,
		ids = ids,
		ordreIds = copieListe(etat.ordreIds),
	}
end

-- Écart-type (population) d'une liste de nombres ; 0 pour une liste vide.
function M.ecartType(liste)
	local n = #liste
	if n == 0 then
		return 0
	end
	local somme = 0
	for _, v in ipairs(liste) do
		somme += v
	end
	local moyenne = somme / n
	local acc = 0
	for _, v in ipairs(liste) do
		acc += (v - moyenne) ^ 2
	end
	return math.sqrt(acc / n)
end

-- Écart SIGNÉ (s) entre une frappe et le battement le plus proche, dans [-p/2, p/2).
-- origineS : heure serveur d'un battement ; periodeS : période du rythme.
-- Renvoie nil si une entrée est invalide.
function M.ecartAuBattement(tFrappe, origineS, periodeS)
	if not fini(tFrappe) or not fini(origineS) or not fini(periodeS) or periodeS <= 0 then
		return nil
	end
	local d = (tFrappe - origineS) % periodeS
	if d >= periodeS / 2 then
		d -= periodeS
	end
	return d
end

function M.nouveau()
	return {
		lancers = {}, -- bloc de lancers en cours : { ecartS, perfect, colleBorne }
		frappes = {}, -- bloc de frappes en cours : écarts signés au battement
		fenetresLancers = {}, -- derniers blocs évalués : { indice, points, raisons, mesures }
		blocsFrappes = {}, -- derniers blocs de frappes évalués : { macro, ecartType }
		nLancers = 0,
		nFrappes = 0,
		signale = false, -- reste vrai jusqu'à la revue humaine (leverSignalement)
		ids = {},
		ordreIds = {},
	}
end

local function evaluerLancers(lancers, cfg)
	local n = #lancers
	local nPerfect, nColle, ecarts = 0, 0, {}
	for i, l in ipairs(lancers) do
		if l.perfect then
			nPerfect += 1
		end
		if l.colleBorne then
			nColle += 1
		end
		ecarts[i] = l.ecartS
	end
	local taux, et, colle = nPerfect / n, M.ecartType(ecarts), nColle / n
	local points, raisons = 0, {}
	if taux > lire(cfg, "seuilTauxPerfect") then
		points += lire(cfg, "pointsTauxPerfect")
		table.insert(raisons, "taux_perfect")
	end
	if et < lire(cfg, "seuilEcartTypeS") then
		points += lire(cfg, "pointsEcartType")
		table.insert(raisons, "ecart_type_faible")
	end
	if colle > lire(cfg, "seuilColleBorne") then
		points += lire(cfg, "pointsColleBorne")
		table.insert(raisons, "colle_borne")
	end
	return points, raisons, { tauxPerfect = taux, ecartTypeS = et, tauxColle = colle }
end

-- Points et raisons tirés des blocs retenus (sans tenir compte du signalement collant).
local function calculer(etat, cfg)
	local points, raisons, vues = 0, {}, {}
	for _, f in ipairs(etat.fenetresLancers) do
		points += f.points
		for _, r in ipairs(f.raisons) do
			if not vues[r] then
				vues[r] = true
				table.insert(raisons, r)
			end
		end
	end
	local macro = false
	for _, b in ipairs(etat.blocsFrappes) do
		if b.macro then
			macro = true
		end
	end
	if macro then
		points += lire(cfg, "pointsMacro")
		table.insert(raisons, "macro_battement")
	end
	return points, raisons, macro
end

-- Enregistre un événement et renvoie un NOUVEL état.
--   { type = "lancer", ecartS, qualite, colleBorne?, id? }  (champs issus de Perfect.juger)
--   { type = "frappe", t, origineS, periodeS, id? }  ou  { type = "frappe", ecartBattementS, id? }
-- Un événement invalide ou déjà vu (même id) renvoie l'état reçu, inchangé.
function M.enregistrer(etat, evenement, cfg)
	if type(etat) ~= "table" or type(etat.lancers) ~= "table" then
		error("AntiTriche.enregistrer : état invalide")
	end
	if type(evenement) ~= "table" then
		return etat
	end
	local id = evenement.id
	if id ~= nil and etat.ids[id] then
		return etat -- idempotence : déjà compté
	end

	local entree
	if evenement.type == "lancer" then
		local e, q = evenement.ecartS, evenement.qualite
		if not fini(e) or e < 0 or type(q) ~= "string" then
			return etat
		end
		entree = { ecartS = e, perfect = (q == "perfect" or q == "critique"), colleBorne = evenement.colleBorne == true }
	elseif evenement.type == "frappe" then
		local d = evenement.ecartBattementS
		if d == nil then
			d = M.ecartAuBattement(evenement.t, evenement.origineS, evenement.periodeS)
		end
		if not fini(d) then
			return etat
		end
		entree = d
	else
		return etat
	end

	local n = copieEtat(etat)
	if id ~= nil then
		n.ids[id] = true
		table.insert(n.ordreIds, id)
		while #n.ordreIds > lire(cfg, "maxIds") do
			local ancien = table.remove(n.ordreIds, 1)
			n.ids[ancien] = nil
		end
	end

	if evenement.type == "lancer" then
		table.insert(n.lancers, entree)
		n.nLancers += 1
		local taille = lire(cfg, "fenetreLancers")
		if #n.lancers >= taille then
			local points, raisons, mesures = evaluerLancers(n.lancers, cfg)
			table.insert(n.fenetresLancers, { indice = n.nLancers // taille, points = points, raisons = raisons, mesures = mesures })
			while #n.fenetresLancers > lire(cfg, "fenetresRetenues") do
				table.remove(n.fenetresLancers, 1)
			end
			n.lancers = {}
		end
	else
		table.insert(n.frappes, entree)
		n.nFrappes += 1
		if #n.frappes >= lire(cfg, "fenetreFrappes") then
			local et = M.ecartType(n.frappes)
			table.insert(n.blocsFrappes, { macro = et < lire(cfg, "seuilMacroEcartTypeS"), ecartTypeS = et })
			while #n.blocsFrappes > lire(cfg, "blocsFrappesRetenus") do
				table.remove(n.blocsFrappes, 1)
			end
			n.frappes = {}
		end
	end

	local points = calculer(n, cfg)
	if points >= lire(cfg, "seuilExclusion") then
		n.signale = true
	end
	return n
end

-- Renvoie (points, raisons, decision). La décision ne contient JAMAIS de bannissement.
function M.suspicion(etat, cfg)
	local points, raisons, macro = calculer(etat, cfg)
	local exclu = etat.signale or points >= lire(cfg, "seuilExclusion")
	if etat.signale and points < lire(cfg, "seuilExclusion") then
		table.insert(raisons, "signalement_en_attente_de_revue")
	end
	return points, raisons, {
		exclureClassements = exclu,
		revueHumaine = exclu,
		journal = if points > 0 or exclu then "suspicion" else nil,
		bannissement = false,
		ignorerFrappesBoss = macro,
	}
end

-- Après revue humaine favorable : on efface les blocs évalués et le signalement.
function M.leverSignalement(etat)
	local n = copieEtat(etat)
	n.signale = false
	n.fenetresLancers = {}
	n.blocsFrappes = {}
	return n
end

return M
