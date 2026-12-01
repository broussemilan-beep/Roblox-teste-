--!nonstrict
-- BIG HIT : éclosion d'un Noyau (rang, variante, Puissance) et chance par distance. Pur et testable. Source : CONCEPTION_V5 §1 et §2.
-- Même échelle de poids dans toutes les zones (copie de la structure de Steal an Egg). Aucune pitié sur les Noyaux.
local Hatch = {}

Hatch.RANGS = {
	{ rank = 1, name = "Commun", weight = 37.51, dmg = 1 },
	{ rank = 2, name = "Peu commun", weight = 26.27, dmg = 1.3 },
	{ rank = 3, name = "Rare", weight = 16.83, dmg = 1.7 },
	{ rank = 4, name = "Épique", weight = 13.96, dmg = 2.2 },
	{ rank = 5, name = "Légendaire", weight = 4.36, dmg = 3 },
	{ rank = 6, name = "Mythique", weight = 0.74, dmg = 4 },
	{ rank = 7, name = "Céleste", weight = 0.31, dmg = 5.5 },
	{ rank = 8, name = "Divin", weight = 0.02, dmg = 8 },
}
-- Exposant de chance par rang : le poids du rang est multiplié par L^exposant (1 = proportionnel).
Hatch.LUCK_EXP = { [5] = 0.5, [6] = 0.75, [7] = 0.9, [8] = 1 }
Hatch.VARIANTES = {
	{ name = "Normal", chance = 0.89, dmg = 1 },
	{ name = "Argent", chance = 0.06, dmg = 1.5 },
	{ name = "Or", chance = 0.04, dmg = 2 },
	{ name = "Arc-en-ciel", chance = 0.01, dmg = 3 },
}
-- Puissance : tranche -> chance (somme 1) ; la valeur P est uniforme dans la tranche ; le coup inflige ×(0,5 + P/100).
Hatch.PUISSANCE = { { lo = 50, hi = 79, chance = 0.70 }, { lo = 80, hi = 89, chance = 0.20 }, { lo = 90, hi = 99, chance = 0.09 }, { lo = 100, hi = 100, chance = 0.01 } }

Hatch.BANDES = { 1.0, 1.3, 1.7, 2.2, 2.9, 3.7, 4.9, 6.4 }   -- multiplicateur B_k des 8 bandes du couloir
Hatch.SURVOL = 1.25
Hatch.SURVOL_MAX = 3
Hatch.PERFECT = 1.5
Hatch.LUCK_CAP = 40

-- Bande atteinte (1 à 8) selon la fraction de la distance de zone D_z : seuils 0, 1/8, ... 7/8 ; au-delà de D_z on reste en bande 8.
function Hatch.band(distance, dz)
	if dz <= 0 or distance < 0 then return 1 end
	local b = math.floor(distance / dz * 8) + 1
	return math.max(1, math.min(8, b))
end

-- Chance L = B_k × 1,25^s × Perfect × Événement × Boost, plafonnée à 40. zonesFlown : nombre de zones survolées (≤ 3).
function Hatch.luck(band, zonesFlown, perfect, eventMul, boostMul)
	local s = math.max(0, math.min(Hatch.SURVOL_MAX, zonesFlown or 0))
	local l = Hatch.BANDES[math.max(1, math.min(8, band))] * (Hatch.SURVOL ^ s)
	if perfect then l *= Hatch.PERFECT end
	l *= (eventMul or 1) * (boostMul or 1)
	return math.min(l, Hatch.LUCK_CAP)
end

-- Poids (en %) des 8 rangs pour une chance L. L'excédent est retiré d'abord du Commun, puis du Peu commun. Somme = 100.
function Hatch.weights(L)
	L = math.max(1, L or 1)
	local w, excess = {}, 0
	for i, r in ipairs(Hatch.RANGS) do
		local e = Hatch.LUCK_EXP[r.rank]
		w[i] = e and r.weight * (L ^ e) or r.weight
		if e then excess += w[i] - r.weight end
	end
	for _, i in ipairs({ 1, 2 }) do
		local take = math.min(excess, w[i])
		w[i] -= take
		excess -= take
	end
	return w
