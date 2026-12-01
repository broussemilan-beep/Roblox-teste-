--!nonstrict
-- Incubation.luau : cycle de vie complet d'un NOYAU (AXE 05 §3 et §4.10, V3 §B.2 à §B.5, V5 §3).
--   Obtention : le Noyau est TIRÉ ET SCELLÉ au drop (Hatch.roll : rang, variante, Puissance ; coup de la zone au rang tiré).
--   -> File d'attente (60 Noyaux au maximum, incubateurs compris).
--   -> Incubateur (3 au départ, 5 au maximum) -> mûr -> révélation (aucun nouveau tirage).
-- Ouverture immédiate en Robux : le prix dépend du temps restant (jamais du rang) ; le Noyau est marqué `paye`.
-- Module PUR : aucun service Roblox. L'heure `now` (secondes) et l'aléa `rng() -> [0,1)` sont des paramètres.
-- Aucune fonction ne modifie ses entrées : elles renvoient de nouvelles tables.
-- Erreurs métier : (nil, CODE). Le contenu scellé n'est JAMAIS inclus dans les vues client.
local Hatch = require(script.Parent.Hatch)

local M = {}

---------------------------------------------------------------------------
-- Identifiants
---------------------------------------------------------------------------
-- Rangs dans l'ordre de Hatch.RANGS (index 1 à 8) ; « celeste » correspond au « Cosmique » de V3 §B.3.
local RANG_IDS = { "commun", "peu_commun", "rare", "epique", "legendaire", "mythique", "celeste", "divin" }
local RANG_INDEX = {}
for i, id in ipairs(RANG_IDS) do
	RANG_INDEX[id] = i
end
M.RANG_IDS = RANG_IDS

-- Variantes tirées à l'ouverture, dans l'ordre de Hatch.VARIANTES.
local VARIANTE_IDS = { "normale", "argent", "or", "arc_en_ciel" }
local VARIANTE_INDEX = {}
for i, id in ipairs(VARIANTE_IDS) do
	VARIANTE_INDEX[id] = i
end
local VARIANTE_PAR_NOM = { ["Normal"] = "normale", ["Argent"] = "argent", ["Or"] = "or", ["Arc-en-ciel"] = "arc_en_ciel" }
M.VARIANTE_IDS = VARIANTE_IDS

M.SOURCES = { lancer = true, boss = true, quete = true, raid = true, robux = true }

-- États d'un Noyau et transitions autorisées. "payer" = autorisée uniquement si le Noyau est payé en Robux.
M.ETATS = { ATTENTE = "attente", INCUBATION = "incubation", PRET = "pret", REVELE = "revele" }
M.TRANSITIONS = {
	attente = { incubation = "placer", revele = "payer" },
	incubation = { pret = "temps", revele = "payer" },
	pret = { revele = "ouvrir" },
	revele = {}, -- état terminal : jamais de retour, jamais de second tirage
}

---------------------------------------------------------------------------
-- Configuration (constantes de V3 §B.3 à §B.5)
---------------------------------------------------------------------------
M.CONFIG = {
	DUREES = { -- secondes (V3 §B.3)
		commun = 10,
		peu_commun = 60,
		rare = 300,
		epique = 1200,
		legendaire = 3600,
		mythique = 10800,
		celeste = 21600,
		divin = 72000,
	},
	FACTEUR_PASS = 0.5, -- pass Incubation ×2
	FACTEUR_EVENEMENT = 0.5, -- événement d'incubation
	PLANCHER_DUREE = 0.25, -- la durée ne descend jamais sous 25 % de la durée de base
	REDUCTION_LANCER = { rate = 0, bien = 15, perfect = 20, critique = 30 }, -- V3 §B.4
	REDUCTION_BOSS = 180,
	SABLIER_S = 3600,
	PLAFOND_REDUCTION = 0.6, -- au moins 40 % de la durée s'écoule en temps réel
	PALIERS_PRIX = { -- V3 §B.5 : temps restant maximal -> prix en R$
		{ maxS = 600, prix = 9 },
		{ maxS = 3600, prix = 25 },
		{ maxS = 10800, prix = 49 },
		{ maxS = 21600, prix = 79 },
		{ maxS = 43200, prix = 129 },
		{ maxS = 72000, prix = 179 },
	},
	MAX_NOYAUX = 60,
	INCUBATEURS_BASE = 3,
	INCUBATEURS_MAX = 5,
	LOT_MAX = 5,
	HISTORIQUE_MAX = 200, -- uuids déjà tirés (FIFO) : interdit un second tirage pour le même uuid
	ZONES = 30,
	BANNIERE_DEFAUT = "standard",
	-- Pitié ferme tenue par le SERVEUR (compteur clé = banniere..":"..seuil, AXE 05 §4.9) :
	-- au seuil-ième drop consécutif sans rang >= rangMin, le rang est forcé à rangMin.
	PITIE = {
		{ rangMin = 4, seuil = 60 },
		{ rangMin = 5, seuil = 150 },
	},
}

