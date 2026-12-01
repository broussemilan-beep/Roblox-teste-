local Butin, ButinMonstres, Contribution, Hatch, Events = LOADED.Butin, LOADED.ButinMonstres, LOADED.Contribution, LOADED.Hatch, LOADED.Events
local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

-- Outils
local function scripted(map, defaut)
	local calls = 0
	local f = function()
		calls += 1
		local v = map[calls]
		if v == nil then v = defaut or 0.5 end
		return v
	end
	return f, function() return calls end
end
local function deepEqual(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	for k, v in pairs(a) do if not deepEqual(v, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end
local function copie(t)
	if type(t) ~= "table" then return t end
	local o = {} for k, v in pairs(t) do o[k] = copie(v) end return o
end
local function filtre(gains, ty)
	local o = {} for _, g in ipairs(gains) do if g.type == ty then o[#o + 1] = g end end return o
end
local function row(tier, share)
	return { id = 1, rank = 1, tier = tier, draws = Butin.TIRAGES[tier], minQuality = Butin.GARANTIE[tier], cappedShare = share,
		coinsFactor = tier == "Passager" and 0.25 or 1 }
end
local C = ButinMonstres

-- 1) Données
check("8 monstres", #C.MONSTRES == 8, #C.MONSTRES)
local ids, rangsNoms = {}, {}
for _, r in ipairs(Hatch.RANGS) do rangsNoms[r.name] = true end
for i, m in ipairs(C.MONSTRES) do
	check("id unique " .. m.id, ids[m.id] == nil)
	ids[m.id] = true
	check("jetons bornés " .. m.id, m.jetons >= 40 and m.jetons <= 400, m.jetons)
	if i > 1 then check("barème croissant " .. m.id, m.jetons > C.MONSTRES[i - 1].jetons) end
	check("exclusif rang valide " .. m.id, rangsNoms[m.exclusif.rang] == true, m.exclusif.rang)
	check("exclusif taux ]0,1[ " .. m.id, m.exclusif.taux > 0 and m.exclusif.taux < 1)
	check("couronne jamais achetable " .. m.id, m.couronne.achatJetons == nil and m.couronne.prix == nil)
	check("taux couronne MVP >= Actif " .. m.id, m.couronne.tauxMVP >= m.couronne.tauxActif)
end
check("Gros-Sable 40", Butin.monstre(C, "gros_sable").jetons == 40)
check("Reine 400", Butin.monstre(C, "reine_selenite").jetons == 400)
check("taux Gros-Sable 0,5 %", Butin.monstre(C, "gros_sable").exclusif.taux == 0.005)
check("taux Titan 0,2 %", Butin.monstre(C, "titan_tonnerre").exclusif.taux == 0.002)
check("taux Nébulosac 0,05 %", Butin.monstre(C, "nebulosac").exclusif.taux == 0.0005)
check("couronne Titan 0,05/0,25 %", Butin.monstre(C, "titan_tonnerre").couronne.tauxActif == 0.0005 and Butin.monstre(C, "titan_tonnerre").couronne.tauxMVP == 0.0025)
local reine = Butin.monstre(C, "reine_selenite")
check("Reine stock 750", reine.couronne.stockMondial == 750)
check("Reine 4 % / 8 %", reine.couronne.tauxActif == 0.04 and reine.couronne.tauxMVP == 0.08)
check("Nébulosac non achetable", Butin.monstre(C, "nebulosac").achatJetons == nil)
check("monstre inconnu -> nil", Butin.monstre(C, "raid_lune") == nil)
local attendus = { 3, 5, 10, 15, 20, 30 }
for i, v in ipairs(attendus) do check("palier maîtrise " .. v, C.MAITRISE[i] and C.MAITRISE[i].victoires == v) end
check("maîtrise 6 paliers", #C.MAITRISE == 6)

-- 2) Correspondance des qualités
for cle, q in pairs(Butin.QUALITE_RANG) do check("qualité " .. cle, Hatch.RANGS[q.rang].name == q.nom) end
check("Rare -> 3", Butin.rangMin("Rare") == 3)
check("Epique -> 4", Butin.rangMin("Epique") == 4)
check("Legendaire -> 5", Butin.rangMin("Legendaire") == 5)
check("Legendaire Alpha -> 6", Butin.rangMin("Legendaire", true) == 6)
check("Epique Alpha inchangé", Butin.rangMin("Epique", true) == 4)
check("nil -> nil", Butin.rangMin(nil) == nil)
check("qualité inconnue -> erreur", not pcall(Butin.rangMin, "Ultra"))
check("accent refusé (Épique)", not pcall(Butin.rangMin, "Épique"))

-- 3) Tirages par palier
check("MVP 4", Butin.tirages("MVP") == 4)
check("Top3 3", Butin.tirages("Top3") == 3)
check("Fort 2", Butin.tirages("Fort") == 2)
check("Actif 1", Butin.tirages("Actif") == 1)
check("Passager 0", Butin.tirages("Passager") == 0)
check("alias mvp", Butin.tirages("mvp") == 4)
check("palier inconnu", not pcall(Butin.tirages, "Boss"))

-- 4) Jetons
local gs = Butin.monstre(C, "gros_sable")
check("jetons 40 × 1,75", math.abs(Butin.jetonsCombat(gs, 0.35, 5) - 70) < 1e-9)
check("jetons borne basse 0,5×", Butin.jetonsCombat(reine, 0.02, 10) == 200)
check("jetons borne haute 2×", Butin.jetonsCombat(gs, 0.5, 10) == 80)
check("jetons N=0 erreur", not pcall(Butin.jetonsCombat, gs, 0.3, 0))
check("jetons part > 1 erreur", not pcall(Butin.jetonsCombat, gs, 1.5, 3))
check("jetons part négative erreur", not pcall(Butin.jetonsCombat, gs, -0.1, 3))

-- 5) Vecteurs du tirage garanti (§5.2)
local dL = Butin.distributionGarantie(1, 5)
check("Légendaire+ : Légendaire 80,3 %", math.abs(dL[5] - 0.803) < 0.0005, dL[5])
check("Légendaire+ : Mythique 13,6 %", math.abs(dL[6] - 0.136) < 0.0005, dL[6])
check("Légendaire+ : Céleste 5,7 %", math.abs(dL[7] - 0.057) < 0.0005, dL[7])
check("Légendaire+ : Divin 1/272", math.abs(1 / dL[8] - 272) < 1, 1 / dL[8])
check("Légendaire+ : rien sous Légendaire", dL[1] == 0 and dL[4] == 0)
local s = 0 for _, x in ipairs(dL) do s += x end
check("Légendaire+ : somme 1", math.abs(s - 1) < 1e-12)
local dE = Butin.distributionGarantie(1, 4)
check("Épique+ : Divin 1/970", math.abs(1 / dE[8] - 970) < 1, 1 / dE[8])
local dM = Butin.distributionGarantie(1, 6)
check("Mythique+ : Divin 1/53", math.abs(1 / dM[8] - 53) < 1, 1 / dM[8])
check("Mythique+ : Divin 1,9 %", math.abs(dM[8] - 0.019) < 0.0005, dM[8])

