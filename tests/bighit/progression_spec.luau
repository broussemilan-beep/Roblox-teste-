local Rng, Nombres, Zones, Force, Renaissance = LOADED.Rng, LOADED.Nombres, LOADED.Zones, LOADED.Force, LOADED.Renaissance
-- Ces vecteurs de test sont écrits pour la FORMULE 500×2,5^(z-2) ; la table calibrée (Zones.Config.SEUILS) est testée dans simu_spec.
do local Z = LOADED.Zones; Z.Config.SEUILS = Z.SEUILS_FORMULE; Z.SEUILS = Z.SEUILS_FORMULE end

local passed, failed = 0, 0
local function check(name, cond, info)
	if cond then
		passed += 1
	else
		failed += 1
		print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or ""))
	end
end

local function proche(a, b, tol)
	tol = tol or 1e-9
	return type(a) == "number" and math.abs(a - b) <= tol * math.max(1, math.abs(b))
end
local function echoue(f, ...)
	local ok = pcall(f, ...)
	return not ok
end
local function constante(v)
	return function()
		return v
	end
end
local function copie(t)
	local c = {}
	for k, v in pairs(t) do
		c[k] = v
	end
	return c
end
local function egales(a, b)
	for k, v in pairs(a) do
		if b[k] ~= v then
			return false
		end
	end
	for k, v in pairs(b) do
		if a[k] ~= v then
			return false
		end
	end
	return true
end

-- ===================== Rng =====================
do
	local r = Rng.xorshift32(2463534242)
	local v = r() * 4294967296
	check("xorshift32 vecteur Marsaglia", v == 723471715, v)

	local a, b = Rng.xorshift32(42), Rng.xorshift32(42)
	local identiques = true
	for _ = 1, 100 do
		if a() ~= b() then
			identiques = false
		end
	end
	check("xorshift32 déterministe", identiques)

	check("xorshift32 graine 0 = graine par défaut", Rng.xorshift32(0)() == Rng.xorshift32(2463534242)())
	check("xorshift32 graines différentes", Rng.xorshift32(1)() ~= Rng.xorshift32(2)())

	local g = Rng.xorshift32(7)
	local dansBornes = true
	for _ = 1, 1000 do
		local x = g()
		if x < 0 or x >= 1 then
			dansBornes = false
		end
	end
	check("xorshift32 dans [0,1)", dansBornes)
	check("xorshift32 graine invalide", echoue(Rng.xorshift32, "abc"))
	check("xorshift32 graine NaN", echoue(Rng.xorshift32, 0 / 0))

	local poids, ordre = { a = 1, b = 3 }, { "a", "b" }
	local avant = copie(poids)
	check("pondere rng=0 -> a", Rng.pondere(poids, ordre, constante(0)) == "a")
	check("pondere borne 0.2499 -> a", Rng.pondere(poids, ordre, constante(0.2499)) == "a")
	check("pondere borne 0.25 -> b", Rng.pondere(poids, ordre, constante(0.25)) == "b")
	check("pondere 0.9999 -> b", Rng.pondere(poids, ordre, constante(0.9999)) == "b")
	check("pondere ne modifie pas les poids", egales(avant, poids))

	local rz = Rng.xorshift32(99)
	local seulB = true
	for _ = 1, 1000 do
		if Rng.pondere({ a = 0, b = 1, c = 0 }, { "a", "b", "c" }, rz) ~= "b" then
			seulB = false
		end
	end
	check("pondere poids nul jamais tiré", seulB)

	local rd = Rng.xorshift32(12345)
	local nb = 0
	for _ = 1, 20000 do
		if Rng.pondere(poids, ordre, rd) == "b" then
			nb += 1
		end
	end
	check("pondere distribution 1:3", nb / 20000 > 0.72 and nb / 20000 < 0.78, nb / 20000)

	check("pondere ordre vide", echoue(Rng.pondere, poids, {}, constante(0)))
	check("pondere poids négatif", echoue(Rng.pondere, { a = -1, b = 2 }, ordre, constante(0)))
	check("pondere somme nulle", echoue(Rng.pondere, { a = 0, b = 0 }, ordre, constante(0)))
	check("pondere rng hors bornes", echoue(Rng.pondere, poids, ordre, constante(1)))

	check("uniforme milieu", Rng.uniforme(10, 20, constante(0.5)) == 15)
	check("uniforme min", Rng.uniforme(10, 20, constante(0)) == 10)
	check("uniforme min=max", Rng.uniforme(5, 5, constante(0.3)) == 5)
	check("uniforme max<min", echoue(Rng.uniforme, 20, 10, constante(0.5)))
