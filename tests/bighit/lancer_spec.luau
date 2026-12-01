local Hatch, Zones, Force, Chance, Lancer, Events = LOADED.Hatch, LOADED.Zones, LOADED.Force, LOADED.Chance, LOADED.Lancer, LOADED.Events
-- Ces vecteurs de test sont écrits pour la FORMULE 500×2,5^(z-2) ; la table calibrée (Zones.Config.SEUILS) est testée dans simu_spec.
do local Z = LOADED.Zones; Z.Config.SEUILS = Z.SEUILS_FORMULE; Z.SEUILS = Z.SEUILS_FORMULE end

local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

local function proche(a, b, eps)
	return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-9)
end
local function fini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end
local function copie(t)
	if type(t) ~= "table" then return t end
	local c = {}
	for k, v in pairs(t) do c[k] = copie(v) end
	return c
end
local function egal(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	for k, v in pairs(a) do if not egal(v, b[k]) then return false end end
	for k, v in pairs(b) do if not egal(v, a[k]) then return false end end
	return true
end
local function erreur(f) return not pcall(f) end

local function entree(sur)
	local e = { force = 1250, zone = 2, gradeLancement = 1, qualite = "bien", niveauCharge = 1,
		serie = 0, coupsEquipes = {}, boosts = {}, evenement = nil }
	for k, v in pairs(sur or {}) do e[k] = v end
	return e
end

---------------------------------------------------------------- Chance
do
	local L, d = Chance.calculer({ bande = 8, survol = 0, perfect = true, evenement = 2, boost = 2 })
	check("V5 §2.2 : bande 8 × Perfect × Événement × Boost = 38,4", proche(L, 38.4, 1e-9), L)
	check("détail bande 6,4", proche(d.bande, 6.4))
	check("détail perfect 1,5", proche(d.perfect, 1.5))
	check("détail non plafonné", d.plafonne == 0)
	check("délégation à Hatch", d.delegue == 1)
	check("égal à Hatch.luck", proche(L, Hatch.luck(8, 0, true, 2, 2)))

	local L2, d2 = Chance.calculer({ bande = 8, survol = 3, perfect = true, evenement = 2, boost = 2 })
	check("plafond 40", L2 == 40, L2)
	check("brut 75 avant plafond", proche(d2.brut, 75, 1e-9), d2.brut)
	check("drapeau plafonné", d2.plafonne == 1)

	local L5, d5 = Chance.calculer({ bande = 8, survol = 5 })
	local L3 = Chance.calculer({ bande = 8, survol = 3 })
	check("survol limité à 3", d5.survolZones == 3 and proche(L5, L3), d5.survolZones)
	check("survol 3 = 6,4 × 1,25^3", proche(L3, 12.5))

	local Lc = Chance.calculer({ bande = 1, survol = 0, qualite = "critique" })
	check("critique compte comme Perfect", proche(Lc, 1.5))
	local Lr = Chance.calculer({ bande = 1, survol = 0, qualite = "rate" })
	check("raté sans Perfect", proche(Lr, 1))

	check("bande 0 bornée à 1", proche(Chance.calculer({ bande = 0 }), 1))
	check("bande 9 bornée à 8", proche(Chance.calculer({ bande = 9 }), 6.4))
	check("bande NaN => 1", proche(Chance.calculer({ bande = 0 / 0 }), 1))
	check("multiplicateur invalide neutre", proche(Chance.calculer({ bande = 1, evenement = -3, boost = 0 / 0 }), 1))
	check("liste de boosts : max", proche(Chance.calculer({ bande = 1, boosts = { 2, 1.5 } }), 2))
	check("chance de zone (z3 = 1,21)", proche(Chance.calculer({ bande = 1, zone = 3 }), 1.21, 1e-9))
	check("bonus Renaissance", proche(Chance.calculer({ bande = 2, bonusRenaissance = 2 }), 2.6, 1e-9))

	local Lp, dp = Chance.calculer({ bande = 8, survol = 3, perfect = true, evenement = 2, boost = 2 }, { PLAFOND = 100 })
	check("config hors Hatch : calcul local", dp.delegue == 0 and proche(Lp, 75, 1e-9), Lp)

	check("erreur : facteurs absents", erreur(function() Chance.calculer(nil) end))
	check("erreur : zone invalide", erreur(function() Chance.calculer({ bande = 1, zone = 31 }) end))

	local f = { bande = 8, survol = 1, perfect = true, boosts = { 2 } }
	local avant = copie(f)
	local a1, da = Chance.calculer(f)
	local a2, db = Chance.calculer(f)
	check("Chance idempotente", a1 == a2 and egal(da, db))
	check("Chance ne modifie pas ses facteurs", egal(f, avant))

	local b, s = Chance.position(1, nil)
	check("position x=1 : bande 8, survol 1", b == 8 and s == 1)
	b, s = Chance.position(0.5, nil)
	check("position x=0,5 : bande 5", b == 5 and s == 0)
	b, s = Chance.position(10, 1)
	check("position bornée par les zones restantes", b == 8 and s == 1)
	b, s = Chance.position(-1, nil)
	check("position négative => bande 1", b == 1 and s == 0)
end

---------------------------------------------------------------- Jauge
do
	local m = Lancer.Config.JAUGE_DEMI_PERIODE_S
	check("phase 0", Lancer.phaseJauge(0) == 0)
	check("phase sommet", proche(Lancer.phaseJauge(m), 1))
	check("phase retour", proche(Lancer.phaseJauge(2 * m), 0, 1e-9))
	check("phase temps négatif", Lancer.phaseJauge(-1) == 0)
	check("phase NaN", Lancer.phaseJauge(0 / 0) == 0)
	check("écart au sommet", proche(Lancer.ecartPerfect(m), 0))
	check("écart près du 2e sommet", proche(Lancer.ecartPerfect(3 * m + 0.01), 0.01, 1e-9))
	check("écart invalide", Lancer.ecartPerfect(0 / 0) == math.huge)
	check("qualité critique", Lancer.qualite(0.01, 0) == "critique")
	check("qualité perfect", Lancer.qualite(0.03, 0) == "perfect")
	check("qualité bien", Lancer.qualite(0.1, 0) == "bien")
	check("qualité raté", Lancer.qualite(0.13, 0) == "rate")
	check("bonus élargit bien", Lancer.qualite(0.13, 0.02) == "bien")
	check("bonus n'élargit pas critique", Lancer.qualite(0.02, 0.03) == "perfect")
	check("bonus borné", Lancer.qualite(0.2, 10) == "rate")
	check("niveau charge 1 au départ", Lancer.niveauCharge(0) == 1)
	check("niveau charge 4 au sommet", Lancer.niveauCharge(m) == 4)
	local faux = { phaseJauge = function() return 0.42 end }
	check("délégation à un Perfect injecté", Lancer.phaseJauge(1, { Perfect = faux }) == 0.42)
end

---------------------------------------------------------------- Puissance et avancement
do
	check("puissance de base", proche(Lancer.puissance(entree()), 1250))
	check("puissance perfect ×1,5", proche(Lancer.puissance(entree({ qualite = "perfect" })), 1875))
	check("puissance niveau 4", proche(Lancer.puissance(entree({ niveauCharge = 4 })), 1250 * 1.35, 1e-9))
	check("coup de pouce", proche(Lancer.puissance(entree({ coupsEquipes = { { bonusDistance = 0.2 } } })), 1500, 1e-9))
	check("coup de pouce plafonné", proche(Lancer.puissance(entree({ coupsEquipes = { { bonusDistance = 1 } } })), 1875, 1e-9))
	check("multSac grade 3", proche(Lancer.multSac(3), 1.21, 1e-12))

	check("x = 1 à la porte de z+1", proche(Lancer.avancement(1250, 2), 1, 1e-12))
	check("x = 0 au seuil", proche(Lancer.avancement(500, 2), 0, 1e-12))
	check("zone 1 : plancher S(2)²/S(3) = 200", proche(Lancer.avancement(200, 1), 0, 1e-12))
	check("puissance nulle => x = 0", Lancer.avancement(0, 2) == 0)

	local prec = -1
	local croissant = true
	for _, f in ipairs({ 600, 1000, 2000, 5000, 20000 }) do
		local r = Lancer.resoudre(entree({ force = f }), nil, nil, Events.newRng(1))
		if not (r.avancement > prec) then croissant = false end
		prec = r.avancement
	end
	check("un lancer plus fort avance plus loin", croissant)
end

---------------------------------------------------------------- Résolution
do
	local r = Lancer.resoudre(entree(), nil, nil, Events.newRng(7))
	check("vecteur : bande 8", r.bande == 8, r.bande)
	check("vecteur : survol 1", r.survol == 1, r.survol)
	check("vecteur : chance 6,4 × 1,25 × 1,1 = 8,8", proche(r.chance, 8.8, 1e-9), r.chance)
	check("vecteur : pièces 125", r.pieces == 125, r.pieces)
	check("noyau de la zone de départ", r.noyau == true and r.zoneNoyau == 2)
	check("rebonds bornés", r.rebonds >= 1 and r.rebonds <= 3)
	check("graine entière", r.graineVisuelle == math.floor(r.graineVisuelle) and r.graineVisuelle >= 0)

	local rp = Lancer.resoudre(entree({ qualite = "perfect" }), nil, nil, Events.newRng(7))
	check("perfect : chance 13,2", proche(rp.chance, 13.2, 1e-9), rp.chance)

	local rt = Lancer.resoudre(entree({ qualite = "perfect", evenement = "trefle", boosts = { 2, 1.5 } }), nil, nil, Events.newRng(7))
	check("trèfle + boost : plafond 40", rt.chance == 40, rt.chance)
	local rc = Lancer.resoudre(entree({ evenement = "trefle" }), { evenements = { trefle = 3 } }, nil, Events.newRng(7))
	check("événement lu dans le contenu", proche(rc.chance, 26.4, 1e-9), rc.chance)
	local ri = Lancer.resoudre(entree({ evenement = "inconnu" }), nil, nil, Events.newRng(7))
	check("événement inconnu neutre", proche(ri.chance, 8.8, 1e-9))

	local rmax = Lancer.resoudre(entree({ force = 1e12, zone = 1 }), nil, nil, Events.newRng(3))
	check("survol limité à 3 (lancer)", rmax.survol == 3, rmax.survol)
	local r29 = Lancer.resoudre(entree({ force = 1e30, zone = 29 }), nil, nil, Events.newRng(3))
	check("zone 29 : survol au plus 1", r29.survol == 1, r29.survol)
	local r30 = Lancer.resoudre(entree({ force = 1e30, zone = 30 }), nil, nil, Events.newRng(3))
	check("zone 30 : aucun survol", r30.survol == 0 and r30.bande == 8)

	-- Force nulle
	for _, f in ipairs({ 0, -5, 0 / 0, math.huge }) do
		local r0 = Lancer.resoudre(entree({ force = f, zone = 1 }), nil, nil, Events.newRng(5))
		check("force " .. tostring(f) .. " : rien ne casse",
			r0.puissance == 0 and r0.avancement == 0 and r0.bande == 1 and r0.survol == 0
				and r0.pieces == 0 and r0.noyau == false and r0.rebonds == 0 and fini(r0.chance))
		local d0 = Lancer.dureeVol(r0)
		local x0, y0 = Lancer.trajectoire(r0, 1)
		check("force nulle : visuel fini", d0 == 2.5 and fini(x0) and fini(y0))
	end

	-- Déterminisme et idempotence
	local e = entree({ qualite = "critique", boosts = { 2 }, coupsEquipes = { { bonusDistance = 0.1 } } })
	local avant = copie(e)
	local a = Lancer.resoudre(e, nil, nil, Events.newRng(123))
	local b = Lancer.resoudre(e, nil, nil, Events.newRng(123))
	check("déterministe avec le même rng", egal(a, b))
	check("entrée non modifiée", egal(e, avant))
	check("résultat = nouvelle table", a ~= b)

	-- Erreurs
	check("erreur : entrée absente", erreur(function() Lancer.resoudre(nil, nil, nil, Events.newRng(1)) end))
	check("erreur : rng absent", erreur(function() Lancer.resoudre(entree(), nil, nil, nil) end))
	check("erreur : zone 0", erreur(function() Lancer.resoudre(entree({ zone = 0 }), nil, nil, Events.newRng(1)) end))
	check("erreur : zone 31", erreur(function() Lancer.resoudre(entree({ zone = 31 }), nil, nil, Events.newRng(1)) end))
	check("erreur : qualité inconnue", erreur(function() Lancer.resoudre(entree({ qualite = "super" }), nil, nil, Events.newRng(1)) end))
	check("erreur : grade non entier", erreur(function() Lancer.resoudre(entree({ gradeLancement = 1.5 }), nil, nil, Events.newRng(1)) end))
end

---------------------------------------------------------------- Visuel
do
	local r = Lancer.resoudre(entree({ force = 3000 }), nil, nil, Events.newRng(9))
	local d = Lancer.dureeVol(r)
	check("durée dans [2,5 ; 6]", d >= 2.5 and d <= 6, d)
	check("durée max 6", Lancer.dureeVol({ avancement = 100 }) == 6)
	local x0, y0 = Lancer.trajectoire(r, 0)
	check("départ (0,0)", x0 == 0 and y0 == 0)
	local xf, yf = Lancer.trajectoire(r, d)
	check("arrivée au sol", proche(yf, 0, 1e-9) and xf > 0)
	local ok, prec = true, -1
	for i = 0, 60 do
		local x, y = Lancer.trajectoire(r, d * i / 60)
		if not (fini(x) and fini(y) and y >= -1e-9 and x >= prec - 1e-9) then ok = false end
		prec = x
	end
	check("trajectoire finie, au-dessus du sol, x croissant", ok)
	local xa, ya = Lancer.trajectoire(r, -5)
	local xb, yb = Lancer.trajectoire(r, 99)
	check("temps hors bornes clampé", xa == 0 and ya == 0 and proche(xb, xf) and proche(yb, yf))
end

---------------------------------------------------------------- Sac Roi
do
	check("score raté nul", Lancer.scoreNormalise("rate", 0, 0, false) == 0)
	check("score maximal = 1", proche(Lancer.scoreNormalise("critique", 10, 25, true), 1))
	check("score borné", Lancer.scoreNormalise("critique", 999, 999, true) <= 1)
	check("perfect > bien", Lancer.scoreNormalise("perfect", 0, 0, false) > Lancer.scoreNormalise("bien", 0, 0, false))
	check("la série augmente le score", Lancer.scoreNormalise("bien", 5, 0, false) > Lancer.scoreNormalise("bien", 0, 0, false))
	check("la cible augmente le score", Lancer.scoreNormalise("bien", 0, 0, true) > Lancer.scoreNormalise("bien", 0, 0, false))
	check("erreur : qualité inconnue", erreur(function() Lancer.scoreNormalise("x", 0, 0, false) end))
end

print(("Lancer : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
