--!nonstrict
-- Simu : simulateur de joueur de référence écrit avec le VRAI code du jeu
-- (Zones, Force, Renaissance, Lancer, Perfect, Hatch via Lancer.eclore).
-- Portage de la logique « advance » du simulateur Python de référence :
--   cycle = entraînement (10 s) puis lancer (2 s), étiré ×1/×6/×30/×90 selon le temps de jeu ;
--   achats gloutons : le moins cher abordable entre palier d'entraînement et grade de lancement ;
--   Renaissance : obligatoire si la zone suivante l'exige, sinon (à chaque nouvelle zone >= 6)
--   comparaison de deux copies jusqu'à la zone min(NZ, z+2), Renaissance si strictement plus tôt ;
--   noyaux : un lancer résolu par cycle (Lancer.resoudre), éclos via Lancer.eclore (Hatch.roll).
-- Le temps est AGRÉGÉ (un pas = un cycle étiré), aucune boucle par image.
-- Module PUR : aucune globale Roblox ; l'aléa est fourni (rng) ou créé depuis une graine.

local Events = require(script.Parent.Events)
local Zones = require(script.Parent.Zones)
local Force = require(script.Parent.Force)
local Renaissance = require(script.Parent.Renaissance)
local Lancer = require(script.Parent.Lancer)
local Perfect = require(script.Parent.Perfect)

local M = {}

M.Config = {
	PLAFOND_H = 600, -- durée maximale simulée (heures)
	GRAINE = 1,
	CYCLE_ENTRAINEMENT_S = 10,
	CYCLE_LANCER_S = 2,
	-- Étirement du cycle selon le temps de jeu (t < jusqua => ×x)
	ETIREMENT = {
		{ jusqua = 1800, x = 1 },
		{ jusqua = 20000, x = 6 },
		{ jusqua = 200000, x = 30 },
		{ jusqua = math.huge, x = 90 },
	},
	ERREUR_PERFECT_S = 0.03, -- écart au sommet de la jauge du joueur de référence
	ZONE_MIN_COMPARAISON = 6,
	HORIZON_COMPARAISON = 2,
	RENAISSANCE_IMMEDIATE_R0 = true, -- première Renaissance dès qu'elle est disponible (z >= 6)
	OUVRIR_NOYAUX = true,
}

-- Temps cible par zone (heures) : TARGET_H du simulateur Python.
M.TARGET_H = {
	0, 0.06666666666666667, 0.2, 0.45, 0.95, 2, 5, 11, 21, 35,
	55, 79, 103, 127, 151, 175, 199, 223, 247, 271,
	295, 319, 343, 367, 391, 415, 439, 463, 487, 517,
}

local function estFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function copie(t)
	local r = {}
	if type(t) == "table" then
		for k, v in pairs(t) do
			r[k] = v
		end
	end
	return r
end

local function lire(opts, cle, cleConfig)
	if opts[cle] ~= nil then
		return opts[cle]
	end
	return M.Config[cleConfig]
end

-- Facteur d'étirement du cycle au temps t (secondes).
function M.etirement(t, paliers)
	local p = paliers or M.Config.ETIREMENT
	if not estFini(t) or t < 0 then
		t = 0
	end
	local dernier = 1
	for _, e in ipairs(p) do
		dernier = e.x
		if t < e.jusqua then
			return e.x
		end
	end
	return dernier
end

-- État initial d'un joueur (mêmes paliers initiaux que Renaissance.appliquer).
function M.nouvelEtat()
	return {
		t = 0, F = 0, Fm = 0, C = 0, k = 1, g = 1, r = 0, hz = 1,
		times = { [1] = 0 }, rs = { [1] = 0 },
		piecesTotales = 0, lancers = 0, noyauxGagnes = 0, noyauxOuverts = 0, eclosions = {},
	}
end

local function cloner(e)
	local d = copie(e)
	d.times = copie(e.times)
	d.rs = copie(e.rs)
	d.eclosions = copie(e.eclosions)
	return d
end

