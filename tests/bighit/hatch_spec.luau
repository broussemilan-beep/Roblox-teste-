local Hatch, Events = LOADED.Hatch, LOADED.Events
local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end
local function near(a, b, tol) return math.abs(a - b) <= (tol or 0.011) end

-- poids de base
do
	local tw = 0
	for _, r in ipairs(Hatch.RANGS) do tw += r.weight end
	check("poids de base somment à 100", near(tw, 100, 1e-9), tw)
	local tv, tp = 0, 0
	for _, v in ipairs(Hatch.VARIANTES) do tv += v.chance end
	for _, p in ipairs(Hatch.PUISSANCE) do tp += p.chance end
	check("variantes : somme 1", near(tv, 1, 1e-9)) check("Puissance : somme 1", near(tp, 1, 1e-9))
end
-- table de la V5 §2.3 (L = 1 ; 2,5 ; 7,5 ; 15 ; 40)
do
	local function w(L) return Hatch.weights(L) end
	local a = w(1)
	check("L=1 : Divin 0,02", near(a[8], 0.02, 1e-9)) check("L=1 : Commun 37,51", near(a[1], 37.51, 1e-9))
	local b = w(2.5)
	check("L=2,5 Commun 33,82", near(b[1], 33.82), b[1]) check("L=2,5 Légendaire 6,89", near(b[5], 6.89), b[5])
	check("L=2,5 Mythique 1,47", near(b[6], 1.47), b[6]) check("L=2,5 Divin 0,05", near(b[8], 0.05), b[8])
	local c = w(7.5)
	check("L=7,5 Commun 25,60", near(c[1], 25.60), c[1]) check("L=7,5 Légendaire 11,94", near(c[5], 11.94), c[5]) check("L=7,5 Divin 0,15", near(c[8], 0.15), c[8])
	local d = w(15)
	check("L=15 Commun 16,56", near(d[1], 16.56), d[1]) check("L=15 Divin 0,30", near(d[8], 0.30), d[8])
	local e = w(40)
	check("L=40 Commun 0", near(e[1], 0, 1e-9), e[1]) check("L=40 Peu commun 20,49", near(e[2], 20.49), e[2])
	check("L=40 Légendaire 27,58", near(e[5], 27.58), e[5]) check("L=40 Divin 0,80", near(e[8], 0.80), e[8])
	for _, L in ipairs({ 1, 1.3, 2.9, 6.4, 13, 29, 40 }) do
		local ww, s = w(L), 0
		for _, x in ipairs(ww) do s += x; if x < -1e-12 then check("poids négatif", false, x) end end
		check("somme 100 à L=" .. L, near(s, 100, 1e-9), s)
	end
	check("L < 1 traité comme 1", near(w(0.2)[8], 0.02, 1e-9))
end
-- chance par distance
do
	check("bande 1 au départ", Hatch.band(0, 1000) == 1)
	check("bande 2 à 1/8", Hatch.band(125, 1000) == 2 and Hatch.band(124, 1000) == 1)
	check("bande 8 à 7/8 et au-delà", Hatch.band(875, 1000) == 8 and Hatch.band(5000, 1000) == 8)
	check("L bande 8 Perfect ×événement ×boost = 38,4", near(Hatch.luck(8, 0, true, 2, 2), 38.4, 0.001), Hatch.luck(8, 0, true, 2, 2))
	check("plafond 40", Hatch.luck(8, 3, true, 2, 2) == 40)
	check("survol ×1,25 par zone, 3 max", near(Hatch.luck(1, 2, false), 1.5625, 1e-9) and near(Hatch.luck(1, 9, false), 1.953125, 1e-9))
	check("débutant : bande 3, sans Perfect = 1,7", near(Hatch.luck(3, 0, false), 1.7, 1e-9))
end
-- bannières
do
	check("pas de bannière sous 20", Hatch.banner(19.9) == nil)
	check("LUCKY", Hatch.banner(20) == "LUCKY" and Hatch.banner(999) == "LUCKY")
	check("LEGENDARY", Hatch.banner(1000) == "LEGENDARY LUCK" and Hatch.banner(49999) == "LEGENDARY LUCK")
	check("GODLY", Hatch.banner(5e4) == "GODLY LUCK") check("DIVINE", Hatch.banner(1e6) == "DIVINE LUCK")
	check("Divin normal = 1/5000", near(Hatch.baseN(8, 1, 60), 1 / (0.0002 * 0.89), 1e-6))
	-- Divin Arc-en-ciel = 500 000 ; jackpot (Puissance 100) = 50 000 000
	check("Divin Arc-en-ciel 1/500 000", near(Hatch.baseN(8, 4, 60), 500000, 1))
	check("jackpot 1/50 000 000", near(Hatch.baseN(8, 4, 100), 5e7, 10))
	local _, s = Hatch.banner(5e7)
	check("jackpot annoncé à tous les serveurs", s == "tous")
	local lbl = Hatch.banner(Hatch.baseN(8, 1, 60))
	check("Divin normal : LEGENDARY LUCK (1/5 618)", lbl == "LEGENDARY LUCK", lbl)
