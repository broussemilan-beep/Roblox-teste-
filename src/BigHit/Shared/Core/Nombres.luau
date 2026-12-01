--!nonstrict
-- Nombres : affichage compact des grands nombres (1250 -> "1,25 K", Qa = 1e15)
-- et conversion logarithmique entière pour les classements (OrderedDataStore).

local M = {}

M.Config = {
	-- Échelle courte : K=1e3, M=1e6, B=1e9, T=1e12, Qa=1e15, ...
	SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" },
	CHIFFRES_SIGNIFICATIFS = 3,
	SEPARATEUR_DECIMAL = ",",
}

-- Nombre de décimales pour garder 3 chiffres significatifs sur une mantisse dans [1,1000).
local function decimales(m)
	if m < 10 then
		return 2
	elseif m < 100 then
		return 1
	end
	return 0
end

local function arrondir(m, d)
	local f = 10 ^ d
	return math.floor(m * f + 0.5) / f
end

-- Formate un nombre : 3 chiffres significatifs, virgule décimale, zéros inutiles retirés.
function M.formater(n)
	if type(n) ~= "number" then
		error("Nombres.formater : nombre attendu (" .. tostring(n) .. ")")
	end
	if n ~= n then
		return "NaN"
	end
	if n == math.huge then
		return "∞"
	elseif n == -math.huge then
		return "-∞"
	end
	local signe = n < 0 and "-" or ""
	local a = math.abs(n)
	local suffixes = M.Config.SUFFIXES
	local sep = M.Config.SEPARATEUR_DECIMAL

	local g = 0
	if a >= 1000 then
		g = math.floor(math.log10(a) / 3)
	end
	local m = a / 1000 ^ g
	-- Corrections d'imprécision de log10
	while m >= 1000 do
		g += 1
		m = a / 1000 ^ g
	end
	while g > 0 and m < 1 do
		g -= 1
		m = a / 1000 ^ g
	end

	local d = decimales(m)
	local r = arrondir(m, d)
	if r >= 1000 then
		-- 999,95 K -> 1 M
		g += 1
		m = a / 1000 ^ g
		d = decimales(m)
		r = arrondir(m, d)
	end
	if r == 0 then
		return "0"
	end

	if g + 1 > #suffixes then
		-- Au-delà du dernier suffixe : notation scientifique
		local s = string.format("%.2e", a)
		s = string.gsub(s, "%.", sep)
		return signe .. s
	end

	local s = string.format("%." .. d .. "f", r)
	if d > 0 then
		s = string.gsub(s, "0+$", "")
		s = string.gsub(s, "%.$", "")
	end
	s = string.gsub(s, "%.", sep)
	local suffixe = suffixes[g + 1]
	if suffixe ~= "" then
		s = s .. " " .. suffixe
	end
	return signe .. s
end

-- floor(log10(max(n,1)) * echelle) : entier croissant avec n, adapté aux classements.
function M.log10Entier(n, echelle)
	if type(n) ~= "number" or n ~= n then
		error("Nombres.log10Entier : nombre attendu")
	end
	if type(echelle) ~= "number" or echelle ~= echelle or echelle <= 0 or echelle == math.huge then
		error("Nombres.log10Entier : échelle invalide")
	end
	if n <= 1 then
		return 0
	end
	if n == math.huge then
		error("Nombres.log10Entier : infini non classable")
	end
	return math.floor(math.log10(n) * echelle + 1e-9)
end

-- Inverse approché de log10Entier (affichage d'un score de classement).
function M.depuisLog10Entier(v, echelle)
	if type(v) ~= "number" or type(echelle) ~= "number" or echelle <= 0 then
		error("Nombres.depuisLog10Entier : paramètres invalides")
	end
	return 10 ^ (v / echelle)
end

return M
