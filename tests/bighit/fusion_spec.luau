local Fusion, Hatch, Events = LOADED.Fusion, LOADED.Hatch, LOADED.Events

local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

local function proche(a, b, tol) return math.abs(a - b) <= (tol or 1e-9) end
local function arrondi(x, d) local m = 10 ^ d return math.floor(x * m + 0.5) / m end

local function copie(v)
	if type(v) ~= "table" then return v end
	local t = {}
	for k, x in pairs(v) do t[copie(k)] = copie(x) end
	return t
end
local function egal(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	for k, x in pairs(a) do if not egal(x, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end
local function contient(v, s, vus)
	vus = vus or {}
	if type(v) == "string" then return string.find(v, s, 1, true) ~= nil end
	if type(v) ~= "table" or vus[v] then return false end
	vus[v] = true
	for k, x in pairs(v) do
		if contient(k, s, vus) or contient(x, s, vus) then return true end
	end
	return false
end
local function constant(x) return function() return x end end
local function suite(t) local i = 0 return function() i += 1 return t[i] or 0.5 end end

local function entrees(rang, opts)
	opts = opts or {}
	local t = {}
	for i = 1, 3 do
		t[i] = {
			id = (opts.prefixe or "k") .. i,
			rang = rang,
			etat = "attente",
			affinite = opts.aff and opts.aff[i] or nil,
			lie = opts.lie and opts.lie[i] or nil,
			contenu = { coup = "SECRET_" .. i, variante = "Arc-en-ciel", puissance = 100 },
		}
	end
	return t
end

-- ===== Barème =====
check("8 rangs Hatch", #Hatch.RANGS == 8 and Fusion.RANG_MAX == 8)
check("7 transitions", #Fusion.SUCCES == 7 and #Fusion.SAUT == 7 and #Fusion.PITIE == 7)
local attSucces = { 0.50, 0.40, 0.30, 0.22, 0.15, 0.10, 0.05 }
local attSaut = { 0.03, 0.02, 0.01, 0, 0, 0, 0 }
local attPitie = { 3, 4, 5, 7, 10, 15, 30 }
for r = 1, 7 do
	check("succès rang " .. r, Fusion.SUCCES[r] == attSucces[r])
	check("saut rang " .. r, Fusion.SAUT[r] == attSaut[r])
	check("pitié rang " .. r, Fusion.PITIE[r] == attPitie[r])
	check("p + saut <= 1 rang " .. r, Fusion.SUCCES[r] + Fusion.SAUT[r] <= 1)
end
check("plafond vers Mythique", Fusion.PLAFONDS[6].max == 5 and Fusion.PLAFONDS[6].periode == "jour")
check("plafond vers Céleste", Fusion.PLAFONDS[7].max == 1 and Fusion.PLAFONDS[7].periode == "jour")
check("plafond vers Divin", Fusion.PLAFONDS[8].max == 1 and Fusion.PLAFONDS[8].periode == "semaine")
check("pas de plafond sous Mythique", Fusion.PLAFONDS[2] == nil and Fusion.PLAFONDS[5] == nil)

-- ===== coutAttendu : vecteurs de la doc 2.3 (rangs communs) =====
local docE = { [1] = 1.75, [2] = 2.18, [3] = 2.77, [4] = 3.75, [5] = 5.35, [6] = 7.94 }
local docN = { [1] = 4.5, [2] = 5.4, [3] = 6.5, [4] = 8.5, [5] = 11.7, [6] = 16.9 }
for r = 1, 6 do
	local c = Fusion.coutAttendu(r)
	check("E doc rang " .. r, arrondi(c.tentatives, 2) == docE[r], c.tentatives)
	check("noyaux doc rang " .. r, arrondi(c.noyaux, 1) == docN[r], c.noyaux)
	check("noyaux = 2E+1 rang " .. r, proche(c.noyaux, 2 * c.tentatives + 1))
end
check("E exact C->PC", proche(Fusion.coutAttendu(1).tentatives, 1.75))
check("noyaux exact C->PC", proche(Fusion.coutAttendu(1).noyaux, 4.5))
check("E Céleste->Divin recalibré", proche(Fusion.coutAttendu(7).tentatives, (1 - 0.95 ^ 30) / 0.05, 1e-9))
check("avec saut moins cher", Fusion.coutAttendu(1).tentativesAvecSaut < Fusion.coutAttendu(1).tentatives)
check("sans saut identique", proche(Fusion.coutAttendu(5).tentativesAvecSaut, Fusion.coutAttendu(5).tentatives))
check("coutAttendu Divin refusé", not pcall(Fusion.coutAttendu, 8))
check("coutAttendu 0 refusé", not pcall(Fusion.coutAttendu, 0))
check("coutAttendu non entier refusé", not pcall(Fusion.coutAttendu, 2.5))
check("coutAttendu nil refusé", not pcall(Fusion.coutAttendu, nil))
check("coutAttendu idempotent", egal(Fusion.coutAttendu(3), Fusion.coutAttendu(3)))

-- Cohérence formule <-> mécanique : espérance exacte par énumération des pitiés via divulgation (succès + saut)
for r = 1, 7 do
	local e, survie = 0, 1
	for pit = 0, Fusion.PITIE[r] - 1 do
		local d = Fusion.divulgation(r, pit)
		e += survie
		survie *= d.echec / 100
	end
	check("énumération = formule avecSaut rang " .. r, proche(e, Fusion.coutAttendu(r).tentativesAvecSaut, 1e-6), e)
	check("survie nulle au seuil rang " .. r, survie == 0)
end

-- ===== divulgation =====
local d = Fusion.divulgation(1, 0)
check("div C succès", d.succes == 50 and d.saut == 3 and d.echec == 47)
check("div C somme", proche(d.succes + d.saut + d.echec, 100))
check("div C cible", d.cible == 2 and d.nomCible == "Peu commun" and d.cibleSaut == 3)
check("div C garanti dans 3", d.garantiDans == 3 and not d.garanti)
check("div avertissement", d.avertissement == "Le contenu scellé de ces Noyaux sera perdu")
local d1 = Fusion.divulgation(1, 1)
check("div pitié 1 non garanti", not d1.garanti and d1.garantiDans == 2)
local dg = Fusion.divulgation(1, 2)
check("div pitié 2 garanti", dg.garanti and dg.succes == 97 and dg.saut == 3 and dg.echec == 0 and dg.garantiDans == 1)
check("div pitié au-delà garanti", Fusion.divulgation(1, 50).garanti)
local d4 = Fusion.divulgation(4, 0)
check("div É", d4.succes == 22 and d4.saut == 0 and d4.echec == 78 and d4.cibleSaut == nil)
local d7 = Fusion.divulgation(7, 0)
check("div Céleste", d7.succes == 5 and d7.echec == 95 and d7.nomCible == "Divin")
check("div Céleste plafond", d7.plafond and d7.plafond.periode == "semaine" and d7.plafond.max == 1)
check("div Céleste garanti 29", Fusion.divulgation(7, 29).garanti and not Fusion.divulgation(7, 28).garanti)
check("div pas arrondie", d.arrondi == false and d.disclaimer == nil)
check("div idempotente", egal(Fusion.divulgation(2, 1), Fusion.divulgation(2, 1)))
for r = 1, 7 do
	for _, pit in ipairs({ 0, 1, 5, 40 }) do
		local x = Fusion.divulgation(r, pit)
		check(("div somme r%d p%d"):format(r, pit), proche(x.succes + x.saut + x.echec, 100, 1e-6))
	end
end
check("div pitié défaut 0", Fusion.divulgation(2).pitie == 0)
check("div Divin refusé", not pcall(Fusion.divulgation, 8, 0))
check("div pitié négative refusée", not pcall(Fusion.divulgation, 1, -1))
check("div pitié non entière refusée", not pcall(Fusion.divulgation, 1, 0.5))

-- ===== Validation des entrées =====
local function raison(etat, ns, rng, now, id)
	local ok, res, why = Fusion.fusionner(etat, ns, rng or constant(0.5), now or 1000, id or "n1")
	return ok, why, res
end
local ok, why = raison(nil, { entrees(1)[1], entrees(1)[2] })
check("2 entrées refusées", not ok and why == "nombre_entrees", why)
local quatre = entrees(1); quatre[4] = { id = "k4", rang = 1, etat = "attente" }
ok, why = raison(nil, quatre)
check("4 entrées refusées", not ok and why == "nombre_entrees", why)
ok, why = raison(nil, nil)
check("entrées nil refusées", not ok and why == "nombre_entrees", why)
local mix = entrees(1); mix[3].rang = 2
ok, why = raison(nil, mix)
check("rangs différents refusés", not ok and why == "rangs_differents", why)
local inc = entrees(2); inc[2].etat = "incubation"
ok, why = raison(nil, inc)
check("incubation refusée", not ok and why == "pas_en_attente", why)
local ouvert = entrees(2); ouvert[1].etat = "ouvert"
ok, why = raison(nil, ouvert)
check("coup ouvert refusé", not ok and why == "pas_en_attente", why)
local dbl = entrees(1); dbl[3].id = "k1"
ok, why = raison(nil, dbl)
check("doublon refusé", not ok and why == "doublon", why)
local sansId = entrees(1); sansId[2].id = nil
ok, why = raison(nil, sansId)
check("entrée sans id refusée", not ok and why == "entree_invalide", why)
ok, why = raison(nil, entrees(8))
check("Divin refusé", not ok and why == "rang_max", why)
ok, why = raison(nil, entrees(9))
check("rang 9 refusé", not ok and why == "rang_invalide", why)
ok, why = raison(nil, entrees(0))
check("rang 0 refusé", not ok and why == "rang_invalide", why)
-- appel direct (raison() remplace un rng nil par un rng constant) : fusionner renvoie (ok, resultat, raison)
local resNil
ok, resNil, why = Fusion.fusionner(nil, entrees(1), nil, 1000, "n1")
check("rng absent refusé", not ok and resNil == nil and why == "rng_invalide", why)
ok, resNil, why = Fusion.fusionner(nil, entrees(1), 0.5, 1000, "n1")
check("rng non fonction refusé", not ok and resNil == nil and why == "rng_invalide", why)
ok, why = raison(nil, entrees(1), nil, 0 / 0)
check("temps NaN refusé", not ok and why == "temps_invalide", why)
ok, why = raison(nil, entrees(1), nil, nil, "")
check("id vide refusé", not ok and why == "id_invalide", why)

-- Débit du Creuset
ok, why = raison({ derniereFusion = 1000 }, entrees(1), nil, 1002)
check("débit 2 s refusé", not ok and why == "debit", why)
ok = raison({ derniereFusion = 1000 }, entrees(1), nil, 1003)
check("débit 3 s accepté", ok)

-- Délai d'échange 72 h
local ech = entrees(2); ech[1].echangeLe = 1000000 - 3600
ok, why = raison(nil, ech, nil, 1000000)
check("échange récent refusé", not ok and why == "echange_recent", why)
ech[1].echangeLe = 1000000 - 72 * 3600
ok = raison(nil, ech, nil, 1000000)
check("échange 72 h accepté", ok)

-- ===== Issues =====
local okS, resS = Fusion.fusionner(nil, entrees(1), suite({ 0.01 }), 1000, "s1")
check("saut C -> Rare", okS and resS.issue == "saut" and resS.noyau.rang == 3 and resS.noyau.nom == "Rare")
local okU, resU = Fusion.fusionner(nil, entrees(1), suite({ 0.2 }), 1000, "u1")
check("succès C -> PC", okU and resU.issue == "succes" and resU.noyau.rang == 2)
check("succès pitié remise à 0", resU.etat.pitie[1] == 0)
local okE, resE = Fusion.fusionner(nil, entrees(1), suite({ 0.9 }), 1000, "e1")
check("échec rend 1 Noyau du même rang", okE and resE.issue == "echec" and resE.noyau.rang == 1)
check("échec pitié +1", resE.etat.pitie[1] == 1)
check("échec : 3 consommés", #resE.consommes == 3 and resE.consommes[1] == "k1" and resE.consommes[3] == "k3")
check("bornes : 0.03 = succès", select(2, Fusion.fusionner(nil, entrees(1), suite({ 0.03 }), 1000, "b1")).issue == "succes")
check("bornes : 0.53 = échec", select(2, Fusion.fusionner(nil, entrees(1), suite({ 0.53 }), 1000, "b2")).issue == "echec")
check("É : pas de saut possible", select(2, Fusion.fusionner(nil, entrees(4), suite({ 0.0 }), 1000, "b3")).issue == "succes")
check("résultat en attente, scellé", resU.noyau.etat == "attente" and resU.noyau.scelle == true and resU.noyau.source == "fusion")
check("résultat id", resU.noyau.id == "u1" and resU.noyau.creeLe == 1000)

-- Pitié : C (N = 3) : 2 échecs puis la 3e garantie même avec un tirage défavorable
local etat, rngMauvais = nil, constant(0.99)
local t, issues = 1000, {}
for i = 1, 3 do
	local okp, rp = Fusion.fusionner(etat, entrees(1), rngMauvais, t, "p" .. i)
	check("pitié C appel " .. i, okp)
	issues[i] = rp.issue
	etat = rp.etat
	t += 10
end
check("pitié C : échec, échec, succès garanti", issues[1] == "echec" and issues[2] == "echec" and issues[3] == "succes")
check("pitié C remise à 0", etat.pitie[1] == 0)

-- Pitié É (N = 7) : 6 échecs puis garanti ; pitié indépendante par rang
etat = { pitie = { [1] = 2 } }
for i = 1, 7 do
	local okp, rp = Fusion.fusionner(etat, entrees(4), rngMauvais, t, "q" .. i)
	check("pitié É appel " .. i, okp and rp.issue == (i < 7 and "echec" or "succes"), rp and rp.issue)
	check("garanti flag É " .. i, rp.garanti == (i == 7))
	etat = rp.etat
	t += 10
end
check("pitié É remise", etat.pitie[4] == 0)
check("pitié C intacte", etat.pitie[1] == 2)

-- ===== Plafonds =====
etat, t = nil, 20000 * 86400 + 100
for i = 1, 5 do
	local okc, rc = Fusion.fusionner(etat, entrees(5), rngMauvais, t, "m" .. i)
	check("vers Mythique tentative " .. i, okc)
	etat = rc.etat
	t += 10
end
ok, why = raison(etat, entrees(5), rngMauvais, t, "m6")
check("6e tentative vers Mythique refusée", not ok and why == "plafond", why)
ok = raison(etat, entrees(4), rngMauvais, t, "m6b")
check("rang É non plafonné", ok)
ok = raison(etat, entrees(5), rngMauvais, t + 86400, "m7")
check("vers Mythique le lendemain", ok)

etat, t = nil, 20000 * 86400 + 100
local okm, rm = Fusion.fusionner(etat, entrees(6), rngMauvais, t, "c1")
check("vers Céleste 1/jour", okm)
ok, why = raison(rm.etat, entrees(6), rngMauvais, t + 3600, "c2")
check("vers Céleste 2e refusée", not ok and why == "plafond", why)
ok = raison(rm.etat, entrees(6), rngMauvais, t + 86400, "c3")
check("vers Céleste lendemain", ok)

local semaine = 3000
t = (semaine * 7 - 3) * 86400 + 100 -- lundi 00:01:40 UTC
check("index semaine lundi", Fusion.indexPeriode("semaine", t) == semaine)
check("index semaine dimanche soir", Fusion.indexPeriode("semaine", t + 7 * 86400 - 200) == semaine)
local okd, rd = Fusion.fusionner(nil, entrees(7), rngMauvais, t, "d1")
check("vers Divin 1/semaine", okd)
ok, why = raison(rd.etat, entrees(7), rngMauvais, t + 6 * 86400, "d2")
check("vers Divin même semaine refusée", not ok and why == "plafond", why)
ok = raison(rd.etat, entrees(7), rngMauvais, t + 7 * 86400, "d3")
check("vers Divin semaine suivante", ok)

-- ===== Contenu détruit sans être révélé =====
local okX, resX = Fusion.fusionner(nil, entrees(3), Events.newRng(5), 1000, "x1")
check("fusion ok pour secret", okX)
check("contenu des entrées absent du résultat", not contient(resX, "SECRET_"))
check("consommés = identifiants seuls", type(resX.consommes[1]) == "string")
local okXe, resXe = Fusion.fusionner(nil, entrees(3), constant(0.99), 1000, "x2")
check("échec : contenu des entrées absent", okXe and resXe.issue == "echec" and not contient(resXe, "SECRET_"))

-- ===== Pureté, déterminisme, anti-rejeu =====
local ns = entrees(2, { aff = { "Feu", "Glace", "Feu" } })
local etat0 = { pitie = { [2] = 1 }, derniereFusion = 10 }
local snapN, snapE = copie(ns), copie(etat0)
local ok1, r1 = Fusion.fusionner(etat0, ns, Events.newRng(99), 5000, "z1")
local ok2, r2 = Fusion.fusionner(etat0, ns, Events.newRng(99), 5000, "z1")
check("entrées non modifiées", egal(ns, snapN))
check("état non modifié", egal(etat0, snapE))
check("déterministe à graine égale", ok1 and ok2 and egal(r1, r2))
check("nouvel état distinct", r1.etat ~= etat0)
ok, why = raison(r1.etat, entrees(2), nil, 6000, "z1")
check("rejeu du même id refusé", not ok and why == "deja_traite", why)
ok = raison(r1.etat, entrees(2), nil, 6000, "z2")
check("id suivant accepté", ok)

-- ===== Affinité et statut Lié =====
local okA, rA = Fusion.fusionner(nil, entrees(1, { aff = { "Feu", "Feu", "Feu" } }), Events.newRng(3), 1000, "a1")
check("affinité conservée si identiques", okA and rA.noyau.affinite == "Feu")
local okB, rB = Fusion.fusionner(nil, entrees(1, { aff = { "Feu", "Glace", "Ombre" } }), suite({ 0.2, 0.5 }), 1000, "a2")
check("affinité tirée parmi les entrées", okB and rB.noyau.affinite == "Glace", rB and rB.noyau.affinite)
local vuAff = {}
local rngA = Events.newRng(11)
for i = 1, 300 do
	local _, ra = Fusion.fusionner(nil, entrees(1, { aff = { "Feu", "Glace", "Glace" } }), rngA, 1000, "aa")
	vuAff[ra.noyau.affinite] = (vuAff[ra.noyau.affinite] or 0) + 1
end
check("affinités au prorata (Glace majoritaire)", (vuAff.Glace or 0) > (vuAff.Feu or 0) and (vuAff.Feu or 0) > 0)
check("aucune affinité étrangère", (vuAff.Feu or 0) + (vuAff.Glace or 0) == 300)
local _, rL = Fusion.fusionner(nil, entrees(2, { lie = { false, true, false } }), Events.newRng(4), 1000, "l1")
check("une entrée liée -> résultat lié", rL.noyau.lie == true)
local _, rNL = Fusion.fusionner(nil, entrees(2), Events.newRng(4), 1000, "l2")
check("aucune entrée liée -> non lié", rNL.noyau.lie == false)

-- ===== Statistiques seedées : probabilités, plancher de Puissance, variante =====
local rngS = Events.newRng(42)
local nb, cS, cJ, cE, sommeP, minP, maxP, cArc, c70 = 20000, 0, 0, 0, 0, 999, -1, 0, 0
local base = entrees(1)
for i = 1, nb do
	local okk, rr = Fusion.fusionner(nil, base, rngS, 1000, "st")
	if okk then
		if rr.issue == "succes" then cS += 1 elseif rr.issue == "saut" then cJ += 1 else cE += 1 end
		local pw = rr.noyau.contenu.puissance
		sommeP += pw
		minP = math.min(minP, pw)
		maxP = math.max(maxP, pw)
		if pw >= 70 and pw <= 79 then c70 += 1 end
		if rr.noyau.contenu.variante == "Arc-en-ciel" then cArc += 1 end
	end
end
check("toutes les fusions acceptées", cS + cJ + cE == nb)
check("fréquence succès ≈ 50 %", proche(cS / nb, 0.50, 0.015), cS / nb)
check("fréquence saut ≈ 3 %", proche(cJ / nb, 0.03, 0.006), cJ / nb)
check("fréquence échec ≈ 47 %", proche(cE / nb, 0.47, 0.015), cE / nb)
check("plancher Puissance 70", minP >= 70, minP)
check("Puissance max 100", maxP <= 100, maxP)
check("bande 70-79 peuplée", c70 / nb > 0.25 and c70 / nb < 0.40, c70 / nb)
check("moyenne Puissance ≈ 83,2", proche(sommeP / nb, 83.2, 1.0), sommeP / nb)
check("Arc-en-ciel ≈ 1 % (aucun bonus)", proche(cArc / nb, 0.01, 0.004), cArc / nb)

-- tirerPuissance direct : report du plancher
check("tirerPuissance report 50 -> 70", Fusion.tirerPuissance(suite({ 0.0, 0.0, 0.0 })) == 70)
check("tirerPuissance report haut -> 99", Fusion.tirerPuissance(suite({ 0.0, 0.0, 0.9999 })) == 99)
check("tirerPuissance 79 conservé", Fusion.tirerPuissance(suite({ 0.0, 0.9999 })) == 79)
check("tirerPuissance 100", Fusion.tirerPuissance(suite({ 0.9999, 0.0 })) == 100)

print(("Fusion : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