-- Contexte de simulation : configurations, geste de référence (qualité, charge), aléa.
function M.contexte(opts)
	if opts ~= nil and type(opts) ~= "table" then
		error("Simu.contexte : options invalides")
	end
	opts = opts or {}
	local plafondH = lire(opts, "plafondH", "PLAFOND_H")
	if not estFini(plafondH) or plafondH <= 0 then
		error("Simu : plafondH invalide (" .. tostring(plafondH) .. ")")
	end
	local rng = opts.rng
	if rng ~= nil and type(rng) ~= "function" then
		error("Simu : rng doit être une fonction")
	end
	if rng == nil then
		local graine = lire(opts, "graine", "GRAINE")
		if not estFini(graine) then
			error("Simu : graine invalide (" .. tostring(graine) .. ")")
		end
		rng = Events.newRng(graine)
	end
	local cfgZones = opts.zones
	local cfgForce = opts.force
	local cfgRen = copie(opts.renaissance)
	if cfgRen.ZONES == nil then
		cfgRen.ZONES = cfgZones
	end
	local cfgLancer = copie(opts.lancer)
	if cfgLancer.zones == nil then
		cfgLancer.zones = cfgZones
	end
	if cfgLancer.force == nil then
		cfgLancer.force = cfgForce
	end
	if cfgLancer.Perfect == nil and opts.perfect ~= false then
		cfgLancer.Perfect = Perfect
	end

	-- Geste de référence : relâché au premier sommet de la jauge + erreur fixe
	local pic = Lancer.ecartPerfect(0, cfgLancer)
	if not estFini(pic) or pic < 0 then
		pic = Lancer.Config.JAUGE_DEMI_PERIODE_S
	end
	local erreur = lire(opts, "erreurPerfectS", "ERREUR_PERFECT_S")
	if not estFini(erreur) or erreur < 0 then
		error("Simu : erreurPerfectS invalide")
	end
	local duree = pic + erreur
	local qualite = Lancer.qualite(Lancer.ecartPerfect(duree, cfgLancer), 0, cfgLancer)
	local niveau = Lancer.niveauCharge(duree, cfgLancer)

	local fc = cfgForce or {}
	local cps = opts.cps or fc.CPS_REF or Force.Config.CPS_REF
	if not estFini(cps) or cps <= 0 then
		error("Simu : cps invalide")
	end
	local cycleE = lire(opts, "cycleEntrainementS", "CYCLE_ENTRAINEMENT_S")
	local cycleL = lire(opts, "cycleLancerS", "CYCLE_LANCER_S")
	if not estFini(cycleE) or cycleE <= 0 or not estFini(cycleL) or cycleL < 0 then
		error("Simu : durées de cycle invalides")
	end
	return {
		cap = plafondH * 3600,
		plafondH = plafondH,
		rng = rng,
		zones = cfgZones,
		force = cfgForce,
		renaissance = cfgRen,
		lancer = cfgLancer,
		contenu = opts.contenu,
		nz = (cfgZones and cfgZones.NZ) or Zones.Config.NZ,
		kmax = fc.KMAX or Force.Config.KMAX,
		jmax = fc.JMAX or Force.Config.JMAX,
		rmax = math.min(cfgRen.RENAISSANCE_MAX or Renaissance.Config.RENAISSANCE_MAX,
			Renaissance.Config.RENAISSANCE_MAX),
		cps = cps,
		cycleE = cycleE,
		cycleL = cycleL,
		etirement = lire(opts, "etirement", "ETIREMENT"),
		zoneMinComparaison = lire(opts, "zoneMinComparaison", "ZONE_MIN_COMPARAISON"),
		horizon = lire(opts, "horizonComparaison", "HORIZON_COMPARAISON"),
		immediateR0 = lire(opts, "renaissanceImmediateR0", "RENAISSANCE_IMMEDIATE_R0"),
		ouvrirNoyaux = lire(opts, "ouvrirNoyaux", "OUVRIR_NOYAUX"),
		qualite = qualite,
		niveau = niveau,
		dureeCharge = duree,
		compteur = { pas = 0 },
	}
end

local function cleEclosion(x)
	if type(x) == "table" then
		return tostring(x.rarete or x.rarity or x.id or x.nom or x.name or "?")
	elseif x == nil then
		return "aucun"
	end
	return tostring(x)
