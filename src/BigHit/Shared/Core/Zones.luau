--!nonstrict
-- Zones : table des seuils de Force S(z), ouverture des zones, Renaissances requises,
-- couloir de lancer, chance de zone et diamètre apparent de la Lune.
-- Module pur, sans dépendance.

local M = {}

-- Noms des 30 zones (axe 02)
local NOMS = {
	"Dojo", "Ville", "Plage", "Port", "Désert", "Canyon", "Jungle", "Marais", "Montagnes", "Glacier",
	"Volcan", "Abysses", "Cité Engloutie", "Temple des Mille Marches", "Toit du Monde",
	"Mer de Nuages", "Archipel Flottant", "Royaume de l'Orage", "Voile d'Aurore", "Citadelle Céleste",
	"Stratosphère", "Plaines de Cristal", "Pluie d'Étoiles", "Orbite Basse", "Anneau de Débris",
	"Dojo Orbital", "Nébuleuse", "Champ d'Astéroïdes", "Face Cachée", "LA LUNE",
}

M.Config = {
	NZ = 30,
	SEUIL_BASE = 500, -- S(2)
	SEUIL_RATIO = 2.5, -- S(z) = 500 * 2.5^(z-2), S(1) = 0
	CHANCE_ZONE_V4 = true,
	CHANCE_ZONE_RATIO = 1.1,
	LUNE_BASE = 1.5, -- degrés
	LUNE_RATIO = 1.12,
	COULOIR_BANDES = 8,
	COULOIR_SURVOL_MAX = 3,
	ZONE_PREMIERE_RENAISSANCE = 7, -- R1 exigée en z7
	PAS_RENAISSANCE = 2, -- puis +1 Renaissance toutes les 2 zones (R12 en z29)
	RENAISSANCE_MAX = 12,
}

local function construireSeuils(base, ratio, nz)
	local t = {}
	for z = 1, nz do
		t[z] = (z == 1) and 0 or base * ratio ^ (z - 2)
	end
	return t
end