end

local function pickWeighted(w, r01)
	local total = 0
	for _, x in ipairs(w) do total += x end
	local t = r01 * total
	for i, x in ipairs(w) do
		t -= x
		if t < 0 then return i end
	end
	return #w
end

-- Annonce selon N = 1/(p_rang_base × p_variante × (0,01 si Puissance 100)). Le N est celui de BASE (chance ×1).
function Hatch.baseN(rank, variantIndex, power)
	local p = Hatch.RANGS[rank].weight / 100 * Hatch.VARIANTES[variantIndex].chance
	if power >= 100 then p *= Hatch.PUISSANCE[4].chance end
	return 1 / p
end
function Hatch.banner(n)
	if n >= 1e6 then return "DIVINE LUCK", "tous" end
	if n >= 5e4 then return "GODLY LUCK", "serveur+bandeau" end
	if n >= 1e3 then return "LEGENDARY LUCK", "serveur" end
	if n >= 20 then return "LUCKY", "soi" end
	return nil, nil
end

-- Éclosion : rng() renvoie un nombre dans [0,1). Trois à quatre tirages, dans cet ordre : rang, variante, tranche de Puissance, valeur.
function Hatch.roll(rng, L)
	local rank = pickWeighted(Hatch.weights(L), rng())
	local v = pickWeighted((function() local t = {} for i, x in ipairs(Hatch.VARIANTES) do t[i] = x.chance end return t end)(), rng())
	local tranche = pickWeighted((function() local t = {} for i, x in ipairs(Hatch.PUISSANCE) do t[i] = x.chance end return t end)(), rng())
	local pw = Hatch.PUISSANCE[tranche]
	local power = pw.lo + math.floor(rng() * (pw.hi - pw.lo + 1))
	power = math.min(power, pw.hi)
	local n = Hatch.baseN(rank, v, power)
	local label, scope = Hatch.banner(n)
	local dmg = Hatch.RANGS[rank].dmg * Hatch.VARIANTES[v].dmg * (0.5 + power / 100)
	return { rank = rank, rankName = Hatch.RANGS[rank].name, variant = Hatch.VARIANTES[v].name, power = power, baseN = n, banner = label, scope = scope, damageMul = dmg }
end

-- DIVULGATION DES PROBABILITÉS (politique Roblox « paid random items », page officielle du 24/11/2026, voir CONFORMITE_ROBLOX_VERIFIEE.md).
-- À afficher AVANT l'achat d'un Noyau (ou d'un boost de chance) payé en Robux, directement ou via une monnaie achetée en Robux.
-- Renvoie les probabilités de chaque rang à la chance L ACTIVE (elles bougent avec les boosts : « mises à jour en direct ») et un indicateur « arrondi ».
-- Arrondi : 4 décimales ; la page autorise l'arrondi avec la mention « Probabilities are rounded... » ; la somme exacte à 100 % est garantie en
-- ajoutant l'écart au rang le plus probable.
Hatch.DISCLAIMER_EN = "Probabilities are rounded; total of displayed individual probabilities may not equal 100%."
function Hatch.disclosure(L)
	local w = Hatch.weights(L)
	local out, sum, rounded = {}, 0, false
	local top = 1
	for i, x in ipairs(w) do
		local r = math.floor(x * 10000 + 0.5) / 10000
		if math.abs(r - x) > 1e-9 then rounded = true end
		out[i] = { rank = i, name = Hatch.RANGS[i].name, percent = r }
		sum += r
		if x > w[top] then top = i end
	end
	local gap = math.floor((100 - sum) * 10000 + 0.5) / 10000
	if gap ~= 0 then out[top].percent = math.floor((out[top].percent + gap) * 10000 + 0.5) / 10000 end
	return { luck = L or 1, ranks = out, rounded = rounded, disclaimer = rounded and Hatch.DISCLAIMER_EN or nil }
end
function Hatch.disclosureVariants()
	local out = {}
	for i, v in ipairs(Hatch.VARIANTES) do out[i] = { name = v.name, percent = v.chance * 100 } end
	return out
end

return Hatch