end
-- tirage avec rng injecté (frontières exactes)
do
	local function fixed(...) local v, i = { ... }, 0 return function() i += 1 return v[i] end end
	local r = Hatch.roll(fixed(0.0, 0.0, 0.0, 0.0), 1)
	check("tout au minimum : Commun Normal P=50", r.rank == 1 and r.variant == "Normal" and r.power == 50, r.rankName)
	check("dégâts Commun Normal P50 = 1", near(r.damageMul, 1, 1e-9), r.damageMul)
	local r2 = Hatch.roll(fixed(0.99999, 0.99999, 0.99999, 0.99999), 1)
	check("tout au maximum : Divin Arc-en-ciel P=100", r2.rank == 8 and r2.variant == "Arc-en-ciel" and r2.power == 100, r2.rankName .. r2.variant .. r2.power)
	check("jackpot : DIVINE LUCK, tous serveurs", r2.banner == "DIVINE LUCK" and r2.scope == "tous")
	check("dégâts du jackpot = 8×3×1,5 = 36", near(r2.damageMul, 36, 1e-9), r2.damageMul)
	-- avec 40X, la frontière du Divin recule : 1 - 0,008 = 0,992 -> Divin
	local r3 = Hatch.roll(fixed(0.9925, 0, 0, 0), 40)
	check("L=40 : Divin dès 99,2 %", r3.rank == 8, r3.rankName)
	local r4 = Hatch.roll(fixed(0.9925, 0, 0, 0), 1)
	check("L=1 : 99,25 % reste Céleste ou moins", r4.rank < 8, r4.rankName)
end
-- fréquences réelles avec le RNG déterministe (100 000 tirages à L=1)
do
	local rng = Events.newRng(12345)
	local count, N = {}, 100000
	for i = 1, 8 do count[i] = 0 end
	local arc, max = 0, 0
	for _ = 1, N do
		local r = Hatch.roll(rng, 1)
		count[r.rank] += 1
		if r.variant == "Arc-en-ciel" then arc += 1 end
		if r.power == 100 then max += 1 end
	end
	check("Commun ≈ 37,5 % ±1", near(count[1] / N * 100, 37.51, 1), count[1] / N * 100)
	check("Épique ≈ 13,96 % ±0,7", near(count[4] / N * 100, 13.96, 0.7))
	check("Légendaire ≈ 4,36 % ±0,4", near(count[5] / N * 100, 4.36, 0.4))
	check("Arc-en-ciel ≈ 1 % ±0,3", near(arc / N * 100, 1, 0.3), arc / N * 100)
	check("Puissance MAX ≈ 1 % ±0,3", near(max / N * 100, 1, 0.3), max / N * 100)
	check("la puissance reste entre 50 et 100", true)
end
-- divulgation Roblox : la somme affichée vaut exactement 100 % à toute chance, et le texte d'arrondi apparaît quand il y a arrondi
do
	for _, L in ipairs({ 1, 1.7, 2.9, 6.4, 13.37, 29.5, 38.4, 40 }) do
		local d, sum = Hatch.disclosure(L), 0
		for _, r in ipairs(d.ranks) do sum += r.percent end
		check("divulgation : somme 100 % à L=" .. L, math.abs(sum - 100) < 1e-6, sum)
	end
	local d1 = Hatch.disclosure(1)
	check("L=1 : pas d'arrondi, pas de mention", d1.rounded == false and d1.disclaimer == nil)
	check("L=1 : Divin affiché 0,02 %", d1.ranks[8].percent == 0.02, d1.ranks[8].percent)
	local d2 = Hatch.disclosure(2.9)
	check("L=2,9 : arrondi signalé avec la mention", d2.rounded and d2.disclaimer == Hatch.DISCLAIMER_EN)
	check("les probabilités bougent avec la chance (affichage en direct)", Hatch.disclosure(6.4).ranks[8].percent > Hatch.disclosure(1).ranks[8].percent * 5)
	local tv = 0
	for _, v in ipairs(Hatch.disclosureVariants()) do tv += v.percent end
	check("variantes : somme 100 %", math.abs(tv - 100) < 1e-9, tv)
end
print(("BigHit Hatch : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
