--!nonstrict
-- Chance : calcul de la chance L d'un lancer (CONCEPTION_V5 §2.2, AXE 05 §4.7).
-- L = min(B_bande × 1,25^survol × Perfect × Événement × Boost × bonus Renaissance × chance de zone, PLAFOND)
-- DÉLÈGUE à Hatch.luck / Hatch.band dès que la configuration est celle de Hatch (cas normal).
-- Module PUR : aucune globale Roblox, aucun effet de bord, chaque résultat est une nouvelle table.

local Hatch = require(script.Parent.Hatch)
local Zones = require(script.Parent.Zones)

local M = {}

-- Réglages. Les constantes numériques viennent de Hatch (source unique) ;
-- seules les règles propres à ce module sont ajoutées ici.
M.Config = {
	BANDES = Hatch.BANDES, -- multiplicateurs B_k des 8 bandes
	SURVOL = Hatch.SURVOL, -- ×1,25 par zone survolée
	SURVOL_MAX = Hatch.SURVOL_MAX, -- 3 zones au plus
	PERFECT = Hatch.PERFECT, -- ×1,5
	PLAFOND = Hatch.LUCK_CAP, -- 40X
	-- Qualités qui déclenchent le facteur Perfect (un Critique est au moins un Perfect).
	QUALITES_PERFECT = { perfect = true, critique = true },
	-- Cumul d'une liste de boosts : "max" (potion et pass ne se cumulent pas) ou "produit".
	BOOST_CUMUL = "max",
}

local function champ(cfg, cle)
	if type(cfg) == "table" and cfg[cle] ~= nil then
		return cfg[cle]
	end
	return M.Config[cle]
end

local function estFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

-- Multiplicateur sûr : absent, invalide ou <= 0 => 1 (neutre).
local function mult(x)
	if estFini(x) and x > 0 then
		return x
	end
	return 1
end

-- Vrai si la configuration est exactement celle de Hatch : on peut alors déléguer.
function M.delegable(cfg)
	return champ(cfg, "BANDES") == Hatch.BANDES
		and champ(cfg, "SURVOL") == Hatch.SURVOL
		and champ(cfg, "SURVOL_MAX") == Hatch.SURVOL_MAX
		and champ(cfg, "PERFECT") == Hatch.PERFECT
		and champ(cfg, "PLAFOND") == Hatch.LUCK_CAP
end

-- Boost retenu à partir d'une liste (selon BOOST_CUMUL).
function M.boostDeListe(boosts, cfg)
	if type(boosts) ~= "table" then
		return 1
	end
	local mode = champ(cfg, "BOOST_CUMUL")
	local acc = 1
	for _, b in ipairs(boosts) do
		if estFini(b) and b > 0 then
			if mode == "produit" then
				acc *= b
			elseif mode == "max" then
				if b > acc then
					acc = b
				end
			else
				error("Chance : BOOST_CUMUL inconnu (" .. tostring(mode) .. ")")
			end
		end
	end
	return acc
end

-- Position dans le couloir à partir de l'avancement x (x = 1 : porte de la zone suivante).
-- Bande : 1..8 (reste 8 au-delà de D_z, comme Hatch.band). Survol : floor(x) borné par
-- SURVOL_MAX et par le nombre de zones réellement disponibles (survolDispo).
function M.position(x, survolDispo, cfg)
	if not estFini(x) or x < 0 then
		x = 0
	end
	local bandes = champ(cfg, "BANDES")
	local nb = #bandes
	local bande
	if M.delegable(cfg) then
		bande = Hatch.band(x, 1)
	else
		bande = math.clamp(math.floor(x * nb) + 1, 1, nb)
	end
	local dispo = math.huge
	if estFini(survolDispo) then
		dispo = math.max(0, math.floor(survolDispo))
	end
	local survol = math.min(math.floor(x), champ(cfg, "SURVOL_MAX"), dispo)
	return bande, math.max(0, survol)
end

-- f = { bande, survol, perfect?: boolean, qualite?: string, evenement?: number,
--       boost?: number, boosts?: {number}, bonusRenaissance?: number,
--       chanceZone?: number, zone?: number }
-- Renvoie (L, detail) ; detail ne contient que des nombres.
function M.calculer(f, cfg)
	if type(f) ~= "table" then
		error("Chance.calculer : facteurs attendus (table)")
	end
	local bandes = champ(cfg, "BANDES")
	if type(bandes) ~= "table" or #bandes == 0 then
		error("Chance.calculer : BANDES invalides")
	end
	local nb = #bandes

	local bande = 1
	if estFini(f.bande) then
		bande = math.clamp(math.floor(f.bande), 1, nb)
	end
	local survol = 0
	if estFini(f.survol) then
		survol = math.clamp(math.floor(f.survol), 0, champ(cfg, "SURVOL_MAX"))
	end
	local estPerfect = f.perfect == true
	if not estPerfect and type(f.qualite) == "string" then
		estPerfect = champ(cfg, "QUALITES_PERFECT")[f.qualite] == true
	end

	local ev = mult(f.evenement)
	local boost
	if f.boost ~= nil then
		boost = mult(f.boost)
	else
		boost = M.boostDeListe(f.boosts, cfg)
	end
	local bonusR = mult(f.bonusRenaissance)
	local cz = 1
	if f.chanceZone ~= nil then
		cz = mult(f.chanceZone)
	elseif f.zone ~= nil then
		cz = Zones.chanceZone(f.zone, type(cfg) == "table" and cfg.zones or nil)
	end

	local B = bandes[bande]
	local S = champ(cfg, "SURVOL") ^ survol
	local P = estPerfect and champ(cfg, "PERFECT") or 1
	local plafond = champ(cfg, "PLAFOND")
	local brut = B * S * P * ev * boost * bonusR * cz

	local L, delegue
	if M.delegable(cfg) then
		-- Les facteurs hors Hatch sont regroupés dans eventMul : min(produit, 40) est inchangé.
		L = Hatch.luck(bande, survol, estPerfect, ev * bonusR * cz, boost)
		delegue = 1
	else
		L = math.min(brut, plafond)
		delegue = 0
	end

	local detail = {
		bande = B,
		bandeIndex = bande,
		survol = S,
		survolZones = survol,
		perfect = P,
		evenement = ev,
		boost = boost,
		bonusRenaissance = bonusR,
		chanceZone = cz,
		brut = brut,
		plafond = plafond,
		plafonne = (brut > plafond) and 1 or 0,
		delegue = delegue,
		L = L,
	}
	return L, detail
end

return M
