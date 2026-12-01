-- OUTIL (pas un test) : calibre la TABLE des seuils de Force S(z) pour que le joueur de référence atteigne chaque zone à l'heure cible (Simu.TARGET_H).
-- Méthode : zone après zone, bissection (en échelle logarithmique) du seuil S(z) ; chaque essai est une simulation complète jusqu'à la zone z. Résultat : tableau Luau.
local Simu, Zones = LOADED.Simu, LOADED.Zones
local S = {}
local NZ = 30
for z = 1, NZ do S[z] = (z == 1) and 0 or 1e30 end
local function tempsPour(z, seuil)
	local t = {}
	for i = 1, NZ do t[i] = S[i] end
	t[z] = seuil
	local res = Simu.simuler({ zones = { NZ = NZ, SEUILS = t } })
	return res.heures[z]
end
local sortie = {}
for z = 2, NZ do
	local cible = Simu.TARGET_H[z]
	local lo, hi = math.max(S[z - 1], 1) * 1.0001, 1e16
	local meilleur = nil
	for _ = 1, 34 do
		local mid = math.sqrt(lo * hi)
		local h = tempsPour(z, mid)
		if h == nil or h > cible then hi = mid else lo = mid end
		meilleur = mid
	end
	S[z] = meilleur
	local h = tempsPour(z, S[z])
	sortie[#sortie + 1] = ("%2d  S=%.4g  atteinte à %.2f h (cible %.2f h)"):format(z, S[z], h or -1, cible)
	print(sortie[#sortie])
end
local lua = {}
for z = 1, NZ do lua[#lua + 1] = ("%.8g"):format(S[z]) end
print("SEUILS = { " .. table.concat(lua, ", ") .. " }")