-- Copie profonde (pas de cycles).
local function copie(t)
	if type(t) ~= "table" then
		return t
	end
	local r = {}
	for k, v in pairs(t) do
		r[k] = copie(v)
	end
	return r
end
M.copie = copie

-- Configuration dérivée : copie de CONFIG avec des clés surchargées (pour les tests et les événements).
function M.config(surcharges)
	local c = copie(M.CONFIG)
	for k, v in pairs(surcharges or {}) do
		c[k] = copie(v)
	end
	return c
end

local function estEntier(x)
	return type(x) == "number" and x == x and x % 1 == 0
end

function M.rangIndex(rang)
	return RANG_INDEX[rang]
end

function M.transitionPermise(de, vers, paye)
	local t = M.TRANSITIONS[de]
	if not t then
		return false
	end
	local regle = t[vers]
	if not regle then
		return false
	end
	if regle == "payer" then
		return paye == true
	end
	return true
end

---------------------------------------------------------------------------
-- Coups : exactement un coup par (zone, rang)
---------------------------------------------------------------------------
-- Construit l'index [zone][rang] -> id à partir de LOADED.Coups. Refuse les doublons, les trous et les champs invalides.
function M.indexerCoups(coups, nbZones)
	nbZones = nbZones or M.CONFIG.ZONES
	if type(coups) ~= "table" then
		return nil, "COUPS_INVALIDES"
	end
	local index, ids = {}, {}
	for _, c in ipairs(coups) do
		if type(c) ~= "table" then
			return nil, "COUP_INVALIDE"
		end
		local z, r, id = c.zone, c.rang, c.id
		if not estEntier(z) or z < 1 or z > nbZones or not estEntier(r) or r < 1 or r > #RANG_IDS then
			return nil, "COUP_INVALIDE"
		end
		if type(id) ~= "string" or id == "" then
			return nil, "COUP_INVALIDE"
		end
		if ids[id] then
			return nil, "ID_DOUBLON"
		end
		ids[id] = true
		index[z] = index[z] or {}
		if index[z][r] then
			return nil, "COUP_DOUBLON"
		end
		index[z][r] = id
	end
	for z = 1, nbZones do
		for r = 1, #RANG_IDS do
			if not (index[z] and index[z][r]) then
				return nil, "COUP_MANQUANT"
			end
		end
	end
	return { zones = nbZones, coups = index }, nil
end

---------------------------------------------------------------------------
-- Tirage au drop (scellé)
---------------------------------------------------------------------------
local function ctxValide(ctx, index)
	if type(ctx) ~= "table" or type(index) ~= "table" or type(index.coups) ~= "table" then
		return false
	end
	if not estEntier(ctx.zone) or ctx.zone < 1 or ctx.zone > (index.zones or 0) then
		return false
	end
	if type(ctx.uuid) ~= "string" or ctx.uuid == "" then
		return false
	end
	if type(ctx.now) ~= "number" or ctx.now ~= ctx.now then
		return false
	end
	if not M.SOURCES[ctx.source] then
		return false
	end
	if ctx.garantieMin ~= nil and not RANG_INDEX[ctx.garantieMin] then
		return false
	end
	if ctx.L ~= nil and (type(ctx.L) ~= "number" or ctx.L ~= ctx.L) then
		return false
	end
	if ctx.banniere ~= nil and type(ctx.banniere) ~= "string" then
		return false
	end
	return true
