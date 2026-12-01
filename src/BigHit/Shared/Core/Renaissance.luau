--!nonstrict
-- Renaissance : disponibilité, application (remise à zéro), multiplicateurs permanents.
-- Module pur ; dépend de Zones (seuils, Renaissances requises) et Force (multiplicateur).

local Zones = require(script.Parent.Zones)
local Force = require(script.Parent.Force)

local M = {}

M.Config = {
	RENAISSANCE_MAX = 12,
	RHO_MODE = "additif", -- 1 + 0,5n
	RHO_ADD = 0.5,
	RHO = 1.5, -- utilisé si RHO_MODE = "compose"
	CHANCE_PAR_R = 0.10,
	CHANCE_MAX = 2,
	EMPLACEMENTS_BASE = 3,
	EMPLACEMENTS_PALIERS = { { r = 3, n = 4 }, { r = 10, n = 5 } },
	ZONES = nil, -- configuration de Zones (nil = défaut)
}

local function champ(cfg, cle)
	if cfg ~= nil and cfg[cle] ~= nil then
		return cfg[cle]
	end
	return M.Config[cle]
end

local function validerN(n, cfg)
	if type(n) ~= "number" or n ~= math.floor(n) or n < 0 or n > champ(cfg, "RENAISSANCE_MAX") then
		error("Renaissance : nombre de Renaissances invalide (" .. tostring(n) .. ")")
	end
end

-- R(n+1) disponible si n < RENAISSANCE_MAX et force >= S(première zone exigeant R(n+1)).
function M.disponible(p, contenu, cfg)
	if type(p) ~= "table" then
		error("Renaissance.disponible : état de progression attendu")
	end
	local n = p.renaissances or 0
	if n >= champ(cfg, "RENAISSANCE_MAX") then
		return false, "renaissance_max"
	end
	local z = Zones.premiereZoneExigeant(n + 1, contenu)
	if z == nil then
		return false, "zone_introuvable"
	end
	local force = p.force
	if type(force) ~= "number" or force ~= force then
		force = 0
	end
	if force >= Zones.seuil(z, champ(cfg, "ZONES")) then
		return true, nil
	end
	return false, "force_insuffisante"
end

-- Applique une Renaissance : nouvelle table, Force/pièces à 0, paliers au palier initial,
-- zoneMax, zoneActive et eclipse conservés. Le serveur doit vérifier `disponible` avant.
function M.appliquer(p)
	if type(p) ~= "table" then
		error("Renaissance.appliquer : état de progression attendu")
	end
	local n = p.renaissances or 0
	if n >= M.Config.RENAISSANCE_MAX then
		error("Renaissance.appliquer : maximum de Renaissances atteint")
	end
	local q = {}
	for k, v in pairs(p) do
		q[k] = v
	end
	q.force = 0
	q.pieces = 0
	q.palierEntrainement = 1
	q.gradeLancement = 1
	q.renaissances = n + 1
	return q
end

-- Multiplicateur de Force/s (délégué à Force pour une source unique).
function M.multForce(n, cfg)
	validerN(n, cfg)
	return Force.multRenaissance(n, {
		RHO_MODE = champ(cfg, "RHO_MODE"),
		RHO_ADD = champ(cfg, "RHO_ADD"),
		RHO = champ(cfg, "RHO"),
	})
end

-- Bonus de Chance : 1 + 0,10n, plafond 2.
function M.bonusChance(n, cfg)
	validerN(n, cfg)
	return math.min(champ(cfg, "CHANCE_MAX"), 1 + champ(cfg, "CHANCE_PAR_R") * n)
end

-- Emplacements de coups : 3 ; 4 à R3 ; 5 à R10.
function M.emplacementsCoups(n, cfg)
	validerN(n, cfg)
	local e = champ(cfg, "EMPLACEMENTS_BASE")
	for _, palier in ipairs(champ(cfg, "EMPLACEMENTS_PALIERS")) do
		if n >= palier.r then
			e = math.max(e, palier.n)
		end
	end
	return e
end

return M