-- Table précalculée des seuils (données de référence, surchargeable via cfg.SEUILS)
-- TABLE calibrée le 30/11 par tests/bighit/calib.luau (bissection : le joueur de référence de Simu atteint chaque zone à l'heure cible de la V4, ±15 %).
-- La formule géométrique 500 × 2,5^(z-2) (construireSeuils) ne tenait PAS le rythme : zone 6 en 0,5 h au lieu de 2 h, zones 25 à 30 jamais atteintes en 600 h.
-- Les zones impaires à partir de 13 s'ouvrent au même seuil que la paire précédente : c'est la Renaissance exigée qui règle leur heure, pas la Force.
M.SEUILS_FORMULE = construireSeuils(M.Config.SEUIL_BASE, M.Config.SEUIL_RATIO, M.Config.NZ)
M.Config.SEUILS = { 0, 480, 2809.6, 14558.749, 82771.777, 495710.8, 1212357, 31617751, 49865873, 5.4007038e+08, 5.7189318e+08, 4.672098e+09, 4.6725652e+09, 8.0964014e+09, 8.0972111e+09, 1.065467e+10, 1.0655735e+10, 1.3342771e+10, 1.3344105e+10, 1.6312463e+10, 1.6314094e+10, 1.9679799e+10, 1.9681767e+10, 2.3044646e+10, 2.3046951e+10, 2.6586895e+10, 2.6589554e+10, 3.0615165e+10, 3.0618227e+10, 4.5334153e+10 }
M.SEUILS = M.Config.SEUILS

local function champ(cfg, cle)
	if cfg ~= nil and cfg[cle] ~= nil then
		return cfg[cle]
	end
	return M.Config[cle]
end

local function estFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function validerZone(z, nz)
	if type(z) ~= "number" or z ~= math.floor(z) or z < 1 or z > nz then
		error("Zones : zone invalide (" .. tostring(z) .. ")")
	end
end

-- Renaissance requise par défaut : 0 avant z7, R1 en z7, +1 toutes les 2 zones, plafond R12.
local function renaissanceDefaut(z)
	local c = M.Config
	if z < c.ZONE_PREMIERE_RENAISSANCE then
		return 0
	end
	return math.min(c.RENAISSANCE_MAX, math.floor((z - c.ZONE_PREMIERE_RENAISSANCE) / c.PAS_RENAISSANCE) + 1)
end

-- Contenu par défaut (équivalent de zones.json)
local zonesDefaut = {}
for z = 1, M.Config.NZ do
	zonesDefaut[z] = { id = z, nom = NOMS[z], renaissance = renaissanceDefaut(z) }
end
M.CONTENU_DEFAUT = { zones = zonesDefaut }

-- Seuil de Force de la zone z.
function M.seuil(z, cfg)
	validerZone(z, champ(cfg, "NZ"))
	local t = (cfg == nil) and M.Config.SEUILS or cfg.SEUILS
	if t ~= nil then
		local v = t[z]
		if not estFini(v) then
			error("Zones.seuil : seuil absent pour la zone " .. tostring(z))
		end
		return v
	end
	if z == 1 then
		return 0
	end
	return champ(cfg, "SEUIL_BASE") * champ(cfg, "SEUIL_RATIO") ^ (z - 2)
end

local function listeZones(contenu)
	local zs = contenu.zones or contenu
	if type(zs) ~= "table" then
		error("Zones : contenu invalide")
	end
	return zs
end

local function trouverEntree(contenu, z)
	local zs = listeZones(contenu)
	local e = zs[z]
	if type(e) == "table" and (e.id == nil or e.id == z) then
		return e
	end
	for _, x in ipairs(zs) do
		if type(x) == "table" and x.id == z then
			return x
		end
	end
	return nil
end

-- Renaissances nécessaires pour entrer dans la zone z (lues dans le contenu, sinon défaut).
function M.renaissanceRequise(z, contenu)
	validerZone(z, M.Config.NZ)
	if contenu == nil then
		return renaissanceDefaut(z)
	end
	local e = trouverEntree(contenu, z)
	if e == nil then
		error("Zones.renaissanceRequise : zone " .. tostring(z) .. " absente du contenu")
	end
	local r = e.renaissance or e.renaissanceRequise or e.renaissance_requise or 0
	if type(r) ~= "number" or r ~= math.floor(r) or r < 0 then
		error("Zones.renaissanceRequise : valeur invalide pour la zone " .. tostring(z))
	end
	return r
end

-- Première zone exigeant au moins r Renaissances (nil si aucune).
function M.premiereZoneExigeant(r, contenu)
	local nz = M.Config.NZ
	if contenu ~= nil then
		nz = math.min(nz, #listeZones(contenu))
	end
	for z = 1, nz do
		if M.renaissanceRequise(z, contenu) >= r then
			return z
		end
	end
	return nil
end

-- Zone la plus haute ouverte : zones contiguës dont seuil ET Renaissance sont atteints ;
-- une zone déjà atteinte (zoneMax) reste ouverte.
function M.zoneOuverte(force, renaissances, zoneMax, contenu, cfg)
	if not estFini(force) then
		force = 0
	end
	if not estFini(renaissances) then
		renaissances = 0
	end
	local nz = champ(cfg, "NZ")
	local ouverte = 1
	for z = 2, nz do
		if force >= M.seuil(z, cfg) and renaissances >= M.renaissanceRequise(z, contenu) then
			ouverte = z
		else
			break
		end
	end
	local zm = 1
	if estFini(zoneMax) then
		zm = math.clamp(math.floor(zoneMax), 1, nz)
	end
	return math.max(ouverte, zm)
end

-- Position dans le couloir : bande 1..8 selon la partie fractionnaire, survol 0..3.
function M.positionCouloir(x, cfg)
	if not estFini(x) then
		x = 0
	end
	x = math.max(0, x)
	local bandes = champ(cfg, "COULOIR_BANDES")
	local frac = x - math.floor(x)
	local bande = math.clamp(math.floor(bandes * frac) + 1, 1, bandes)
	local survol = math.min(math.floor(x), champ(cfg, "COULOIR_SURVOL_MAX"))
	return bande, survol
end

-- Multiplicateur de chance de la zone (1.1^(z-1) si la règle V4 est active).
function M.chanceZone(z, cfg)
	validerZone(z, champ(cfg, "NZ"))
	if champ(cfg, "CHANCE_ZONE_V4") then
		return champ(cfg, "CHANCE_ZONE_RATIO") ^ (z - 1)
	end
	return 1
end

-- Diamètre apparent de la Lune en degrés.
function M.diametreLune(z, cfg)
	validerZone(z, champ(cfg, "NZ"))
	return champ(cfg, "LUNE_BASE") * champ(cfg, "LUNE_RATIO") ^ (z - 1)
end

return M