-- 6) Tirage garanti : bornes de l'intervalle conditionnel
local function rangPour(u, minR)
	local f = scripted({ [1] = u })
	return Butin.tirageGaranti(f, 1, minR).rank
end
check("u=0 -> Légendaire", rangPour(0, 5) == 5)
check("u=0,80 -> Légendaire", rangPour(0.80, 5) == 5)
check("u=0,81 -> Mythique", rangPour(0.81, 5) == 6)
check("u=0,95 -> Céleste", rangPour(0.95, 5) == 7)
check("u=0,996 -> Céleste", rangPour(0.996, 5) == 7)
check("u=0,997 -> Divin", rangPour(0.997, 5) == 8)
check("u=0,999999 Mythique+ -> Divin", rangPour(0.999999, 6) == 8)
check("u=0 Rare+ -> Rare", rangPour(0, 3) == 3)
do
	local f, n = scripted({})
	Butin.tirageGaranti(f, 1, 5)
	check("tirage garanti : 4 appels rng", n() == 4, n())
	local a = Butin.tirageGaranti(Events.newRng(9), 3, nil)
	local b = Hatch.roll(Events.newRng(9), 3)
	check("sans garantie = Hatch.roll", deepEqual(a, b))
end

-- 7) Statistique seedée : jamais sous la garantie, proportion de Légendaire ~ 80,3 %
do
	local rng = Events.newRng(42)
	local sous, leg, N = 0, 0, 20000
	for _ = 1, N do
		local r = Butin.tirageGaranti(rng, 1, 5)
		if r.rank < 5 then sous += 1 end
		if r.rank == 5 then leg += 1 end
	end
	check("garantie jamais violée", sous == 0, sous)
	check("Légendaire ≈ 80,3 %", math.abs(leg / N - 0.803) < 0.02, leg / N)