end

-- ctx = { zone, banniere?, L?, compteurs?, garantieMin?, uuid, now, source }.
-- Renvoie (NoyauEnAttente, nouveaux compteurs) ou (nil, code). Consomme EXACTEMENT 4 appels à rng (ceux de Hatch.roll),
-- et 0 si le contexte est invalide. Garantie minimale (boss) = tirage CONDITIONNEL avec le même premier tirage.
function M.tirerNoyau(ctx, index, cfg, rng)
	cfg = cfg or M.CONFIG
	if type(rng) ~= "function" or not ctxValide(ctx, index) then
		return nil, "CTX_INVALIDE"
	end
	local L = ctx.L or 1
	local banniere = ctx.banniere or cfg.BANNIERE_DEFAUT
	local compteurs = copie(ctx.compteurs or {})
	local minG = ctx.garantieMin and RANG_INDEX[ctx.garantieMin] or 1

	-- Part cumulée des rangs sous la garantie : le premier tirage u est ramené dans [a, 1).
	local a = 0
	if minG > 1 then
		local total, sous = 0, 0
		for i, x in ipairs(Hatch.weights(L)) do
			total += x
			if i < minG then
				sous += x
			end
		end
		a = total > 0 and sous / total or 0
	end
	local premier = true
	local function rngTire()
		local u = rng()
		if premier then
			premier = false
			if a > 0 then
				u = a + u * (1 - a)
			end
		end
		return u
	end

	local res = Hatch.roll(rngTire, L)
	local rang = math.max(res.rank, minG) -- garde contre l'arrondi flottant à la frontière

	-- Pitié ferme
	local regles = cfg.PITIE or {}
	for _, regle in ipairs(regles) do
		local cle = banniere .. ":" .. tostring(regle.seuil)
		if (compteurs[cle] or 0) + 1 >= regle.seuil and rang < regle.rangMin then
			rang = regle.rangMin
		end
	end
	for _, regle in ipairs(regles) do
		local cle = banniere .. ":" .. tostring(regle.seuil)
		if rang >= regle.rangMin then
			compteurs[cle] = 0
		else
			compteurs[cle] = (compteurs[cle] or 0) + 1
		end
	end

	local coupId = index.coups[ctx.zone] and index.coups[ctx.zone][rang]
	if not coupId then
		return nil, "COUP_INTROUVABLE"
	end
	local noyau = {
		uuid = ctx.uuid,
		zone = ctx.zone,
		rang = RANG_IDS[rang],
		banniere = banniere,
		source = ctx.source,
		obtenuLe = ctx.now,
		scelle = { coupId = coupId, variante = VARIANTE_PAR_NOM[res.variant], puissance = res.power },
		incubateur = nil,
		debut = nil,
		dureeS = nil,
		reductionS = 0,
		paye = false,
	}
	return noyau, compteurs
end

---------------------------------------------------------------------------
-- Durées, temps restant, réductions, prix
---------------------------------------------------------------------------
-- Durée d'incubation en secondes (entier), avec un plancher de 25 % de la durée de base.
function M.duree(rang, passIncub, evenementIncub, cfg)
	cfg = cfg or M.CONFIG
	local base = cfg.DUREES[rang]
	if base == nil then
		return nil, "RANG_INVALIDE"
	end
	local f = 1
	if passIncub then
		f *= cfg.FACTEUR_PASS
	end
	if evenementIncub then
		f *= cfg.FACTEUR_EVENEMENT
	end
	f = math.max(f, cfg.PLANCHER_DUREE)
	return math.max(1, math.ceil(base * f - 1e-9))
end

local function plafond(n, cfg)
	return math.floor((n.dureeS or 0) * cfg.PLAFOND_REDUCTION + 1e-9)
end
M.plafondReduction = function(n, cfg)
	return plafond(n, cfg or M.CONFIG)
