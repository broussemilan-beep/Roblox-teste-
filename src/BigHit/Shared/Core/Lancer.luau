--!nonstrict
-- Lancer : puissance d'un lancer, avancement dans le couloir, bande, survol, chance,
-- pièces, rebonds, Noyau gagné, trajectoire client, durée de vol et score du Sac Roi.
-- Sources : AXE 05 §4.6, CONCEPTION_V5 §2.
-- Module PUR : aucune globale Roblox ; l'aléa (rng() -> [0,1)) et le temps sont des paramètres.
-- Perfect est chargé APRÈS Lancer : il ne peut pas être requis ici. Les fonctions de jauge
-- ont donc une implémentation locale, et délèguent à un module injecté via cfg.Perfect.

local Hatch = require(script.Parent.Hatch)
local Zones = require(script.Parent.Zones)
local Force = require(script.Parent.Force)
local Chance = require(script.Parent.Chance)

local M = {}

-- Réglages de jeu (serveur). Sous-configurations éventuelles : cfg.zones, cfg.force,
-- cfg.chance, cfg.Perfect (module injecté) et cfg.perfectCfg.
M.Config = {
	-- Jauge (implémentation locale si aucun module Perfect n'est injecté)
	JAUGE_DEMI_PERIODE_S = 0.9, -- m : sommet de la jauge à t = m, 3m, 5m...
	FENETRE_CRITIQUE_S = 0.012,
	FENETRE_PERFECT_S = 0.045,
	FENETRE_BIEN_S = 0.120,
	BONUS_FENETRE_MAX_S = 0.03, -- bonus des coups, n'élargit jamais CRITIQUE
	NIVEAUX_CHARGE = 4,
	-- Puissance = force × multSac(grade) × Q(qualité) × C(niveau) × coupDePouce
	-- Q(qualité) est lu dans Force.Config.QUALITE (source unique).
	MULT_CHARGE = { 1.0, 1.1, 1.2, 1.35 }, -- C(niveau 1..4)
	MULT_SAC_RATIO = 1.1, -- multSac(g) = ratio^(g-1), grade 0 ou 1 => 1
	COUP_DE_POUCE_MAX = 0.5, -- bonus de distance cumulé des coups équipés (×1,5 max)
	-- Zone 1 : S(1) = 0 rend ln(P/S) indéfini. false => S(2)²/S(3) (prolongement géométrique).
	PLANCHER_ZONE1 = false,
	SURVOL_BORNE_PAR_NZ = true, -- on ne survole pas au-delà de la dernière zone
	EVENEMENTS = { trefle = 2 }, -- week-end Trèfle ×2 (contenu.evenements peut surcharger)
	-- Tirages (dans cet ordre : noyau, cible, rebonds, graine visuelle ; toujours 4 tirages)
	PROBA_NOYAU = 1,
	PROBA_CIBLE = { rate = 0, bien = 0.1, perfect = 0.35, critique = 0.6 },
	REBONDS_MIN = 1,
	REBONDS_MAX = 3,
	GRAINE_MAX = 2147483648,
	-- Sac Roi : score normalisé dans [0, 1], indépendant de la Force
	SCORE_QUALITE = { rate = 0, bien = 50, perfect = 80, critique = 100 },
	SERIE_PAS = 0.05,
	SERIE_MAX = 10,
	SCORE_CIBLE = 25,
	SCORE_BONUS_MAX = 25,
}

-- Réglages purement visuels (client).
M.ConfigVisuel = {
	DUREE_MIN = 2.5,
	DUREE_MAX = 6,
	DUREE_BASE = 2.5,
	DUREE_PAR_AVANCEMENT = 0.9,
	DISTANCE_PAR_AVANCEMENT = 800, -- studs pour x = 1
	DISTANCE_MIN = 20,
	AVANCEMENT_VISUEL_MAX = 4, -- x affiché au plus (bande 8 + 3 survols)
	RATIO_HAUTEUR = 0.25,
	VARIATION_HAUTEUR = 0.1, -- ±10 % selon la graine visuelle
	FRACTION_TEMPS_VOL = 0.8,
	FRACTION_DISTANCE_VOL = 0.9,
	AMORTI_REBOND = 0.35,
}

local function champ(cfg, cle)
	if type(cfg) == "table" and cfg[cle] ~= nil then
		return cfg[cle]
	end
	return M.Config[cle]
end

local function champV(cv, cle)
	if type(cv) == "table" and cv[cle] ~= nil then
		return cv[cle]
	end
	return M.ConfigVisuel[cle]
end

local function sousCfg(cfg, cle)
	if type(cfg) == "table" then
		return cfg[cle]
	end
	return nil
end

local function estFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function sur(x)
	if estFini(x) then
		return x
	end
	return 0
end

-- Module Perfect injecté (facultatif)
local function juge(cfg)
	local p = sousCfg(cfg, "Perfect")
	if type(p) == "table" then
		return p, sousCfg(cfg, "perfectCfg")
	end
	return nil, nil
end

local function demiPeriode(cfg)
	local m = champ(cfg, "JAUGE_DEMI_PERIODE_S")
	if not estFini(m) or m <= 0 then
		error("Lancer : JAUGE_DEMI_PERIODE_S invalide")
	end
	return m
end

---------------------------------------------------------------- Jauge

-- Curseur 0..1 en aller-retour. Temps négatif ou invalide => 0.
function M.phaseJauge(tDepuisDebutS, cfg)
	local P, pc = juge(cfg)
	if P and P.phaseJauge then
		return P.phaseJauge(tDepuisDebutS, pc)
	end
	local m = demiPeriode(cfg)
	if not estFini(tDepuisDebutS) or tDepuisDebutS <= 0 then
		return 0
	end
	local p = (tDepuisDebutS % (2 * m)) / m
	if p > 1 then
		p = 2 - p
	end
	return math.clamp(p, 0, 1)
end

-- Distance (s) au centre de la cible la plus proche (sommets t = m, 3m, 5m...).
function M.ecartPerfect(tDepuisDebutS, cfg)
	local P, pc = juge(cfg)
	if P and P.ecart then
		return P.ecart(tDepuisDebutS, pc)
	end
	local m = demiPeriode(cfg)
	if not estFini(tDepuisDebutS) then
		return math.huge
	end
	local n = math.max(0, math.floor((tDepuisDebutS / m - 1) / 2 + 0.5))
	return math.abs(tDepuisDebutS - (2 * n + 1) * m)
end

-- Qualité selon l'écart ; le bonus élargit PERFECT et BIEN, jamais CRITIQUE.
function M.qualite(ecartS, bonusFenetreS, cfg)
	local P, pc = juge(cfg)
	if P and P.qualite then
		return P.qualite(ecartS, bonusFenetreS, pc)
	end
	if not estFini(ecartS) then
		return "rate"
	end
	local e = math.abs(ecartS)
	local b = math.clamp(sur(bonusFenetreS), 0, champ(cfg, "BONUS_FENETRE_MAX_S"))
	if e <= champ(cfg, "FENETRE_CRITIQUE_S") then
		return "critique"
	elseif e <= champ(cfg, "FENETRE_PERFECT_S") + b then
		return "perfect"
	elseif e <= champ(cfg, "FENETRE_BIEN_S") + b then
		return "bien"
	end
	return "rate"
end

-- Niveau de charge 1..N lu sur la position du curseur au relâché.
function M.niveauCharge(dureeChargeS, cfg)
	local P, pc = juge(cfg)
	if P and P.niveauCharge then
		return P.niveauCharge(dureeChargeS, pc)
	end
	local n = champ(cfg, "NIVEAUX_CHARGE")
	local p = M.phaseJauge(dureeChargeS, cfg)
	return math.clamp(math.floor(p * n) + 1, 1, n)
end

---------------------------------------------------------------- Puissance

-- Bonus des coups équipés : (coupDePouce, bonusFenetreS). Champs lus : bonusDistance, bonusFenetreS.
function M.bonusCoups(coups, cfg)
	local dist, fen = 0, 0
	if type(coups) == "table" then
		for _, ex in ipairs(coups) do
			if type(ex) == "table" then
				if estFini(ex.bonusDistance) and ex.bonusDistance > 0 then
					dist += ex.bonusDistance
				end
				if estFini(ex.bonusFenetreS) and ex.bonusFenetreS > 0 then
					fen += ex.bonusFenetreS
				end
			end
		end
	end
	return 1 + math.min(dist, champ(cfg, "COUP_DE_POUCE_MAX")), math.min(fen, champ(cfg, "BONUS_FENETRE_MAX_S"))
end

function M.multSac(grade, cfg)
	local jmax = sousCfg(sousCfg(cfg, "force"), "JMAX") or Force.Config.JMAX
	if type(grade) ~= "number" or grade ~= math.floor(grade) or grade < 0 or grade > jmax then
		error("Lancer : grade de lancement invalide (" .. tostring(grade) .. ")")
	end
	return champ(cfg, "MULT_SAC_RATIO") ^ math.max(0, grade - 1)
end

function M.multQualite(q, cfg)
	local t = sousCfg(sousCfg(cfg, "force"), "QUALITE") or Force.Config.QUALITE
	local v = t[q]
	if v == nil then
		error("Lancer : qualité inconnue (" .. tostring(q) .. ")")
	end
	return v
end

function M.multCharge(niveau, cfg)
	local t = champ(cfg, "MULT_CHARGE")
	local n = 1
	if estFini(niveau) then
		n = math.clamp(math.floor(niveau), 1, #t)
	end
	return t[n]
end

-- force × multSac(grade) × Q(qualité) × C(niveau) × coupDePouce. Force invalide ou négative => 0.
function M.puissance(e, cfg)
	if type(e) ~= "table" then
		error("Lancer.puissance : entrée attendue (table)")
	end
	local force = math.max(0, sur(e.force))
	local coupDePouce = M.bonusCoups(e.coupsEquipes, cfg)
	return force * M.multSac(e.gradeLancement, cfg) * M.multQualite(e.qualite, cfg)
		* M.multCharge(e.niveauCharge, cfg) * coupDePouce
end

---------------------------------------------------------------- Couloir

-- (S(z) effectif, S(z+1) effectif, NZ). Zone invalide => erreur (levée par Zones).
function M.seuilsZone(z, cfg)
	local zc = sousCfg(cfg, "zones")
	local nz = (zc and zc.NZ) or Zones.Config.NZ
	local s = Zones.seuil(z, zc)
	if s <= 0 then
		local pl = champ(cfg, "PLANCHER_ZONE1")
		if estFini(pl) and pl > 0 then
			s = pl
		else
			local s2, s3 = Zones.seuil(2, zc), Zones.seuil(3, zc)
			s = s2 * s2 / s3
		end
	end
	local sn
	if z < nz then
		sn = Zones.seuil(z + 1, zc)
	else
		local sp = Zones.seuil(z - 1, zc)
		sn = s * s / sp -- prolongement géométrique au-delà de la dernière zone
	end
	if not (estFini(s) and estFini(sn) and s > 0 and sn > s) then
		error("Lancer : seuils incohérents pour la zone " .. tostring(z))
	end
	return s, sn, nz
end

-- x = ln(P/S(z)) / ln(S(z+1)/S(z)), borné à 0 en bas (P <= 0 => 0).
function M.avancement(puissance, z, cfg)
	local s, sn = M.seuilsZone(z, cfg)
	if not estFini(puissance) or puissance <= 0 then
		return 0
	end
	return math.max(0, math.log(puissance / s) / math.log(sn / s))
end

function M.multEvenement(nom, contenu, cfg)
	if nom == nil then
		return 1
	end
	local t = (type(contenu) == "table" and type(contenu.evenements) == "table") and contenu.evenements
		or champ(cfg, "EVENEMENTS")
	local v = t[nom]
	if estFini(v) and v > 0 then
		return v
	end
	return 1
end

local function tirer(rng)
	local u = rng()
	if not estFini(u) then
		u = 0
	end
	return math.clamp(u, 0, 1 - 1e-12)
end

-- Résolution complète d'un lancer (serveur). Ne modifie pas e. Toujours 4 tirages rng.
function M.resoudre(e, contenu, cfg, rng)
	if type(e) ~= "table" then
		error("Lancer.resoudre : entrée attendue (table)")
	end
	if type(rng) ~= "function" then
		error("Lancer.resoudre : rng attendu (fonction)")
	end
	local z = e.zone
	local P = M.puissance(e, cfg)
	local x = M.avancement(P, z, cfg)
	local _, _, nz = M.seuilsZone(z, cfg)
	local dispo = champ(cfg, "SURVOL_BORNE_PAR_NZ") and (nz - z) or nil
	local bande, survol = Chance.position(x, dispo, sousCfg(cfg, "chance"))

	local L, detail = Chance.calculer({
		bande = bande,
		survol = survol,
		qualite = e.qualite,
		evenement = M.multEvenement(e.evenement, contenu, cfg),
		boosts = e.boosts,
		bonusRenaissance = e.bonusRenaissance,
		chanceZone = Zones.chanceZone(z, sousCfg(cfg, "zones")),
	}, sousCfg(cfg, "chance"))

	local pieces = Force.piecesParLancer(math.max(0, sur(e.force)), e.gradeLancement, e.qualite,
		e.passPieces == true, sousCfg(cfg, "force"))

	local u1, u2, u3, u4 = tirer(rng), tirer(rng), tirer(rng), tirer(rng)
	local vole = P > 0
	local noyau = vole and u1 < champ(cfg, "PROBA_NOYAU")
	local cible = vole and u2 < (champ(cfg, "PROBA_CIBLE")[e.qualite] or 0)
	local rmin, rmax = champ(cfg, "REBONDS_MIN"), champ(cfg, "REBONDS_MAX")
	local rebonds = 0
	if vole then
		rebonds = math.min(rmax, rmin + math.floor(u3 * (rmax - rmin + 1)))
	end
	local graine = math.floor(u4 * champ(cfg, "GRAINE_MAX"))

	return {
		avancement = x,
		bande = bande,
		survol = survol,
		rebonds = rebonds,
		cibleTouchee = cible,
		chance = L,
		pieces = pieces,
		noyau = noyau,
		graineVisuelle = graine,
		-- champs complémentaires
		puissance = P,
		qualite = e.qualite,
		zoneDepart = z,
		zoneNoyau = z, -- le Noyau est toujours celui de la zone de départ
		detailChance = detail,
	}
end

---------------------------------------------------------------- Client

function M.dureeVol(r, cv)
	local x = math.max(0, sur(type(r) == "table" and r.avancement or 0))
	local d = champV(cv, "DUREE_BASE") + champV(cv, "DUREE_PAR_AVANCEMENT") * x
	return math.clamp(d, champV(cv, "DUREE_MIN"), champV(cv, "DUREE_MAX"))
end

-- Position (distance horizontale, hauteur) au temps t : un arc principal puis les rebonds amortis.
function M.trajectoire(r, t, cv)
	local dur = M.dureeVol(r, cv)
	local av = 0
	local nR, graine = 0, 0
	if type(r) == "table" then
		av = math.max(0, sur(r.avancement))
		nR = math.max(0, math.floor(sur(r.rebonds)))
		graine = math.max(0, math.floor(sur(r.graineVisuelle)))
	end
	local D = math.max(champV(cv, "DISTANCE_MIN"),
		champV(cv, "DISTANCE_PAR_AVANCEMENT") * math.min(av, champV(cv, "AVANCEMENT_VISUEL_MAX")))
	local variation = ((graine % 1000) / 1000 - 0.5) * 2 * champV(cv, "VARIATION_HAUTEUR")
	local H = D * champV(cv, "RATIO_HAUTEUR") * (1 + variation)
	local tt = math.clamp(sur(t), 0, dur)

	local tVol = (nR == 0) and dur or dur * champV(cv, "FRACTION_TEMPS_VOL")
	local dVol = (nR == 0) and D or D * champV(cv, "FRACTION_DISTANCE_VOL")
	if tt <= tVol then
		local u = tt / tVol
		return dVol * u, 4 * H * u * (1 - u)
	end
	local seg = (dur - tVol) / nR
	local k = math.min(nR, math.floor((tt - tVol) / seg) + 1)
	local u = math.clamp((tt - tVol - (k - 1) * seg) / seg, 0, 1)
	local xPos = dVol + (D - dVol) * ((k - 1) + u) / nR
	local h = H * champV(cv, "AMORTI_REBOND") ^ k
	return xPos, 4 * h * u * (1 - u)
end

-- Score normalisé [0, 1] du Sac Roi : ne dépend que du geste, pas de la Force.
function M.scoreNormalise(q, serie, bonus, cibleTouchee, cfg)
	local sq = champ(cfg, "SCORE_QUALITE")
	local base = sq[q]
	if base == nil then
		error("Lancer.scoreNormalise : qualité inconnue (" .. tostring(q) .. ")")
	end
	local smax = champ(cfg, "SERIE_MAX")
	local pas = champ(cfg, "SERIE_PAS")
	local bmax = champ(cfg, "SCORE_BONUS_MAX")
	local s = math.clamp(math.floor(sur(serie)), 0, smax)
	local b = math.clamp(sur(bonus), 0, bmax)
	local meilleur = 0
	for _, v in pairs(sq) do
		meilleur = math.max(meilleur, v)
	end
	local maxi = meilleur * (1 + smax * pas) + champ(cfg, "SCORE_CIBLE") + bmax
	local brut = base * (1 + s * pas) + (cibleTouchee == true and champ(cfg, "SCORE_CIBLE") or 0) + b
	if maxi <= 0 then
		return 0
	end
	return math.clamp(brut / maxi, 0, 1)
end

-- Rappel pratique : éclosion du Noyau gagné avec la chance du lancer (délègue à Hatch.roll).
function M.eclore(r, rng)
	if type(r) ~= "table" or not r.noyau then
		return nil
	end
	return Hatch.roll(rng, r.chance)
end

return M
