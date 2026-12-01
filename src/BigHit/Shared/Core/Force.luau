--!nonstrict
-- Force : Force/s, multiplicateurs de paliers, coûts, frappes plafonnées côté serveur,
-- pièces par lancer, multiplicateur de Renaissance. Module pur, sans dépendance.

local M = {}

M.Config = {
	F1 = 2, -- Force/s au palier 1
	A1 = 1.4, -- multiplicateur par palier jusqu'à J_A1
	A2 = 1.25, -- multiplicateur par palier à partir de J_A2
	J_A1 = 16,
	J_A2 = 28,
	KMAX = 60, -- paliers d'entraînement
	C1 = 50, -- coût du palier 1
	B1 = 3, -- ratio de coût jusqu'à K_COUT
	B2 = 2, -- ratio de coût au-delà
	K_COUT = 24,
	CG1 = 100, -- coût du grade de lancement 1
	RATIO_GRADE = 3.75,
	JMAX = 24, -- grades de lancement
	CPS_MAX = 10, -- frappes/s acceptées par le serveur
	CPS_REF = 2, -- frappes/s de référence (fParS est atteint à CPS_REF)
	PIECES_K = 0.1, -- pièces par point de Force stockée
	PIECES_GRADE = 1.5, -- ×1,5 pièces par grade de lancement
	QUALITE = { rate = 0.5, bien = 1, perfect = 1.5, critique = 2 },
	PASS_FORCE = 2,
	PASS_PIECES = 2,
	RHO_MODE = "additif", -- "additif" : 1 + 0,5n ; "compose" : rho^n
	RHO_ADD = 0.5,
	RHO = 1.5,
}

local function champ(cfg, cle)
	if cfg ~= nil and cfg[cle] ~= nil then
		return cfg[cle]
	end
	return M.Config[cle]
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

local function validerEntier(x, min, max, nom)
	if type(x) ~= "number" or x ~= math.floor(x) or x < min or x > max then
		error("Force : " .. nom .. " invalide (" .. tostring(x) .. ")")
	end
end

-- Multiplicateur du palier j (j >= 2) : a1, puis interpolation linéaire, puis a2.
local function aPalier(j, cfg)
	local a1, a2 = champ(cfg, "A1"), champ(cfg, "A2")
	local j1, j2 = champ(cfg, "J_A1"), champ(cfg, "J_A2")
	if j <= j1 then
		return a1
	elseif j >= j2 then
		return a2
	end
	return a1 + (a2 - a1) * (j - j1) / (j2 - j1)
end

local function calculerTable(cfg)
	local t = { [0] = 1, [1] = 1 }
	local acc = 1
	for j = 2, champ(cfg, "KMAX") do
		acc *= aPalier(j, cfg)
		t[j] = acc
	end
	return t
end

-- Table précalculée des multiplicateurs (config par défaut)
M.TABLE_PALIERS = calculerTable(nil)

-- Π_{j=2..k} a(j). Le palier 0 (aucun achat) vaut 1.
function M.multiplicateurPalier(k, cfg)
	validerEntier(k, 0, champ(cfg, "KMAX"), "palier")
	if cfg == nil or cfg == M.Config then
		return M.TABLE_PALIERS[k]
	end
	local acc = 1
	for j = 2, k do
		acc *= aPalier(j, cfg)
	end
	return acc
end

-- Multiplicateur de Force lié aux Renaissances (source unique, utilisée par Renaissance).
function M.multRenaissance(n, cfg)
	validerEntier(n, 0, math.huge, "nombre de Renaissances")
	local mode = champ(cfg, "RHO_MODE")
	if mode == "compose" then
		return champ(cfg, "RHO") ^ n
	elseif mode == "additif" then
		return 1 + champ(cfg, "RHO_ADD") * n
	end
	error("Force : RHO_MODE inconnu (" .. tostring(mode) .. ")")
end

-- f1 * multPalier * multRenaissance * mc * max(boosts) * pass
function M.forceParSeconde(p, mc, boosts, passForce, cfg)
	if type(p) ~= "table" then
		error("Force.forceParSeconde : état de progression attendu")
	end
	if not estFini(mc) or mc <= 0 then
		error("Force.forceParSeconde : mc invalide (" .. tostring(mc) .. ")")
	end
	local mult = M.multiplicateurPalier(p.palierEntrainement or 1, cfg)
	local multR = M.multRenaissance(p.renaissances or 0, cfg)
	local boostMax = 1
	if type(boosts) == "table" then
		for _, b in ipairs(boosts) do
			if estFini(b) and b > boostMax then
				boostMax = b
			end
		end
	end
	local pass = passForce and champ(cfg, "PASS_FORCE") or 1
	return champ(cfg, "F1") * mult * multR * mc * boostMax * pass
end

-- Frappes plafonnées : le serveur n'accepte que CPS_MAX frappes/s sur la fenêtre dt.
function M.gainFrappes(nDemande, dtServeurS, fParS, cfg)
	local n = math.max(0, math.floor(sur(nDemande)))
	local dt = math.max(0, sur(dtServeurS))
	local f = math.max(0, sur(fParS))
	local plafond = math.floor(champ(cfg, "CPS_MAX") * dt + 0.5)
	local nAccepte = math.min(n, plafond)
	local gain = nAccepte * f / champ(cfg, "CPS_REF")
	return gain, nAccepte
end

-- Coût du palier d'entraînement k : c1*b1^(k-1) jusqu'à K_COUT, puis ratio b2.
function M.coutPalier(k, cfg)
	validerEntier(k, 1, champ(cfg, "KMAX"), "palier")
	local c1, b1, b2, kc = champ(cfg, "C1"), champ(cfg, "B1"), champ(cfg, "B2"), champ(cfg, "K_COUT")
	local cout
	if k <= kc then
		cout = c1 * b1 ^ (k - 1)
	else
		cout = c1 * b1 ^ (kc - 1) * b2 ^ (k - kc)
	end
	return math.floor(cout + 0.5)
end

-- Coût du grade de lancement g : ×3,75 par grade.
function M.coutGradeLancement(g, cfg)
	validerEntier(g, 1, champ(cfg, "JMAX"), "grade")
	return math.floor(champ(cfg, "CG1") * champ(cfg, "RATIO_GRADE") ^ (g - 1) + 0.5)
end

-- Pièces d'un lancer : proportionnelles à la Force stockée, ×1,5 par grade, × qualité, × pass.
function M.piecesParLancer(force, gradeLancement, qualite, passPieces, cfg)
	local q = champ(cfg, "QUALITE")[qualite]
	if q == nil then
		error("Force.piecesParLancer : qualité inconnue (" .. tostring(qualite) .. ")")
	end
	validerEntier(gradeLancement, 0, champ(cfg, "JMAX"), "grade")
	local f = sur(force)
	if f <= 0 then
		return 0
	end
	local g = math.max(1, gradeLancement)
	local pass = passPieces and champ(cfg, "PASS_PIECES") or 1
	local brut = champ(cfg, "PIECES_K") * f * champ(cfg, "PIECES_GRADE") ^ (g - 1) * q * pass
	return math.max(1, math.floor(brut + 1e-9))
end

return M