end

-- nil si le Noyau n'est pas dans un incubateur. L'incubation continue hors ligne (temps réel).
function M.tempsRestant(n, now)
	if n.incubateur == nil or n.debut == nil or n.dureeS == nil then
		return nil
	end
	local ecoule = math.max(0, now - n.debut) -- horloge en retard : rien d'écoulé
	return math.max(0, n.dureeS - (n.reductionS or 0) - ecoule)
end

function M.estMur(n, now)
	local r = M.tempsRestant(n, now)
	return r ~= nil and r <= 0
end

function M.etatNoyau(n, now)
	if n.incubateur == nil then
		return M.ETATS.ATTENTE
	end
	if M.estMur(n, now) then
		return M.ETATS.PRET
	end
	return M.ETATS.INCUBATION
end

-- Réduction plafonnée à 60 % de la durée. Renvoie (nouveau Noyau, gain effectif en secondes).
function M.reduire(n, secondes, cfg)
	cfg = cfg or M.CONFIG
	local r = copie(n)
	if r.incubateur == nil or r.dureeS == nil or type(secondes) ~= "number" or not (secondes > 0) then
		return r, 0
	end
	local avant = r.reductionS or 0
	r.reductionS = math.min(avant + secondes, plafond(r, cfg))
	r.reductionS = math.max(r.reductionS, avant)
	return r, r.reductionS - avant
end