end

-- 8) MVP complet (Gros-Sable, p̂ 0,35, N 5)
do
	local f, n = scripted({})
	local gains, etat = Butin.tirer(row("MVP", 0.35), "gros_sable", { n = 5 }, C, f)
	local j = filtre(gains, "jetons")
	check("MVP : 1 gain jetons", #j == 1)
	check("MVP : 70 + 60 = 130", j[1].montant == 130, j[1].montant)
	local ny = filtre(gains, "noyau")
	check("MVP : 4 Noyaux", #ny == 4)
	check("MVP : 1er garanti Légendaire+", ny[1].garanti and ny[1].rangMin == 5 and ny[1].resultat.rank >= 5)
	check("MVP : 1 seul garanti", not ny[2].garanti and not ny[3].garanti and not ny[4].garanti)
	check("MVP : 18 appels rng", n() == 18, n())
	check("MVP : pas d'exclusif à 0,5", #filtre(gains, "exclusif") == 0)
	check("MVP : pitié 0 -> 1", etat.pitie == 1)
	check("MVP : victoire comptée", etat.victoires == 1)
end

-- 9) Monstre Alpha
do
	local gains = Butin.tirer(row("MVP", 0.35), "gros_sable", { n = 5, alpha = true }, C, scripted({ [1] = 0 }))
	local ny = filtre(gains, "noyau")
	check("Alpha : Mythique+", ny[1].rangMin == 6 and ny[1].resultat.rank == 6)
	local g2 = Butin.tirer(row("Top3", 0.2), "gros_sable", { n = 5, alpha = true }, C, scripted({}))
	check("Alpha : Top3 reste Épique+", filtre(g2, "noyau")[1].rangMin == 4)
end

-- 10) Dernier coup
do
	local gains = Butin.tirer(row("MVP", 0.35), "gros_sable", { n = 5, dernierCoup = true, luck = 3 }, C, scripted({}))
	check("dernier coup : +50", filtre(gains, "jetons")[1].montant == 180, filtre(gains, "jetons")[1].montant)
	local ny = filtre(gains, "noyau")
	check("dernier coup : chance ×2 sur le 1er", ny[1].luck == 6 and ny[1].dernierCoup)
	check("dernier coup : autres inchangés", ny[2].luck == 3 and not ny[2].dernierCoup)
	local gc = Butin.tirer(row("Actif", 0.1), "gros_sable", { n = 5, dernierCoup = true, luck = 30 }, C, scripted({}))
	check("dernier coup : chance plafonnée", filtre(gc, "noyau")[1].luck == Hatch.LUCK_CAP)
	local gp = Butin.tirer(row("Passager", 0.02), "reine_selenite", { n = 10, dernierCoup = true }, C, scripted({}))
	check("dernier coup Passager ignoré", filtre(gp, "jetons")[1].montant == 50, filtre(gp, "jetons")[1].montant)
end

-- 11) Exclusif et pitié
check("chance exclusif MVP", math.abs(Butin.chanceExclusif(0.005, 4) - 0.019850499375) < 1e-9)
check("chance exclusif 0 tirage", Butin.chanceExclusif(0.005, 0) == 0)
do
	local gains, etat = Butin.tirer(row("MVP", 0.35), "gros_sable", { n = 5, pitie = 7 }, C, scripted({ [17] = 0.01 }))
	local ex = filtre(gains, "exclusif")
	check("exclusif obtenu au tirage", #ex == 1 and ex[1].coupId == "tempete_de_sable" and not ex[1].parPitie)
	check("exclusif : pitié remise à 0", etat.pitie == 0)
	local g2 = Butin.tirer(row("Actif", 0.1), "gros_sable", { n = 5, pitie = 7 }, C, scripted({ [5] = 0.01 }))
	check("Actif 0,01 > 0,5 % : pas d'exclusif", #filtre(g2, "exclusif") == 0)
	local g3, e3 = Butin.tirer(row("Actif", 0.1), "gros_sable", { n = 5, pitie = 24 }, C, scripted({}))
	local ex3 = filtre(g3, "exclusif")
	check("pitié 25 victoires", #ex3 == 1 and ex3[1].parPitie and e3.pitie == 0)
	local _, e4 = Butin.tirer(row("Actif", 0.1), "gros_sable", { n = 5, pitie = 10 }, C, scripted({}))
	check("pitié 10 -> 11", e4.pitie == 11)
end

-- 12) Passager
do
	local f, n = scripted({}, 0)
	local gains, etat = Butin.tirer(row("Passager", 0.02), "reine_selenite", { n = 10, pitie = 10, victoires = 2, stockCouronne = 100 }, C, f)
	check("Passager : 25 % de jetons", filtre(gains, "jetons")[1].montant == 50)
	check("Passager : aucun rng", n() == 0, n())
	check("Passager : pas de Noyau", #filtre(gains, "noyau") == 0)
	check("Passager : pas d'exclusif", #filtre(gains, "exclusif") == 0)
	check("Passager : pas de couronne", #filtre(gains, "couronne") == 0)
	check("Passager : pitié inchangée", etat.pitie == 10)
	check("Passager : pas de maîtrise", etat.victoires == 2 and #filtre(gains, "maitrise") == 0)
	check("Passager : 1 seul gain", #gains == 1)
end

-- 13) Couronnes
do
	local g1 = Butin.tirer(row("MVP", 0.35), "gros_sable", { n = 5 }, C, scripted({ [18] = 0.004 }))
	check("couronne MVP 0,5 %", #filtre(g1, "couronne") == 1 and filtre(g1, "couronne")[1].id == "couronne_de_sable")
	local g2 = Butin.tirer(row("Actif", 0.1), "gros_sable", { n = 5 }, C, scripted({ [6] = 0.004 }))
	check("couronne Actif 0,1 % : non", #filtre(g2, "couronne") == 0)
	local f3, n3 = scripted({ [6] = 0 })
	local g3, e3 = Butin.tirer(row("Actif", 0.1), "reine_selenite", { n = 5, stockCouronne = 0 }, C, f3)
	check("Reine stock 0 : pas de couronne", #filtre(g3, "couronne") == 0 and e3.stockConsomme == 0)
	check("Reine stock 0 : rng consommé quand même", n3() == 6)
	local g4, e4 = Butin.tirer(row("Actif", 0.1), "reine_selenite", { n = 5, stockCouronne = 5 }, C, scripted({ [6] = 0.03 }))
	local c4 = filtre(g4, "couronne")
	check("Reine stock 5 : couronne 4 %", #c4 == 1 and c4[1].stockLimite and e4.stockConsomme == 1)
	local g5 = Butin.tirer(row("Actif", 0.1), "reine_selenite", { n = 5 }, C, scripted({ [6] = 0 }))
	check("Reine stock inconnu : pas de couronne", #filtre(g5, "couronne") == 0)
	local g6 = Butin.tirer(row("Actif", 0.1), "reine_selenite", { n = 5, stockCouronne = 5 }, C, scripted({ [6] = 0.05 }))
	check("Reine Actif 0,05 > 4 % : non", #filtre(g6, "couronne") == 0)
	local g7 = Butin.tirer(row("MVP", 0.35), "reine_selenite", { n = 5, stockCouronne = 5 }, C, scripted({ [18] = 0.07 }))
	check("Reine MVP 8 %", #filtre(g7, "couronne") == 1)
end

-- 14) Maîtrise
do
	local g, e = Butin.tirer(row("Actif", 0.1), "medusac", { n = 5, victoires = 2 }, C, scripted({}))
	local m = filtre(g, "maitrise")
	check("maîtrise palier 3", #m == 1 and m[1].victoires == 3 and m[1].recompense.valeur == 100 and e.victoires == 3)
	check("total jetons inclut maîtrise", Butin.totalJetons(g) == filtre(g, "jetons")[1].montant + 100)
	local g2 = Butin.tirer(row("Actif", 0.1), "medusac", { n = 5, victoires = 3 }, C, scripted({}))
	check("maîtrise victoire 4 : rien", #filtre(g2, "maitrise") == 0)
	local g3 = Butin.tirer(row("Fort", 0.3), "medusac", { n = 5, victoires = 29 }, C, scripted({}))
	check("maîtrise palier 30", #filtre(g3, "maitrise") == 1 and filtre(g3, "maitrise")[1].recompense.type == "aura")
	for _, v in ipairs({ 5, 10, 15, 20 }) do
		local gv = Butin.tirer(row("Actif", 0.1), "medusac", { n = 5, victoires = v - 1 }, C, scripted({}))
		check("maîtrise palier " .. v, #filtre(gv, "maitrise") == 1)
	end
end

-- 15) Lien 24 h
do
	local g = Butin.tirer(row("MVP", 0.35), "gros_sable", { n = 5, maintenant = 1000 }, C, scripted({ [17] = 0, [18] = 0 }))
	check("Noyau lié 24 h", filtre(g, "noyau")[1].lieJusqua == 1000 + 86400)
	check("exclusif lié 24 h", filtre(g, "exclusif")[1].lieJusqua == 87400)
	check("couronne liée 24 h", filtre(g, "couronne")[1].lieJusqua == 87400)
end

-- 16) Déterminisme, idempotence, aucune mutation
do
	local r0 = row("MVP", 0.35)
	local ctx0 = { n = 6, luck = 2.5, pitie = 3, victoires = 4, maintenant = 50 }
	local avR, avCtx, avC = copie(r0), copie(ctx0), copie(C)
	local g1, e1 = Butin.tirer(r0, "sacraken", ctx0, C, Events.newRng(2024))
	local g2, e2 = Butin.tirer(r0, "sacraken", ctx0, C, Events.newRng(2024))
	check("même graine -> mêmes gains", deepEqual(g1, g2))
	check("même graine -> même état", deepEqual(e1, e2))
	check("ligne non modifiée", deepEqual(r0, avR))
	check("contexte non modifié", deepEqual(ctx0, avCtx))
	check("contenu non modifié", deepEqual(C, avC))
	local g3 = Butin.tirer(r0, Butin.monstre(C, "sacraken"), ctx0, C, Events.newRng(2024))
	check("monstre par entrée = par id", deepEqual(g1, g3))
	local g4 = Butin.tirer(r0, "sacraken", ctx0, C, Events.newRng(2025))
	check("autre graine -> autres Noyaux", not deepEqual(g1, g4))
end

-- 17) Erreurs
local ok = function(...) return pcall(Butin.tirer, ...) end
check("ligne nil", not ok(nil, "gros_sable", { n = 5 }, C, scripted({})))
check("palier inconnu", not ok({ tier = "Boss", cappedShare = 0.1 }, "gros_sable", { n = 5 }, C, scripted({})))
check("tirages incohérents", not ok({ tier = "MVP", draws = 2, cappedShare = 0.3 }, "gros_sable", { n = 5 }, C, scripted({})))
check("rng manquant", not ok(row("Actif", 0.1), "gros_sable", { n = 5 }, C, nil))
check("contenu manquant", not ok(row("Actif", 0.1), "gros_sable", { n = 5 }, nil, scripted({})))
check("monstre inconnu", not ok(row("Actif", 0.1), "raid_lune", { n = 5 }, C, scripted({})))
check("n = 0", not ok(row("Actif", 0.1), "gros_sable", { n = 0 }, C, scripted({})))
check("n absent", not ok(row("Actif", 0.1), "gros_sable", {}, C, scripted({})))
check("part absente", not ok({ tier = "Actif" }, "gros_sable", { n = 5 }, C, scripted({})))
check("qualité inconnue", not ok({ tier = "Fort", minQuality = "Ultra", cappedShare = 0.3 }, "gros_sable", { n = 5 }, C, scripted({})))
check("chance négative", not ok(row("Actif", 0.1), "gros_sable", { n = 5, luck = -1 }, C, scripted({})))

-- 18) Intégration avec Contribution.compute
do
	local S = function(z) return 1.1 ^ z end
	local players = {
		{ id = "a", damage = 5000, zone = 10, validHits = 30, presence = 1, quality = 10 },
		{ id = "b", damage = 3000, zone = 10, validHits = 25, presence = 1, quality = 8 },
		{ id = "c", damage = 2000, zone = 9, validHits = 20, presence = 0.9, quality = 6 },
		{ id = "d", damage = 1500, zone = 10, validHits = 12, presence = 0.8, quality = 4 },
		{ id = "e", damage = 800, zone = 5, validHits = 8, presence = 0.6, quality = 3 },
		{ id = "f", damage = 10, zone = 10, validHits = 2, presence = 0.2, quality = 0 },
	}
	local rows = Contribution.compute(players, 10, S, 10000)
	local rng = Events.newRng(77)
	local tousOk, sansExcl = true, true
	for _, r in ipairs(rows) do
		local g = Butin.tirer(r, "oni_tatami", { n = #rows }, C, rng)
		if #filtre(g, "noyau") ~= r.draws then tousOk = false end
		if r.tier == "Passager" and #filtre(g, "exclusif") > 0 then sansExcl = false end
		local ny = filtre(g, "noyau")
		if r.minQuality and not (ny[1].resultat.rank >= Butin.QUALITE_RANG[r.minQuality].rang) then tousOk = false end
	end
	check("intégration : tirages = palier et garanties respectées", tousOk)
	check("intégration : Passager sans exclusif", sansExcl)
	check("intégration : MVP en tête", rows[1].tier == "MVP")
	check("intégration : dernier Passager", rows[#rows].tier == "Passager")
end

-- 19) Exclusifs = coups réels du catalogue Coups (via la résolution du contenu)
do
	local Coups = LOADED.Coups
	check("Coups chargé", Coups ~= nil)
	if Coups ~= nil then
		check("catalogue Coups lisible", #Butin.entreesCoups(Coups) > 0)
		local avant = copie(C)
		local okR, res = pcall(Butin.resoudreContenu, C, Coups)
		check("résolution du contenu", okR, res)
		check("résolution sans mutation du contenu", deepEqual(C, avant))
		if okR then
			for _, m in ipairs(res.MONSTRES) do
				local orig = Butin.monstre(C, m.id)
				check("exclusif réel " .. m.id, Butin.estCoupReel(Coups, m.exclusif.id), tostring(m.exclusif.id))
				check("méthode connue " .. m.id, Butin.METHODES[m.exclusif.resolution] == true, m.exclusif.resolution)
				check("source conservée " .. m.id, m.exclusif.source.nom == orig.exclusif.nom and m.exclusif.source.id == orig.exclusif.id)
				check("taux inchangé " .. m.id, m.exclusif.taux == orig.exclusif.taux)
			end
			check("résolution idempotente", deepEqual(Butin.resoudreContenu(res, Coups), res))
			local g = Butin.tirer(row("MVP", 0.35), "gros_sable", { n = 5, pitie = 24 }, res, scripted({}))
			local ex = filtre(g, "exclusif")
			check("exclusif versé = coup réel", #ex == 1 and Butin.estCoupReel(Coups, ex[1].coupId), ex[1] and ex[1].coupId)
		end
	end
	-- Catalogues synthétiques : chaque méthode de résolution
	local mini = { MONSTRES = {
		{ id = "a", exclusif = { id = "tempete_de_sable", nom = "Tempête de Sable", rang = "Mythique", taux = 0.005 } },
		{ id = "b", exclusif = { id = "hado_gant_abyssal", nom = "Hado-Gant Abyssal", rang = "Mythique", taux = 0.005 } },
		{ id = "c", exclusif = { id = "masque_brise", nom = "Masque Brisé", rang = "Céleste", taux = 0.003 } },
		{ id = "d", exclusif = { id = "trou_noir", nom = "Trou Noir", rang = "Divin", taux = 0.0005 } },
	} }
	local cat1 = { VERSION = 1, COUPS = {
		{ id = "hado_gant", nom = "Hado-Gant", rarete = "Mythique" },
		{ id = "tempete", nom = "Tempête de Sable", rarete = "Mythique" },
		{ id = "celeste_x", nom = "Rayon", rarete = "Céleste" },
		{ id = "divin_x", nom = "Faisceau", rarete = "Divin" },
	} }
	local r1 = Butin.resoudreContenu(mini, cat1)
	check("résolution par nom", r1.MONSTRES[1].exclusif.id == "tempete" and r1.MONSTRES[1].exclusif.resolution == "nom")
	check("résolution par inclusion", r1.MONSTRES[2].exclusif.id == "hado_gant" and r1.MONSTRES[2].exclusif.resolution == "inclusion")
	check("résolution par rang (Céleste)", r1.MONSTRES[3].exclusif.id == "celeste_x" and r1.MONSTRES[3].exclusif.resolution == "rang")
	check("résolution par rang (Divin)", r1.MONSTRES[4].exclusif.id == "divin_x" and r1.MONSTRES[4].exclusif.resolution == "rang")
	local r2 = Butin.resoudreContenu({ MONSTRES = { mini.MONSTRES[1] } }, { TempeteDeSable = { degats = 10 } })
	check("résolution par id camelCase", r2.MONSTRES[1].exclusif.id == "TempeteDeSable" and r2.MONSTRES[1].exclusif.resolution == "id")
	local r3 = Butin.resoudreContenu({ MONSTRES = { mini.MONSTRES[3] } }, { { id = "seul", nom = "Coup Unique" } })
	check("résolution par défaut", r3.MONSTRES[1].exclusif.id == "seul" and r3.MONSTRES[1].exclusif.resolution == "defaut")
	local r4 = Butin.resoudreContenu({ MONSTRES = { mini.MONSTRES[3] } }, { { id = "n7", rank = 7 }, { id = "n6", rank = 6 } })
	check("résolution par rang numérique", r4.MONSTRES[1].exclusif.id == "n7")
	check("estCoupReel vrai", Butin.estCoupReel(cat1, "divin_x"))
	check("estCoupReel faux", not Butin.estCoupReel(cat1, "trou_noir"))
	check("contenu invalide -> erreur", not pcall(Butin.resoudreContenu, nil, cat1))
	check("normalisation des accents", Butin.normaliserNom("Tempête de Sable") == "tempetedesable")
	check("trouverCoup par nom", Butin.trouverCoup({ { id = "x1", nom = "Masque Brisé" } }, "absent", "masque brise") == "x1")
	check("trouverCoup par clé", Butin.trouverCoup({ trou_noir = {} }, "trou_noir", nil) == "trou_noir")
	check("trouverCoup absent", Butin.trouverCoup({ { id = "y" } }, "z", "Rien") == nil)
	check("résolution catalogue vide -> erreur", not pcall(Butin.resoudreContenu, C, {}))
end

-- 20) Total des jetons
check("totalJetons vide", Butin.totalJetons({}) == 0)
check("totalJetons simple", Butin.totalJetons({ { type = "jetons", montant = 12 }, { type = "noyau" } }) == 12)

print(("Butin : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