end

-- ===================== Nombres =====================
do
	local cas = {
		{ 1250, "1,25 K" },
		{ 6.94e13, "69,4 T" },
		{ 1e15, "1 Qa" },
		{ 0, "0" },
		{ 999, "999" },
		{ 1000, "1 K" },
		{ 999950, "1 M" },
		{ -1500, "-1,5 K" },
		{ 12345678, "12,3 M" },
		{ 12.5, "12,5" },
		{ 1.5e18, "1,5 Qi" },
		{ 500, "500" },
	}
	for _, c in ipairs(cas) do
		local s = Nombres.formater(c[1])
		check("formater " .. tostring(c[1]), s == c[2], s)
	end
	check("formater très grand -> scientifique", string.find(Nombres.formater(1e300), "e") ~= nil)
	check("formater type invalide", echoue(Nombres.formater, "x"))
	check("formater idempotent", Nombres.formater(1250) == Nombres.formater(1250))

	check("log10Entier 1e6", Nombres.log10Entier(1e6, 1000) == 6000)
	check("log10Entier 0", Nombres.log10Entier(0, 100) == 0)
	check("log10Entier 1250", Nombres.log10Entier(1250, 100) == 309)
	check("log10Entier monotone", Nombres.log10Entier(1e15, 1000) > Nombres.log10Entier(1e14, 1000))
	local v = Nombres.log10Entier(123456.789, 1000)
	check("log10Entier entier", v == math.floor(v))
	check("log10Entier échelle 0", echoue(Nombres.log10Entier, 10, 0))
end

