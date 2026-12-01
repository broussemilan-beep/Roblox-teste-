--!nonstrict
-- Migrations.luau : montée de version du profil (AXE 05 §5.4).
-- Règle : on ne renomme jamais un champ, on en ajoute. Un profil de version FUTURE
-- n'est jamais réécrit (VERSION_FUTURE : lecture seule + expulsion propre).
-- Module PUR : chaque étape reçoit une copie et renvoie une nouvelle table.
local Profil = require(script.Parent.Profil)

local M = {}
M.CIBLE = Profil.VERSION

local function nombre(x, defaut)
	if type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge then
		return x
	end
	return defaut
end

-- Format v0 (avant schéma, `v` absent ou 0) :
-- { userId, creeLe, vuLe, tempsJeuS, force, pieces, zone, renaissances, tuto,
--   coups = { {coupId, rang, variante, puissance, zone?, favori?, paye?}, ... }, recus = {string} }
-- v0 -> v1 : création du profil v1 ; les coups (liste) deviennent une table par uuid
-- déterministe "v0-<userId>-<i>" ; un coup illisible n'est pas perdu en silence : il est signalé.
M[1] = function(d)
	local creeLe = nombre(d.creeLe, 0)
	local n = Profil.nouveau(creeLe)
	n.vuLe = nombre(d.vuLe, creeLe)
	n.tempsJeuS = math.max(0, nombre(d.tempsJeuS, 0))
	local zone = math.floor(nombre(d.zone, 1))
	zone = math.max(1, math.min(Profil.ZONES_MAX, zone))
	n.prog.force = math.max(0, nombre(d.force, 0))
	n.prog.pieces = math.max(0, nombre(d.pieces, 0))
	n.prog.zoneMax = zone
	n.prog.zoneActive = zone
	n.prog.renaissances = math.max(0, math.floor(nombre(d.renaissances, 0)))
	n.tuto = math.max(0, math.floor(nombre(d.tuto, 0)))
	if type(d.session) == "table" then
		n.session = Profil.copie(d.session)
	end
	if type(d.coups) == "table" then
		local proprio = tostring(d.userId or "inconnu")
		for i, c in ipairs(d.coups) do
			local e = nil
			if type(c) == "table" then
				e = Profil.normaliserExemplaire({
					uuid = "v0-" .. proprio .. "-" .. i,
					coupId = c.coupId,
					rang = c.rang or "commun",
					variante = c.variante or "normale",
					puissance = nombre(c.puissance, 0),
					tier = 1,
					relances = 0,
					banniere = "",
					zoneOrigine = math.max(1, math.min(Profil.ZONES_MAX, math.floor(nombre(c.zone, 1)))),
					source = "lancer",
					origine = "migration",
					paye = c.paye == true,
					lie = false,
					recuLe = creeLe,
					nonEchangeableJusqua = 0,
					favori = c.favori == true,
				}, creeLe)
			end
			if e then
				n.coups[e.uuid] = e
			else
				table.insert(n.antiTriche.drapeaux, "migration_v0_coup_invalide_" .. i)
			end
		end
	end
	if type(d.recus) == "table" then
		for _, r in ipairs(d.recus) do
			if type(r) == "string" and r ~= "" then
				table.insert(n.recus, r)
			end
		end
		while #n.recus > Profil.MAX_RECUS do
			table.remove(n.recus, 1)
		end
	end
	return n
end
-- M[2] = function(d) d.ress.nouveauChamp = 0; return d end   -- exemple : on AJOUTE

-- Renvoie (profil migré, nil) ou (nil, code) : PROFIL_ABSENT, PROFIL_CORROMPU,
-- VERSION_FUTURE, MIGRATION_ABSENTE, MIGRATION_ECHEC. N'altère jamais `d`.
function M.migrer(d, cible)
	if type(d) ~= "table" then
		return nil, "PROFIL_ABSENT"
	end
	cible = cible or M.CIBLE
	local v = d.v or 0
	if type(v) ~= "number" or v % 1 ~= 0 or v < 0 then
		return nil, "PROFIL_CORROMPU"
	end
	if v > cible then
		return nil, "VERSION_FUTURE"
	end
	local r = Profil.copie(d)
	r.v = v
	while r.v < cible do
		local etape = M[r.v + 1]
		if type(etape) ~= "function" then
			return nil, "MIGRATION_ABSENTE"
		end
		local suivant = etape(r)
		if type(suivant) ~= "table" then
			return nil, "MIGRATION_ECHEC"
		end
		suivant.v = r.v + 1
		r = suivant
	end
	return r
end

return M
