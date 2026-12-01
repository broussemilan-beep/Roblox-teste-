--!nonstrict
-- Rng : générateur xorshift32 (bit32 uniquement) et tirages pondérés / uniformes.
-- Module pur : aucun service Roblox, l'aléa est toujours passé en paramètre (rng() -> [0,1)).

local M = {}

M.Config = {
	GRAINE_DEFAUT = 2463534242, -- graine de Marsaglia, utilisée si la graine normalisée vaut 0
	MODULE_32 = 4294967296, -- 2^32
}

-- Vérifie qu'une valeur est un nombre fini.
local function estFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

-- Crée un générateur xorshift32 (décalages 13, 17, 5). Renvoie une fonction -> [0,1).
-- L'état est capturé dans la fermeture : aucun état global n'est modifié.
function M.xorshift32(graine)
	if not estFini(graine) then
		error("Rng.xorshift32 : graine invalide (" .. tostring(graine) .. ")")
	end
	local etat = math.floor(graine) % M.Config.MODULE_32
	if etat == 0 then
		etat = M.Config.GRAINE_DEFAUT -- xorshift ne doit jamais avoir un état nul
	end
	return function()
		local x = etat
		x = bit32.bxor(x, bit32.lshift(x, 13))
		x = bit32.bxor(x, bit32.rshift(x, 17))
		x = bit32.bxor(x, bit32.lshift(x, 5))
		etat = x
		return x / M.Config.MODULE_32
	end
end

-- Lit un tirage et vérifie qu'il est bien dans [0,1).
local function tirer(rng)
	if type(rng) ~= "function" then
		error("Rng : rng doit être une fonction")
	end
	local r = rng()
	if type(r) ~= "number" or r ~= r or r < 0 or r >= 1 then
		error("Rng : tirage hors de [0,1) (" .. tostring(r) .. ")")
	end
	return r
end

-- Tirage pondéré : parcourt `ordre` (déterministe), les poids absents valent 0.
-- Les clés de `poids` absentes de `ordre` sont ignorées. Ne modifie pas ses entrées.
function M.pondere(poids, ordre, rng)
	if type(poids) ~= "table" then
		error("Rng.pondere : poids doit être une table")
	end
	if type(ordre) ~= "table" or #ordre == 0 then
		error("Rng.pondere : ordre vide ou invalide")
	end
	local total = 0
	for _, cle in ipairs(ordre) do
		local p = poids[cle]
		if p ~= nil then
			if not estFini(p) or p < 0 then
				error("Rng.pondere : poids invalide pour " .. tostring(cle))
			end
			total += p
		end
	end
	if total <= 0 then
		error("Rng.pondere : somme des poids nulle")
	end
	local u = tirer(rng) * total
	local cumul = 0
	local dernier = nil
	for _, cle in ipairs(ordre) do
		local p = poids[cle] or 0
		if p > 0 then
			cumul += p
			dernier = cle
			if u < cumul then
				return cle
			end
		end
	end
	-- Garde-fou contre les arrondis : dernière clé de poids positif.
	return dernier
end

-- Tirage uniforme dans [min, max).
function M.uniforme(min, max, rng)
	if not estFini(min) or not estFini(max) then
		error("Rng.uniforme : bornes invalides")
	end
	if max < min then
		error("Rng.uniforme : max < min")
	end
	return min + (max - min) * tirer(rng)
end

return M