-- ===================== Zones =====================
do
	check("seuil z1 = 0", Zones.seuil(1) == 0)
	check("seuil z2 = 500", Zones.seuil(2) == 500)
	check("seuil z3 = 1250", Zones.seuil(3) == 1250)
	check("seuil z4 = 3125", Zones.seuil(4) == 3125)
	check("seuil z30", proche(Zones.seuil(30), 500 * 2.5 ^ 28))
	check("seuil z30 affiché 69,4 T", Nombres.formater(Zones.seuil(30)) == "69,4 T", Nombres.formater(Zones.seuil(30)))
	local croissant = true
	for z = 2, 30 do
		if Zones.seuil(z) <= Zones.seuil(z - 1) then
			croissant = false
		end
	end
	check("seuils strictement croissants", croissant)
	check("table SEUILS de 30 zones", #Zones.SEUILS == 30)

	local cfgV3 = { SEUIL_BASE = 500, SEUIL_RATIO = 4.5 }
	check("seuil V3 z3 = 2250", Zones.seuil(3, cfgV3) == 2250)
	check("seuil V3 z4 ≈ 10 k", Zones.seuil(4, cfgV3) == 10125)
	check("seuil z0 erreur", echoue(Zones.seuil, 0))
	check("seuil z31 erreur", echoue(Zones.seuil, 31))
	check("seuil z2.5 erreur", echoue(Zones.seuil, 2.5))

	check("R requise z6 = 0", Zones.renaissanceRequise(6) == 0)
	check("R requise z7 = 1", Zones.renaissanceRequise(7) == 1)
	check("R requise z8 = 1", Zones.renaissanceRequise(8) == 1)
	check("R requise z9 = 2", Zones.renaissanceRequise(9) == 2)
	check("R requise z29 = 12", Zones.renaissanceRequise(29) == 12)
	check("R requise z30 = 12", Zones.renaissanceRequise(30) == 12)
	local nonDecroissant, coherent = true, true
	for z = 1, 30 do
		if z > 1 and Zones.renaissanceRequise(z) < Zones.renaissanceRequise(z - 1) then
			nonDecroissant = false
		end
		if Zones.renaissanceRequise(z, Zones.CONTENU_DEFAUT) ~= Zones.renaissanceRequise(z) then
			coherent = false
		end
	end
	check("R requise non décroissante", nonDecroissant)
	check("contenu par défaut cohérent", coherent)
	check("contenu par défaut z30 = LA LUNE", Zones.CONTENU_DEFAUT.zones[30].nom == "LA LUNE")

	local c = { zones = { { id = 1, renaissance = 0 }, { id = 2, renaissance = 3 } } }
	check("R requise contenu custom", Zones.renaissanceRequise(2, c) == 3)
	check("R requise zone absente du contenu", echoue(Zones.renaissanceRequise, 3, c))
	check("première zone exigeant R1", Zones.premiereZoneExigeant(1) == 7)
	check("première zone exigeant R12", Zones.premiereZoneExigeant(12) == 29)
	check("aucune zone exigeant R13", Zones.premiereZoneExigeant(13) == nil)

	check("zoneOuverte départ", Zones.zoneOuverte(0, 0, 1) == 1)
	check("zoneOuverte 500 -> z2", Zones.zoneOuverte(500, 0, 1) == 2)
	check("zoneOuverte 499.99 -> z1", Zones.zoneOuverte(499.99, 0, 1) == 1)
	check("zoneOuverte bloquée par R1", Zones.zoneOuverte(1e9, 0, 1) == 6)
	check("zoneOuverte R1 -> z8", Zones.zoneOuverte(1e9, 1, 1) == 8)
	check("zoneOuverte garde zoneMax", Zones.zoneOuverte(0, 1, 8) == 8)
	check("zoneOuverte force NaN", Zones.zoneOuverte(0 / 0, 0, 1) == 1)
	check("zoneOuverte tout débloqué", Zones.zoneOuverte(1e20, 12, 1) == 30)

	local b, s = Zones.positionCouloir(2.3)
	check("couloir 2.3", b == 3 and s == 2, tostring(b) .. "/" .. tostring(s))
	b, s = Zones.positionCouloir(5.99)
	check("couloir 5.99", b == 8 and s == 3)
	b, s = Zones.positionCouloir(0)
	check("couloir 0", b == 1 and s == 0)
	b, s = Zones.positionCouloir(-4)
	check("couloir négatif", b == 1 and s == 0)

	check("chanceZone z1", Zones.chanceZone(1) == 1)
	check("chanceZone z3", proche(Zones.chanceZone(3), 1.21))
	check("chanceZone V4 inactif", Zones.chanceZone(10, { CHANCE_ZONE_V4 = false }) == 1)
	check("diamètre lune z1", proche(Zones.diametreLune(1), 1.5))
	check("diamètre lune z2", proche(Zones.diametreLune(2), 1.68))
end

-- ===================== Force =====================
do
	check("Config CPS_MAX", Force.Config.CPS_MAX == 10)
	check("Config CPS_REF", Force.Config.CPS_REF == 2)
	check("Config A1", Force.Config.A1 == 1.4)

	check("multPalier 0", Force.multiplicateurPalier(0) == 1)
	check("multPalier 1", Force.multiplicateurPalier(1) == 1)
	check("multPalier 2", proche(Force.multiplicateurPalier(2), 1.4))
	check("multPalier 16", proche(Force.multiplicateurPalier(16), 1.4 ^ 15))
	local a17 = 1.4 + (Force.Config.A2 - 1.4) / 12
	check("multPalier 17 interpolé", proche(Force.multiplicateurPalier(17), 1.4 ^ 15 * a17))
	check("multPalier ratio 28 = A2", proche(Force.multiplicateurPalier(28) / Force.multiplicateurPalier(27), Force.Config.A2))
	check("multPalier ratio 60 = A2", proche(Force.multiplicateurPalier(60) / Force.multiplicateurPalier(59), Force.Config.A2))
	check("multPalier 61 erreur", echoue(Force.multiplicateurPalier, 61))
	check("multPalier cfg custom", proche(Force.multiplicateurPalier(5, { A1 = 2, A2 = 2 }), 16))
	check("multPalier table = calcul", proche(Force.multiplicateurPalier(40), Force.multiplicateurPalier(40, { A1 = 1.4 })))

	local p1 = { force = 0, pieces = 0, palierEntrainement = 1, gradeLancement = 1, zoneMax = 1, zoneActive = 1, renaissances = 0, eclipse = 0 }
	check("Force/s de base", Force.forceParSeconde(p1, 1, {}, false) == 2)
	local p2 = copie(p1)
	p2.palierEntrainement = 2
	p2.renaissances = 1
	local avant = copie(p2)
	check("Force/s composée", proche(Force.forceParSeconde(p2, 2, { 1.5, 3 }, true), 50.4))
	check("Force/s n'altère pas l'état", egales(avant, p2))
	check("Force/s boosts < 1 ignorés", Force.forceParSeconde(p1, 1, { 0.5 }, false) == 2)
	check("Force/s mc invalide", echoue(Force.forceParSeconde, p1, 0, {}, false))

	local g, n = Force.gainFrappes(30, 1, 4)
	check("frappes plafonnées", n == 10 and g == 20)
	g, n = Force.gainFrappes(30, 0.25, 4)
	check("frappes dt 0.25 -> 3", n == 3 and g == 6)
	g, n = Force.gainFrappes(2, 1, 4)
	check("frappes sous plafond", n == 2 and g == 4)
	g, n = Force.gainFrappes(-5, 1, 4)
	check("frappes négatives", n == 0 and g == 0)
	g, n = Force.gainFrappes(5, 0 / 0, 4)
	check("frappes dt NaN", n == 0 and g == 0)
	g, n = Force.gainFrappes(3.7, 1, 2)
	check("frappes non entières", n == 3 and g == 3)
	g, n = Force.gainFrappes(1e9, math.huge, 4)
	check("frappes dt infini", n == 0)
	local g1, n1 = Force.gainFrappes(7, 0.5, 3)
	local g2, n2 = Force.gainFrappes(7, 0.5, 3)
	check("frappes idempotent", g1 == g2 and n1 == n2)

	check("coût palier 1", Force.coutPalier(1) == 50)
	check("coût palier 2", Force.coutPalier(2) == 150)
	check("coût palier 24", Force.coutPalier(24) == 50 * 3 ^ 23)
	check("coût palier 25 (b2)", Force.coutPalier(25) == 50 * 3 ^ 23 * 2)
	check("coût palier 0 erreur", echoue(Force.coutPalier, 0))
	check("coût grade 1", Force.coutGradeLancement(1) == 100)
	check("coût grade 2", Force.coutGradeLancement(2) == 375)
	check("coût grade ratio 3,75", proche(Force.coutGradeLancement(10) / Force.coutGradeLancement(9), 3.75, 1e-6))
	check("coût grade 25 erreur", echoue(Force.coutGradeLancement, 25))

	check("pièces bien", Force.piecesParLancer(500, 1, "bien", false) == 50)
	check("pièces perfect", Force.piecesParLancer(500, 1, "perfect", false) == 75)
	check("pièces pass", Force.piecesParLancer(500, 1, "bien", true) == 100)
	check("pièces grade 2", Force.piecesParLancer(500, 2, "bien", false) == 75)
	check("pièces force 0", Force.piecesParLancer(0, 1, "bien", false) == 0)
	check("pièces minimum 1", Force.piecesParLancer(1, 1, "rate", false) == 1)
	check("pièces qualité inconnue", echoue(Force.piecesParLancer, 500, 1, "x", false))
end

-- ===================== Renaissance =====================
do
	check("Config RENAISSANCE_MAX", Renaissance.Config.RENAISSANCE_MAX == 12)
	local base = { force = Zones.seuil(7), pieces = 10, palierEntrainement = 5, gradeLancement = 3, zoneMax = 6, zoneActive = 6, renaissances = 0, eclipse = 0 }
	local ok, raison = Renaissance.disponible(base)
	check("R1 disponible à S(7)", ok == true and raison == nil, raison)
	local juste = copie(base)
	juste.force = Zones.seuil(7) - 0.001
	ok, raison = Renaissance.disponible(juste)
	check("R1 force insuffisante", ok == false and raison == "force_insuffisante")
	local r1 = copie(base)
	r1.renaissances = 1
	r1.force = Zones.seuil(9)
	check("R2 disponible à S(9)", (Renaissance.disponible(r1)) == true)
	r1.force = Zones.seuil(9) - 1
	check("R2 indisponible sous S(9)", (Renaissance.disponible(r1)) == false)
	local r11 = copie(base)
	r11.renaissances = 11
	r11.force = Zones.seuil(29)
	check("R12 disponible à S(29)", (Renaissance.disponible(r11)) == true)
	local r12 = copie(base)
	r12.renaissances = 12
	r12.force = 1e30
	ok, raison = Renaissance.disponible(r12)
	check("R13 refusée", ok == false and raison == "renaissance_max")
	local c = { zones = { { id = 1, renaissance = 0 }, { id = 2, renaissance = 1 } } }
	local petit = copie(base)
	petit.force = 500
	check("disponible contenu custom", (Renaissance.disponible(petit, c)) == true)
	check("disponible état invalide", echoue(Renaissance.disponible, nil))

	local p = { force = 1e6, pieces = 5000, palierEntrainement = 10, gradeLancement = 5, zoneMax = 8, zoneActive = 8, renaissances = 1, eclipse = 2 }
	local avant = copie(p)
	local q = Renaissance.appliquer(p)
	check("appliquer remet force/pièces", q.force == 0 and q.pieces == 0)
	check("appliquer remet paliers", q.palierEntrainement == 1 and q.gradeLancement == 1)
	check("appliquer incrémente R", q.renaissances == 2)
	check("appliquer garde zoneMax/active/eclipse", q.zoneMax == 8 and q.zoneActive == 8 and q.eclipse == 2)
	check("appliquer n'altère pas l'entrée", egales(avant, p))
	check("appliquer nouvelle table", q ~= p)
	check("appliquer pur (même résultat)", egales(q, Renaissance.appliquer(p)))
	check("zone conservée après Renaissance", Zones.zoneOuverte(q.force, q.renaissances, q.zoneMax) == 8)
	check("appliquer au-delà de R12", echoue(Renaissance.appliquer, r12))
	check("Force/s après Renaissance (additif)", Force.forceParSeconde(q, 1, {}, false) == 2 * 2)

	check("multForce 0", Renaissance.multForce(0) == 1)
	check("multForce 1", Renaissance.multForce(1) == 1.5)
	check("multForce 2", Renaissance.multForce(2) == 2)
	check("multForce 12", Renaissance.multForce(12) == 7)
	check("multForce composé", proche(Renaissance.multForce(2, { RHO_MODE = "compose", RHO = 1.5 }), 2.25))
	check("multForce = Force.multRenaissance", Renaissance.multForce(5) == Force.multRenaissance(5))
	check("multForce négatif", echoue(Renaissance.multForce, -1))
	check("multForce non entier", echoue(Renaissance.multForce, 1.5))
	check("multForce > max", echoue(Renaissance.multForce, 13))

	check("bonusChance 0", Renaissance.bonusChance(0) == 1)
	check("bonusChance 5", proche(Renaissance.bonusChance(5), 1.5))
	check("bonusChance 10 plafond", proche(Renaissance.bonusChance(10), 2))
	check("bonusChance 12 plafond", Renaissance.bonusChance(12) == 2)

	check("emplacements R0", Renaissance.emplacementsCoups(0) == 3)
	check("emplacements R2", Renaissance.emplacementsCoups(2) == 3)
	check("emplacements R3", Renaissance.emplacementsCoups(3) == 4)
	check("emplacements R9", Renaissance.emplacementsCoups(9) == 4)
	check("emplacements R10", Renaissance.emplacementsCoups(10) == 5)
	check("emplacements R12", Renaissance.emplacementsCoups(12) == 5)
end

print(("Progression : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then
	error("tests en échec")
end