end

-- Achats gloutons : le moins cher abordable (égalité => grade, comme le tri Python).
local function acheter(e, ctx)
	while true do
		local cP = (e.k < ctx.kmax) and Force.coutPalier(e.k + 1, ctx.force) or nil
		local cG = (e.g < ctx.jmax) and Force.coutGradeLancement(e.g + 1, ctx.force) or nil
		if cP ~= nil and cP > e.C then
			cP = nil
		end
		if cG ~= nil and cG > e.C then
			cG = nil
		end
		if cP == nil and cG == nil then
			return
		end
		if cG ~= nil and (cP == nil or cG <= cP) then
			e.C -= cG
			e.g += 1
		else
			e.C -= cP
			e.k += 1
		end
	end
end

-- Un cycle agrégé (mutation d'un état LOCAL). Renvoie true si une nouvelle zone est atteinte.
local function pasInterne(e, ctx, ouvrir)
	local t = e.t
	local s = M.etirement(t, ctx.etirement)
	local dtr, dth = ctx.cycleE * s, ctx.cycleL * s
	local fps = Force.forceParSeconde({ palierEntrainement = e.k, renaissances = e.r }, 1, nil, false, ctx.force)
	local gain = Force.gainFrappes(ctx.cps * dtr, dtr, fps, ctx.force)
	local vitesse = gain / dtr
	local F0 = e.F
	local F1 = F0 + gain
	local nouvelle = Zones.zoneOuverte(F1, e.r, e.hz, ctx.contenu, ctx.zones)
	local newly = false
	for z = e.hz + 1, nouvelle do
		local thr = Zones.seuil(z, ctx.zones)
		local tz = t
		if F0 < thr and vitesse > 0 then
			tz = t + math.min(dtr, (thr - F0) / vitesse)
		end
		e.times[z] = tz
		e.rs[z] = e.r
		newly = true
	end
	if nouvelle > e.hz then
		e.hz = nouvelle
	end
	e.F = F1
	if F1 > e.Fm then
		e.Fm = F1
	end
	e.t = t + dtr + dth
	local pieces = Force.piecesParLancer(F1, e.g, ctx.qualite, false, ctx.force) * s
	e.C += pieces
	e.piecesTotales += pieces
	e.lancers += s
	if ouvrir then
		local r = Lancer.resoudre({
			zone = e.hz,
			force = F1,
			gradeLancement = e.g,
			qualite = ctx.qualite,
			niveauCharge = ctx.niveau,
			coupsEquipes = {},
			boosts = {},
			bonusRenaissance = Renaissance.bonusChance(math.min(e.r, Renaissance.Config.RENAISSANCE_MAX)),
		}, nil, ctx.lancer, ctx.rng)
		if r.noyau then
			e.noyauxGagnes += s
			local cle = cleEclosion(Lancer.eclore(r, ctx.rng))
			e.noyauxOuverts += s
			e.eclosions[cle] = (e.eclosions[cle] or 0) + s
		end
	end
	acheter(e, ctx)
	return newly
end

local function peutRenaitre(e, ctx)
	if e.r >= ctx.rmax then
		return false
	end
	local ok = Renaissance.disponible({ renaissances = e.r, force = e.F }, ctx.contenu, ctx.renaissance)
	return ok
end

local function bloque(e, ctx)
	if e.hz >= ctx.nz then
		return false
	end
	local z = e.hz + 1
	return e.F >= Zones.seuil(z, ctx.zones) and e.r < Zones.renaissanceRequise(z, ctx.contenu)
end

local function renaitre(e)
	local q = Renaissance.appliquer({
		force = e.F,
		pieces = e.C,
		palierEntrainement = e.k,
		gradeLancement = e.g,
		renaissances = e.r,
	})
	e.F, e.C, e.k, e.g, e.r = q.force, q.pieces, q.palierEntrainement, q.gradeLancement, q.renaissances
end

local function avancer(e, cible, decide, ctx, capArret)
	capArret = math.min(capArret or ctx.cap, ctx.cap)
	while e.hz < cible and e.t < capArret do
		local s = M.etirement(e.t, ctx.etirement)
		if e.t + (ctx.cycleE + ctx.cycleL) * s > ctx.cap then
			break -- le cycle suivant dépasserait le plafond
		end
		ctx.compteur.pas += 1
		local newly = pasInterne(e, ctx, decide and ctx.ouvrirNoyaux)
		if bloque(e, ctx) then
			if peutRenaitre(e, ctx) then
				renaitre(e) -- Renaissance obligatoire pour la zone suivante
			end
		elseif decide and newly and e.hz >= ctx.zoneMinComparaison and e.hz < ctx.nz and peutRenaitre(e, ctx) then
			if e.r == 0 and ctx.immediateR0 then
				renaitre(e)
			else
				local tg = math.min(ctx.nz, e.hz + ctx.horizon)
				local A = cloner(e)
				avancer(A, tg, false, ctx)
				local ta = A.times[tg] or math.huge
				local B = cloner(e)
				renaitre(B)
				avancer(B, tg, false, ctx, ta)
				local tb = B.times[tg] or math.huge
				if tb < ta then
					renaitre(e)
				end
			end
		end
	end
	return e
end

-- Un seul cycle, sans décision de Renaissance (pur : renvoie un nouvel état).
function M.pas(etat, ctx, ouvrir)
	if type(etat) ~= "table" then
		error("Simu.pas : état attendu")
	end
	ctx = ctx or M.contexte(nil)
	local e = cloner(etat)
	local newly = pasInterne(e, ctx, ouvrir == true)
	return e, newly
end

-- Simulation complète du joueur de référence.
function M.simuler(opts)
	local ctx = M.contexte(opts)
	local e = avancer(M.nouvelEtat(), ctx.nz, true, ctx)
	local heures, zones = {}, {}
	for z = 1, ctx.nz do
		local tz = e.times[z]
		heures[z] = tz and tz / 3600 or nil
		zones[z] = {
			zone = z,
			heures = heures[z],
			cibleH = M.TARGET_H[z],
			renaissances = e.rs[z],
			seuil = Zones.seuil(z, ctx.zones),
		}
	end
	return {
		heures = heures,
		temps = copie(e.times),
		renaissancesParZone = copie(e.rs),
		zones = zones,
		nz = ctx.nz,
		zoneAtteinte = e.hz,
		termine = e.hz >= ctx.nz,
		tFinal = e.t,
		heuresFinales = e.t / 3600,
		plafondH = ctx.plafondH,
		forceFinale = e.F,
		forceMax = e.Fm,
		renaissances = e.r,
		palier = e.k,
		grade = e.g,
		piecesTotales = e.piecesTotales,
		lancers = e.lancers,
		noyauxGagnes = e.noyauxGagnes,
		noyauxOuverts = e.noyauxOuverts,
		eclosions = copie(e.eclosions),
		qualiteRef = ctx.qualite,
		niveauChargeRef = ctx.niveau,
		pasSimules = ctx.compteur.pas,
	}
end

-- Tableau « zone : heures simulées / cible » (nouvelle liste de chaînes).
function M.tableau(res)
	if type(res) ~= "table" or type(res.zones) ~= "table" then
		error("Simu.tableau : résultat attendu")
	end
	local lignes = { "Zone : heures simulées / cible" }
	for z = 1, #res.zones do
		local zr = res.zones[z]
		local h, c = zr.heures, zr.cibleH
		local l = ("%2d : %s / %s"):format(z, h and ("%.2f h"):format(h) or "non atteinte",
			c and ("%.2f h"):format(c) or "-")
		if h and c and c > 0 then
			l ..= ("  (x%.2f, R%d)"):format(h / c, zr.renaissances or 0)
		end
		lignes[#lignes + 1] = l
	end
	lignes[#lignes + 1] = ("Force finale : %.3g | Force max : %.3g | Renaissances : %d | fin : %.2f h"):format(
		res.forceFinale or 0, res.forceMax or 0, res.renaissances or 0, res.heuresFinales or 0)
	return lignes
end

return M