-- Prix en R$ selon le temps restant (jamais selon le rang). 0 si mûr ; au-delà du dernier palier : dernier prix.
function M.prixOuverture(restantS, cfg)
	cfg = cfg or M.CONFIG
	if type(restantS) ~= "number" or restantS ~= restantS then
		return nil
	end
	if restantS <= 0 then
		return 0
	end
	local paliers = cfg.PALIERS_PRIX
	for _, p in ipairs(paliers) do
		if restantS <= p.maxS then
			return p.prix
		end
	end
	return paliers[#paliers].prix
end

-- Prix d'ouverture immédiate d'un Noyau : en attente, le temps restant est sa durée complète.
-- opts = { passIncub, evenementIncub }.
function M.prixNoyau(n, now, opts, cfg)
	cfg = cfg or M.CONFIG
	opts = opts or {}
	local etat = M.etatNoyau(n, now)
	if etat == M.ETATS.PRET then
		return 0
	end
	local restant
	if etat == M.ETATS.ATTENTE then
		restant = M.duree(n.rang, opts.passIncub, opts.evenementIncub, cfg)
	else
		restant = M.tempsRestant(n, now)
	end
	return M.prixOuverture(restant, cfg)
end

---------------------------------------------------------------------------
-- Révélation (aucun tirage : lit le contenu scellé)
---------------------------------------------------------------------------
function M.reveler(n, now, cfg)
	if type(n) ~= "table" or type(n.scelle) ~= "table" or type(n.scelle.coupId) ~= "string" then
		return nil, "NOYAU_CORROMPU"
	end
	if not (n.paye == true or M.estMur(n, now)) then
		return nil, "PAS_MUR"
	end
	return {
		uuid = n.uuid,
		coupId = n.scelle.coupId,
		rang = n.rang,
		variante = n.scelle.variante,
		puissance = n.scelle.puissance,
		tier = 1,
		relances = 0,
		serie = nil,
		banniere = n.banniere,
		zoneOrigine = n.zone,
		source = n.source,
		origine = "drop",
		lie = false,
		paye = n.paye == true,
		recuLe = now,
		nonEchangeableJusqua = now,
		favori = false,
	}
end

-- Paramètres de l'animation de révélation (V5 §3) et bandeau de chance (Hatch.baseN / Hatch.banner).
function M.sequenceRevelation(ex)
	local r = RANG_INDEX[ex.rang]
	if not r then
		return nil, "RANG_INVALIDE"
	end
	local v = VARIANTE_INDEX[ex.variante]
	local dureeS = (r <= 4 and 1.5) or (r >= 8 and 9) or 6
	local cache = (r >= 7 and 0.7) or (r == 6 and 0.5) or (r == 5 and 0.3) or 0
	local n = v and Hatch.baseN(r, v, ex.puissance) or nil
	local bandeau, portee = nil, nil
	if n then
		bandeau, portee = Hatch.banner(n)
	end
	return {
		dureeS = dureeS,
		accelere = r <= 4,
		lettresCachees = cache,
		fondSombre = r >= 6,
		baseN = n,
		bandeau = bandeau,
		portee = portee,
	}
end

---------------------------------------------------------------------------
-- État d'incubation d'un joueur
---------------------------------------------------------------------------
function M.nombreIncubateurs(achatZone5, renaissances, cfg)
	cfg = cfg or M.CONFIG
	local n = cfg.INCUBATEURS_BASE
	if achatZone5 then
		n += 1
	end
	if (renaissances or 0) >= 2 then
		n += 1
	end
	return math.min(n, cfg.INCUBATEURS_MAX)
end

function M.nouvelEtat(nbIncubateurs, cfg)
	cfg = cfg or M.CONFIG
	local nb = math.clamp(nbIncubateurs or cfg.INCUBATEURS_BASE, cfg.INCUBATEURS_BASE, cfg.INCUBATEURS_MAX)
	return { incubateurs = nb, noyaux = {}, compteurs = {}, historique = {} }
end

function M.definirIncubateurs(etat, nb, cfg)
	cfg = cfg or M.CONFIG
	if not estEntier(nb) or nb < cfg.INCUBATEURS_BASE or nb > cfg.INCUBATEURS_MAX then
		return nil, "INCUBATEURS_INVALIDES"
	end
	if nb < etat.incubateurs then
		return nil, "REDUCTION_INTERDITE"
	end
	local e = copie(etat)
	e.incubateurs = nb
	return e
end

local function trouver(etat, uuid)
	for i, n in ipairs(etat.noyaux) do
		if n.uuid == uuid then
			return i
		end
	end
	return nil
end

local function dejaTire(etat, uuid)
	if trouver(etat, uuid) then
		return true
	end
	for _, u in ipairs(etat.historique or {}) do
		if u == uuid then
			return true
		end
	end
	return false
end

function M.valider(etat, cfg)
	cfg = cfg or M.CONFIG
	if type(etat) ~= "table" or type(etat.noyaux) ~= "table" then
		return false, "ETAT_INVALIDE"
	end
	if #etat.noyaux > cfg.MAX_NOYAUX then
		return false, "TROP_DE_NOYAUX"
	end
	if not estEntier(etat.incubateurs) or etat.incubateurs < cfg.INCUBATEURS_BASE or etat.incubateurs > cfg.INCUBATEURS_MAX then
		return false, "INCUBATEURS_INVALIDES"
	end
	local vus, slots = {}, {}
	for _, n in ipairs(etat.noyaux) do
		if type(n.uuid) ~= "string" or vus[n.uuid] then
			return false, "UUID_DOUBLON"
		end
		vus[n.uuid] = true
		if not RANG_INDEX[n.rang] or type(n.scelle) ~= "table" then
			return false, "NOYAU_INVALIDE"
		end
		if n.incubateur ~= nil then
			if not estEntier(n.incubateur) or n.incubateur < 1 or n.incubateur > etat.incubateurs or slots[n.incubateur] then
				return false, "INCUBATEUR_INVALIDE"
			end
			slots[n.incubateur] = true
			if type(n.debut) ~= "number" or type(n.dureeS) ~= "number" then
				return false, "NOYAU_INVALIDE"
			end
			if (n.reductionS or 0) > plafond(n, cfg) then
				return false, "REDUCTION_HORS_PLAFOND"
			end
		end
	end
	return true, nil
end

-- Obtention : refuse AVANT tout tirage si l'inventaire est plein ou si l'uuid a déjà été tiré.
-- Renvoie (nouvel état, Noyau) ou (nil, code).
function M.obtenir(etat, ctx, index, rng, cfg)
	cfg = cfg or M.CONFIG
	if type(ctx) ~= "table" then
		return nil, "CTX_INVALIDE"
	end
	if #etat.noyaux >= cfg.MAX_NOYAUX then
		return nil, "INVENTAIRE_PLEIN"
	end
	if dejaTire(etat, ctx.uuid) then
		return nil, "DEJA_TIRE"
	end
	local c = {}
	for k, v in pairs(ctx) do
		c[k] = v
	end
	c.compteurs = etat.compteurs
	local n, compteurs = M.tirerNoyau(c, index, cfg, rng)
	if not n then
		return nil, compteurs
	end
	local e = copie(etat)
	e.compteurs = compteurs
	table.insert(e.noyaux, n)
	e.historique = e.historique or {}
	table.insert(e.historique, n.uuid)
	while #e.historique > cfg.HISTORIQUE_MAX do
		table.remove(e.historique, 1)
	end
	return e, copie(n)
end

local function occupes(etat)
	local s = {}
	for _, n in ipairs(etat.noyaux) do
		if n.incubateur ~= nil then
			s[n.incubateur] = true
		end
	end
	return s
end

-- Place un Noyau en attente dans un incubateur. La durée est FIXÉE au placement.
-- opts = { incubateur = k?, passIncub, evenementIncub }.
function M.placer(etat, uuid, now, opts, cfg)
	cfg = cfg or M.CONFIG
	opts = opts or {}
	local i = trouver(etat, uuid)
	if not i then
		return nil, "INTROUVABLE"
	end
	if etat.noyaux[i].incubateur ~= nil then
		return nil, "DEJA_EN_INCUBATION"
	end
	local pris = occupes(etat)
	local k = opts.incubateur
	if k ~= nil then
		if not estEntier(k) or k < 1 or k > etat.incubateurs then
			return nil, "INCUBATEUR_INVALIDE"
		end
		if pris[k] then
			return nil, "INCUBATEUR_OCCUPE"
		end
	else
		for s = 1, etat.incubateurs do
			if not pris[s] then
				k = s
				break
			end
		end
		if not k then
			return nil, "AUCUN_INCUBATEUR_LIBRE"
		end
	end
	local e = copie(etat)
	local n = e.noyaux[i]
	n.incubateur = k
	n.debut = now
	n.dureeS = M.duree(n.rang, opts.passIncub, opts.evenementIncub, cfg)
	n.reductionS = 0
	return e
end

-- Remplit les incubateurs libres avec les Noyaux en attente les plus anciens. Renvoie (état, nombre placé).
function M.placerAuto(etat, now, opts, cfg)
	local e, places = copie(etat), 0
	for _, n in ipairs(etat.noyaux) do
		if n.incubateur == nil then
			local e2 = M.placer(e, n.uuid, now, { passIncub = opts and opts.passIncub, evenementIncub = opts and opts.evenementIncub }, cfg)
			if not e2 then
				break
			end
			e = e2
			places += 1
		end
	end
	return e, places
end

-- Réduction appliquée à CHAQUE incubateur actif (placé, non mûr). Renvoie (état, gain total).
function M.accelerer(etat, secondes, now, cfg)
	cfg = cfg or M.CONFIG
	local e, gain = copie(etat), 0
	for i, n in ipairs(e.noyaux) do
		if M.etatNoyau(n, now) == M.ETATS.INCUBATION then
			local n2, g = M.reduire(n, secondes, cfg)
			e.noyaux[i] = n2
			gain += g
		end
	end
	return e, gain
end

function M.accelererLancer(etat, qualite, now, cfg)
	cfg = cfg or M.CONFIG
	local s = cfg.REDUCTION_LANCER[qualite]
	if s == nil then
		return nil, "QUALITE_INVALIDE"
	end
	return M.accelerer(etat, s, now, cfg)
end

function M.accelererBoss(etat, now, cfg)
	cfg = cfg or M.CONFIG
	return M.accelerer(etat, cfg.REDUCTION_BOSS, now, cfg)
end

-- Sablier (−1 h) sur un Noyau choisi, sous le même plafond. Refusé s'il ne servirait à rien.
function M.sablier(etat, uuid, now, cfg)
	cfg = cfg or M.CONFIG
	local i = trouver(etat, uuid)
	if not i then
		return nil, "INTROUVABLE"
	end
	local st = M.etatNoyau(etat.noyaux[i], now)
	if st == M.ETATS.ATTENTE then
		return nil, "PAS_EN_INCUBATION"
	end
	if st == M.ETATS.PRET then
		return nil, "DEJA_MUR"
	end
	local n2, gain = M.reduire(etat.noyaux[i], cfg.SABLIER_S, cfg)
	if gain <= 0 then
		return nil, "PLAFOND_ATTEINT"
	end
	local e = copie(etat)
	e.noyaux[i] = n2
	return e, gain
end

-- Ouverture par lot (1 à 5 Noyaux), TOUT OU RIEN. Les Noyaux mûrs sont gratuits ; les autres coûtent
-- prixNoyau chacun et sont marqués `paye`. opts = { prixPaye?, passIncub, evenementIncub }.
-- Renvoie (nouvel état, exemplaires, prix total) ou (nil, code). Un Noyau ouvert sort de l'état : rejouer = INTROUVABLE.
function M.ouvrirLot(etat, uuids, now, opts, cfg)
	cfg = cfg or M.CONFIG
	opts = opts or {}
	if type(uuids) ~= "table" or #uuids < 1 or #uuids > cfg.LOT_MAX then
		return nil, "LOT_INVALIDE"
	end
	local vus, aPayer, total = {}, {}, 0
	for _, u in ipairs(uuids) do
		if vus[u] then
			return nil, "LOT_INVALIDE"
		end
		vus[u] = true
		local i = trouver(etat, u)
		if not i then
			return nil, "INTROUVABLE"
		end
		local n = etat.noyaux[i]
		if M.etatNoyau(n, now) ~= M.ETATS.PRET then
			aPayer[u] = true
			total += M.prixNoyau(n, now, opts, cfg)
		end
	end
	if total > 0 then
		local paye = opts.prixPaye
		if paye == nil then
			return nil, "PAS_MUR"
		end
		if type(paye) ~= "number" or paye < total then
			return nil, "PRIX_INSUFFISANT"
		end
	end
	local e, exs = copie(etat), {}
	for _, u in ipairs(uuids) do
		local i = trouver(e, u)
		local n = e.noyaux[i]
		if aPayer[u] then
			n.paye = true
		end
		local ex, err = M.reveler(n, now, cfg)
		if not ex then
			return nil, err
		end
		table.remove(e.noyaux, i)
		table.insert(exs, ex)
	end
	return e, exs, total
end

function M.revelerLot(etat, uuids, now, cfg)
	return M.ouvrirLot(etat, uuids, now, nil, cfg)
end

-- Ouverture immédiate d'un seul Noyau. Renvoie (état, exemplaire, prix) ou (nil, code).
function M.ouvrirImmediat(etat, uuid, now, prixPaye, opts, cfg)
	local o = {}
	for k, v in pairs(opts or {}) do
		o[k] = v
	end
	o.prixPaye = prixPaye
	local e, exs, prix = M.ouvrirLot(etat, { uuid }, now, o, cfg)
	if not e then
		return nil, exs
	end
	return e, exs[1], prix
end

---------------------------------------------------------------------------
-- Vues client : JAMAIS le contenu scellé
---------------------------------------------------------------------------
function M.versClient(n, now, opts, cfg)
	return {
		uuid = n.uuid,
		zone = n.zone,
		rang = n.rang, -- affiché dès le drop (couleur et taille du Noyau)
		banniere = n.banniere,
		source = n.source,
		obtenuLe = n.obtenuLe,
		etat = M.etatNoyau(n, now),
		incubateur = n.incubateur,
		tempsRestant = M.tempsRestant(n, now),
		prix = M.prixNoyau(n, now, opts, cfg),
	}
end

function M.vueClient(etat, now, opts, cfg)
	local liste = {}
	for _, n in ipairs(etat.noyaux) do
		table.insert(liste, M.versClient(n, now, opts, cfg))
	end
	return { incubateurs = etat.incubateurs, noyaux = liste }
end

return M
