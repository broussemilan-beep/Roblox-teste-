local Incubation, Hatch, Events, Coups = LOADED.Incubation, LOADED.Hatch, LOADED.Events, LOADED.Coups

local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

-- Outils
local function deepEqual(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	for k, v in pairs(a) do if not deepEqual(v, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end
local copie = Incubation.copie

-- rng déterministe cyclique + compteur d'appels
local function seq(vals)
	local i, appels = 0, 0
	local f = function()
		appels += 1
		i = i % #vals + 1
		return vals[i]
	end
	return f, function() return appels end
end
local function compte(rng)
	local appels = 0
	return function() appels += 1 return rng() end, function() return appels end
end

local function ctx(uuid, extra)
	local c = { zone = 1, banniere = "standard", L = 1, uuid = uuid, now = 0, source = "lancer" }
	for k, v in pairs(extra or {}) do c[k] = v end
	return c
end

-- Index factice : 1 zone, 8 coups « z1r<rang> »
local faux = {}
for r = 1, 8 do table.insert(faux, { id = "z1r" .. r, zone = 1, rang = r }) end
local idx = Incubation.indexerCoups(faux, 1)
check("index factice", idx ~= nil)

local ZEROS = { 0, 0, 0, 0 }
local DIVIN = { 0.9999, 0.995, 0.995, 0.5 }
local LEGENDAIRE = { 0.95, 0.9, 0.75, 0 }
local RARE = { 0.7, 0, 0, 0 }

---------------------------------------------------------------------------
-- 1. Durées (V3 §B.3)
---------------------------------------------------------------------------
local attendu = { commun = 10, peu_commun = 60, rare = 300, epique = 1200, legendaire = 3600, mythique = 10800, celeste = 21600, divin = 72000 }
for rang, s in pairs(attendu) do
	check("duree " .. rang, Incubation.duree(rang, false, false) == s, Incubation.duree(rang, false, false))
	check("duree pass " .. rang, Incubation.duree(rang, true, false) == s / 2)
end
check("pass commun 5 s", Incubation.duree("commun", true, false) == 5)
check("pass rare 2 min 30", Incubation.duree("rare", true, false) == 150)
check("pass + événement = plancher 25 %", Incubation.duree("divin", true, true) == 18000)
local cfgEvt = Incubation.config({ FACTEUR_EVENEMENT = 0.1 })
check("plancher 25 % appliqué", Incubation.duree("divin", true, true, cfgEvt) == 18000)
check("événement seul ×0,1 -> plancher", Incubation.duree("legendaire", false, true, cfgEvt) == 900)
check("plancher commun arrondi au-dessus", Incubation.duree("commun", true, true) == 3)
check("rang invalide", Incubation.duree("secret", false, false) == nil)
check("config non modifiée", Incubation.CONFIG.FACTEUR_EVENEMENT == 0.5)

---------------------------------------------------------------------------
-- 2. Prix (V3 §B.5)
---------------------------------------------------------------------------
local vecteurs = { { 0, 0 }, { -5, 0 }, { 1, 9 }, { 600, 9 }, { 601, 25 }, { 3600, 25 }, { 3601, 49 }, { 10800, 49 }, { 10801, 79 }, { 21600, 79 }, { 21601, 129 }, { 43200, 129 }, { 43201, 179 }, { 72000, 179 }, { 100000, 179 } }
for _, v in ipairs(vecteurs) do
	check("prix " .. v[1], Incubation.prixOuverture(v[1]) == v[2], Incubation.prixOuverture(v[1]))
end
check("prix NaN", Incubation.prixOuverture(0 / 0) == nil)
check("prix non nombre", Incubation.prixOuverture("x") == nil)
local monotone, prec = true, 0
for s = 0, 80000, 37 do
	local p = Incubation.prixOuverture(s)
	if p < prec then monotone = false end
	prec = p
end
check("prix croissant avec le temps restant (donc décroissant avec le temps)", monotone)

---------------------------------------------------------------------------
-- 3. Index des coups
---------------------------------------------------------------------------
local vrai, errV = Incubation.indexerCoups(Coups)
check("LOADED.Coups indexable", vrai ~= nil, errV)
check("240 coups", #Coups == 240, #Coups)
if vrai then
	local n = 0
	for z = 1, 30 do for r = 1, 8 do if vrai.coups[z][r] then n += 1 end end end
	check("30 × 8 entrées", n == 240, n)
end
local doublon = copie(faux); table.insert(doublon, { id = "autre", zone = 1, rang = 3 })
check("doublon (zone, rang)", select(2, Incubation.indexerCoups(doublon, 1)) == "COUP_DOUBLON")
local manquant = copie(faux); table.remove(manquant, 8)
check("coup manquant", select(2, Incubation.indexerCoups(manquant, 1)) == "COUP_MANQUANT")
local idDouble = copie(faux); idDouble[2].id = "z1r1"
check("id doublon", select(2, Incubation.indexerCoups(idDouble, 1)) == "ID_DOUBLON")
local mauvais = copie(faux); mauvais[1].rang = 9
check("rang hors bornes", select(2, Incubation.indexerCoups(mauvais, 1)) == "COUP_INVALIDE")
check("coups non table", select(2, Incubation.indexerCoups(nil, 1)) == "COUPS_INVALIDES")

---------------------------------------------------------------------------
-- 4. Tirage scellé
---------------------------------------------------------------------------
local r1, n1 = seq(ZEROS)
local nA, cA = Incubation.tirerNoyau(ctx("A"), idx, nil, r1)
check("commun", nA.rang == "commun" and nA.scelle.coupId == "z1r1")
check("variante normale", nA.scelle.variante == "normale")
check("puissance 50", nA.scelle.puissance == 50)
check("4 appels rng exactement", n1() == 4, n1())
check("noyau en attente", nA.incubateur == nil and nA.reductionS == 0 and nA.paye == false)
check("compteurs renvoyés", cA["standard:60"] == 1 and cA["standard:150"] == 1)

local r2 = seq(DIVIN)
local nD = Incubation.tirerNoyau(ctx("D"), idx, nil, r2)
check("divin arc-en-ciel 100", nD.rang == "divin" and nD.scelle.variante == "arc_en_ciel" and nD.scelle.puissance == 100 and nD.scelle.coupId == "z1r8")

local nL = Incubation.tirerNoyau(ctx("L"), idx, nil, (seq(LEGENDAIRE)))
check("légendaire argent 80", nL.rang == "legendaire" and nL.scelle.variante == "argent" and nL.scelle.puissance == 80)

-- Idempotence du tirage (même graine -> même résultat) et non-mutation des compteurs
local compteursIn = { ["standard:60"] = 5 }
local snap = copie(compteursIn)
local t1 = Incubation.tirerNoyau(ctx("X", { compteurs = compteursIn }), idx, nil, (seq(RARE)))
local t2 = Incubation.tirerNoyau(ctx("X", { compteurs = compteursIn }), idx, nil, (seq(RARE)))
check("tirage déterministe", deepEqual(t1, t2))
check("compteurs d'entrée intacts", deepEqual(compteursIn, snap))

-- Contexte invalide : aucun tirage
for nom, extra in pairs({ zone0 = { zone = 0 }, zone2 = { zone = 2 }, uuidVide = { uuid = "" }, source = { source = "triche" }, garantie = { garantieMin = "secret" }, nowNaN = { now = 0 / 0 } }) do
	local rc, nc = seq(ZEROS)
	local n, err = Incubation.tirerNoyau(ctx("Z", extra), idx, nil, rc)
	check("ctx invalide " .. nom, n == nil and err == "CTX_INVALIDE" and nc() == 0, err)
end
check("rng absent", select(2, Incubation.tirerNoyau(ctx("Z"), idx, nil, nil)) == "CTX_INVALIDE")

-- Garantie minimale : tirage conditionnel (un seul tirage)
local rg, ng = seq(ZEROS)
local nG = Incubation.tirerNoyau(ctx("G", { garantieMin = "epique" }), idx, nil, rg)
check("garantie épique au plus bas", nG.rang == "epique" and ng() == 4)
check("garantie haute conservée", Incubation.tirerNoyau(ctx("G2", { garantieMin = "epique" }), idx, nil, (seq(DIVIN))).rang == "divin")
local rngE = Events.newRng(1234)
local nEp, total, sousEpique = 0, 4000, 0
for i = 1, total do
	local n = Incubation.tirerNoyau(ctx("g" .. i, { garantieMin = "epique" }), idx, nil, rngE)
	if Incubation.rangIndex(n.rang) < 4 then sousEpique += 1 end
	if n.rang == "epique" then nEp += 1 end
end
local w = Hatch.weights(1)
local pEp = w[4] / (w[4] + w[5] + w[6] + w[7] + w[8])
check("aucun rang sous la garantie", sousEpique == 0, sousEpique)
check("distribution conditionnelle ≈ 72 %", math.abs(nEp / total - pEp) < 0.03, nEp / total)

---------------------------------------------------------------------------
-- 5. Pitié de serveur (ferme)
---------------------------------------------------------------------------
local cfgP = Incubation.config({ PITIE = { { rangMin = 4, seuil = 3 } } })
local c = {}
local tirs = {}
for i = 1, 4 do
	local n
	n, c = Incubation.tirerNoyau(ctx("p" .. i, { compteurs = c }), idx, cfgP, (seq(ZEROS)))
	tirs[i] = n
end
check("pitié 1 commun", tirs[1].rang == "commun")
check("pitié 2 commun", tirs[2].rang == "commun")
check("pitié 3 forcée épique", tirs[3].rang == "epique" and tirs[3].scelle.coupId == "z1r4")
check("pitié remise à zéro puis 1", tirs[4].rang == "commun" and c["standard:3"] == 1)
local _, cR = Incubation.tirerNoyau(ctx("pr", { compteurs = { ["standard:3"] = 1 } }), idx, cfgP, (seq(LEGENDAIRE)))
check("rang naturel >= minimum remet à zéro", cR["standard:3"] == 0)
local nB, cB = Incubation.tirerNoyau(ctx("pb", { banniere = "autre", compteurs = { ["standard:3"] = 2 } }), idx, cfgP, (seq(ZEROS)))
check("bannières séparées", nB.rang == "commun" and cB["autre:3"] == 1 and cB["standard:3"] == 2)

---------------------------------------------------------------------------
-- 6. Obtention et file d'attente
---------------------------------------------------------------------------
local e0 = Incubation.nouvelEtat()
check("3 incubateurs au départ", e0.incubateurs == 3)
local plein = e0
for i = 1, 60 do
	plein = Incubation.obtenir(plein, ctx("n" .. i), idx, (seq(ZEROS)))
end
check("60 noyaux", #plein.noyaux == 60)
check("état valide", Incubation.valider(plein))
local rc, nc = seq(ZEROS)
local ePlein, errPlein = Incubation.obtenir(plein, ctx("n61"), idx, rc)
check("inventaire plein", ePlein == nil and errPlein == "INVENTAIRE_PLEIN")
check("aucun tirage si plein", nc() == 0)

local e1, noy = Incubation.obtenir(e0, ctx("A"), idx, (seq(ZEROS)))
check("obtenir renvoie le noyau", noy.uuid == "A" and #e1.noyaux == 1)
check("état d'entrée intact", #e0.noyaux == 0)
local rd, nd = seq(ZEROS)
check("même uuid refusé", select(2, Incubation.obtenir(e1, ctx("A"), idx, rd)) == "DEJA_TIRE" and nd() == 0)
check("ctx non table", select(2, Incubation.obtenir(e0, nil, idx, rd)) == "CTX_INVALIDE")

-- État de travail : A commun, B légendaire, C divin, D rare
local e = e0
e = Incubation.obtenir(e, ctx("A"), idx, (seq(ZEROS)))
e = Incubation.obtenir(e, ctx("B"), idx, (seq(LEGENDAIRE)))
e = Incubation.obtenir(e, ctx("C"), idx, (seq(DIVIN)))
e = Incubation.obtenir(e, ctx("D"), idx, (seq(RARE)))
local placed, nbP = Incubation.placerAuto(e, 0)
check("3 placés", nbP == 3)
local function get(et, u) for _, n in ipairs(et.noyaux) do if n.uuid == u then return n end end end
check("A slot 1", get(placed, "A").incubateur == 1)
check("C slot 3", get(placed, "C").incubateur == 3)
check("D en attente", Incubation.etatNoyau(get(placed, "D"), 0) == "attente")
check("tempsRestant attente = nil", Incubation.tempsRestant(get(placed, "D"), 0) == nil)
check("A en incubation", Incubation.etatNoyau(get(placed, "A"), 0) == "incubation")
check("A restant 10", Incubation.tempsRestant(get(placed, "A"), 0) == 10)
check("A mûr à 10 s", Incubation.estMur(get(placed, "A"), 10) and Incubation.etatNoyau(get(placed, "A"), 10) == "pret")
check("horloge en retard", Incubation.tempsRestant(get(placed, "A"), -50) == 10)
check("hors ligne : divin mûr après 20 h", Incubation.estMur(get(placed, "C"), 72000))
check("état placé valide", Incubation.valider(placed))

-- Placement : erreurs
check("plus de place", select(2, Incubation.placer(placed, "D", 0)) == "AUCUN_INCUBATEUR_LIBRE")
check("déjà en incubation", select(2, Incubation.placer(placed, "A", 0)) == "DEJA_EN_INCUBATION")
check("introuvable", select(2, Incubation.placer(placed, "?", 0)) == "INTROUVABLE")
local eSlot1 = Incubation.placer(e, "A", 0, { incubateur = 1 })
check("placement explicite slot 1", eSlot1 ~= nil and get(eSlot1, "A").incubateur == 1)
check("slot occupé", select(2, Incubation.placer(eSlot1, "B", 0, { incubateur = 1 })) == "INCUBATEUR_OCCUPE")
check("slot 4 invalide avec 3 incubateurs", select(2, Incubation.placer(e, "A", 0, { incubateur = 4 })) == "INCUBATEUR_INVALIDE")
check("slot 1,5 invalide", select(2, Incubation.placer(e, "A", 0, { incubateur = 1.5 })) == "INCUBATEUR_INVALIDE")

-- Transitions
check("attente -> incubation", Incubation.transitionPermise("attente", "incubation"))
check("attente -> révélé sans paiement interdit", not Incubation.transitionPermise("attente", "revele", false))
check("attente -> révélé payé", Incubation.transitionPermise("attente", "revele", true))
check("incubation -> attente interdit", not Incubation.transitionPermise("incubation", "attente"))
check("prêt -> attente interdit", not Incubation.transitionPermise("pret", "attente"))
check("révélé terminal", not Incubation.transitionPermise("revele", "pret") and not Incubation.transitionPermise("revele", "attente", true))
check("état inconnu", not Incubation.transitionPermise("perdu", "revele", true))

---------------------------------------------------------------------------
-- 7. Accélération et plafond 60 %
---------------------------------------------------------------------------
local snapPlaced = copie(placed)
local acc, gain = Incubation.accelererLancer(placed, "perfect", 5)
check("perfect : A plafonné à 6, B et C −20", gain == 46, gain)
check("A réduit à 6", get(acc, "A").reductionS == 6)
check("B −20", get(acc, "B").reductionS == 20)
check("D en attente non réduit", get(acc, "D").reductionS == 0)
check("A mûr après réduction", Incubation.estMur(get(acc, "A"), 5))
check("entrée intacte après accélération", deepEqual(placed, snapPlaced))
local acc2, gain2 = Incubation.accelererLancer(acc, "critique", 5)
check("A mûr non réduit ; B et C −30", gain2 == 60 and get(acc2, "A").reductionS == 6)
check("raté = 0", select(2, Incubation.accelererLancer(placed, "rate", 0)) == 0)
-- Commun (10 s) : plafond 6 s ; légendaire et divin : 15 s chacun.
local gBien = select(2, Incubation.accelererLancer(placed, "bien", 0))
check("bien : A plafonné à 6 + 15 × 2", gBien == 36, gBien)
check("qualité inconnue", select(2, Incubation.accelererLancer(placed, "nul", 0)) == "QUALITE_INVALIDE")
local boss = Incubation.accelererBoss(placed, 0)
check("boss −3 min", get(boss, "B").reductionS == 180 and get(boss, "A").reductionS == 6)

local cRed = Incubation.reduire(get(placed, "C"), 1e9)
check("divin : plafond 43 200 s", cRed.reductionS == 43200)
check("divin : au moins 8 h réelles", Incubation.tempsRestant(cRed, 0) == 28800)
local ePass = Incubation.placer(e, "C", 0, { passIncub = true })
local cPass = Incubation.reduire(get(ePass, "C"), 1e9)
check("divin avec pass : au moins 4 h", Incubation.tempsRestant(cPass, 0) == 14400)
check("réduction négative ignorée", select(2, Incubation.reduire(get(placed, "B"), -100)) == 0)
check("réduction en attente ignorée", select(2, Incubation.reduire(get(placed, "D"), 100)) == 0)
check("état réduit valide", Incubation.valider(acc2))

-- Sablier
local sab, gS = Incubation.sablier(placed, "B", 0)
check("sablier légendaire plafonné à 2 160", gS == 2160)
check("sablier inutile refusé", select(2, Incubation.sablier(sab, "B", 0)) == "PLAFOND_ATTEINT")
check("sablier en attente", select(2, Incubation.sablier(placed, "D", 0)) == "PAS_EN_INCUBATION")
check("sablier sur mûr", select(2, Incubation.sablier(placed, "A", 100)) == "DEJA_MUR")
check("sablier introuvable", select(2, Incubation.sablier(placed, "?", 0)) == "INTROUVABLE")

---------------------------------------------------------------------------
-- 8. Ouverture immédiate (Robux)
---------------------------------------------------------------------------
check("prix légendaire à t=0 : 25", Incubation.prixNoyau(get(placed, "B"), 0) == 25)
check("prix légendaire à t=3001 : 9", Incubation.prixNoyau(get(placed, "B"), 3001) == 9)
check("prix légendaire mûr : 0", Incubation.prixNoyau(get(placed, "B"), 3600) == 0)
check("prix divin à t=100 : 179", Incubation.prixNoyau(get(placed, "C"), 100) == 179)
check("prix en attente = durée complète (rare 9)", Incubation.prixNoyau(get(placed, "D"), 0) == 9)
check("prix réduit par l'accélération", Incubation.prixNoyau(cRed, 0) == 129)

local snapO = copie(placed)
check("prix insuffisant", select(2, Incubation.ouvrirImmediat(placed, "C", 100, 129)) == "PRIX_INSUFFISANT")
check("sans paiement", select(2, Incubation.ouvrirImmediat(placed, "C", 100, nil)) == "PAS_MUR")
check("paiement non nombre", select(2, Incubation.ouvrirImmediat(placed, "C", 100, "179")) == "PRIX_INSUFFISANT")
check("aucune mutation sur refus", deepEqual(placed, snapO))
local eO, exC, prixC = Incubation.ouvrirImmediat(placed, "C", 100, 179)
check("ouvert", eO ~= nil and prixC == 179)
check("exemplaire payé", exC.paye == true)
check("contenu = scellé", exC.coupId == "z1r8" and exC.variante == "arc_en_ciel" and exC.puissance == 100 and exC.rang == "divin")
check("champs exemplaire", exC.uuid == "C" and exC.zoneOrigine == 1 and exC.source == "lancer" and exC.tier == 1 and exC.relances == 0 and exC.recuLe == 100 and exC.favori == false)
check("noyau retiré", get(eO, "C") == nil and #eO.noyaux == 3)
check("rejeu = INTROUVABLE (idempotence)", select(2, Incubation.ouvrirImmediat(eO, "C", 100, 179)) == "INTROUVABLE")
check("re-tirage du même uuid interdit", select(2, Incubation.obtenir(eO, ctx("C"), idx, (seq(ZEROS)))) == "DEJA_TIRE")
local eO2 = Incubation.placer(eO, "D", 100)
check("slot libéré réutilisé", get(eO2, "D").incubateur == 3)
local eAtt, exD, pD = Incubation.ouvrirImmediat(eO, "D", 100, 9)
check("ouverture d'un noyau en attente", eAtt ~= nil and exD.paye == true and pD == 9 and exD.rang == "rare")
local _, exA, pA = Incubation.ouvrirImmediat(placed, "A", 50, nil)
check("noyau mûr : gratuit, non payé", exA ~= nil and pA == 0 and exA.paye == false)
local _, _, pSur = Incubation.ouvrirImmediat(placed, "B", 3001, 25)
check("prix payé supérieur accepté (palier descendu)", pSur == 9)

-- Révélation pure
check("révéler non mûr", select(2, Incubation.reveler(get(placed, "B"), 0)) == "PAS_MUR")
check("révéler en attente", select(2, Incubation.reveler(get(placed, "D"), 0)) == "PAS_MUR")
local rv1 = Incubation.reveler(get(placed, "A"), 20)
local rv2 = Incubation.reveler(get(placed, "A"), 20)
check("révélation déterministe (aucun tirage)", deepEqual(rv1, rv2))
check("noyau corrompu", select(2, Incubation.reveler({ uuid = "x" }, 0)) == "NOYAU_CORROMPU")

---------------------------------------------------------------------------
-- 9. Ouverture par lot de 5
---------------------------------------------------------------------------
local eL = Incubation.definirIncubateurs(Incubation.nouvelEtat(), 5)
for i = 1, 6 do eL = Incubation.obtenir(eL, ctx("L" .. i), idx, (seq(ZEROS))) end
eL = Incubation.placerAuto(eL, 0)
local snapL = copie(eL)
local eL2, exs, pL = Incubation.revelerLot(eL, { "L1", "L2", "L3", "L4", "L5" }, 100)
check("lot de 5 mûrs", eL2 ~= nil and #exs == 5 and pL == 0)
check("ordre du lot", exs[1].uuid == "L1" and exs[5].uuid == "L5")
check("lot non payé", exs[3].paye == false)
check("reste L6", #eL2.noyaux == 1 and eL2.noyaux[1].uuid == "L6")
check("lot de 6 refusé", select(2, Incubation.revelerLot(eL, { "L1", "L2", "L3", "L4", "L5", "L6" }, 100)) == "LOT_INVALIDE")
check("lot vide refusé", select(2, Incubation.revelerLot(eL, {}, 100)) == "LOT_INVALIDE")
check("lot en double refusé", select(2, Incubation.revelerLot(eL, { "L1", "L1" }, 100)) == "LOT_INVALIDE")
check("lot avec inconnu", select(2, Incubation.revelerLot(eL, { "L1", "?" }, 100)) == "INTROUVABLE")
check("lot tout ou rien", select(2, Incubation.revelerLot(eL, { "L1", "L6" }, 100)) == "PAS_MUR")
check("lot refusé sans mutation", deepEqual(eL, snapL))
local eL3, exs3, pL3 = Incubation.ouvrirLot(eL, { "L1", "L6" }, 100, { prixPaye = 9 })
check("lot mixte payé", eL3 ~= nil and pL3 == 9 and exs3[1].paye == false and exs3[2].paye == true)
check("lot mixte : somme des prix", select(2, Incubation.ouvrirLot(eL, { "L6" }, 100, { prixPaye = 8 })) == "PRIX_INSUFFISANT")

---------------------------------------------------------------------------
-- 10. Vue client : jamais le contenu scellé
---------------------------------------------------------------------------
local function serialiser(t, acc)
	acc = acc or {}
	if type(t) == "table" then
		for k, v in pairs(t) do
			table.insert(acc, tostring(k))
			serialiser(v, acc)
		end
	else
		table.insert(acc, tostring(t))
	end
	return acc
end
local vue = Incubation.vueClient(placed, 0)
local texte = table.concat(serialiser(vue), "|")
local interdit = false
for _, cle in ipairs({ "scelle", "coupId", "variante", "puissance", "z1r1", "z1r4", "z1r5", "z1r8", "arc_en_ciel", "argent" }) do
	if string.find(texte, cle, 1, true) then interdit = true print("fuite : " .. cle) end
end
check("aucune fuite du scellé", not interdit)
check("vue : rang visible", vue.noyaux[3].rang == "divin")
check("vue : prix et restant", vue.noyaux[2].prix == 25 and vue.noyaux[2].tempsRestant == 3600)
check("vue : attente", vue.noyaux[4].etat == "attente" and vue.noyaux[4].tempsRestant == nil)
check("vue : état serveur intact", get(placed, "C").scelle.coupId == "z1r8")

---------------------------------------------------------------------------
-- 11. Séquence de révélation (V5 §3)
---------------------------------------------------------------------------
local sC = Incubation.sequenceRevelation({ rang = "commun", variante = "normale", puissance = 50 })
check("commun accéléré 1,5 s", sC.dureeS == 1.5 and sC.accelere and sC.lettresCachees == 0 and sC.bandeau == nil)
local sL = Incubation.sequenceRevelation({ rang = "legendaire", variante = "normale", puissance = 60 })
check("légendaire 6 s, 30 %", sL.dureeS == 6 and sL.lettresCachees == 0.3 and not sL.fondSombre)
local sM = Incubation.sequenceRevelation({ rang = "mythique", variante = "normale", puissance = 60 })
check("mythique 50 %, fond sombre", sM.lettresCachees == 0.5 and sM.fondSombre)
local sD = Incubation.sequenceRevelation(exC)
check("divin 9 s, 70 %", sD.dureeS == 9 and sD.lettresCachees == 0.7)
check("divin arc-en-ciel 100 : DIVINE LUCK", sD.baseN >= 1e6 and sD.bandeau == "DIVINE LUCK" and sD.portee == "tous", sD.baseN)
check("rang invalide", select(2, Incubation.sequenceRevelation({ rang = "x" })) == "RANG_INVALIDE")

---------------------------------------------------------------------------
-- 12. Incubateurs
---------------------------------------------------------------------------
check("base 3", Incubation.nombreIncubateurs(false, 0) == 3)
check("zone 5 : 4", Incubation.nombreIncubateurs(true, 0) == 4)
check("Renaissance 2 : 4", Incubation.nombreIncubateurs(false, 2) == 4)
check("les deux : 5", Incubation.nombreIncubateurs(true, 2) == 5)
check("maximum 5", Incubation.nombreIncubateurs(true, 10) == 5)
check("définir 6 refusé", select(2, Incubation.definirIncubateurs(e0, 6)) == "INCUBATEURS_INVALIDES")
check("réduction refusée", select(2, Incubation.definirIncubateurs(eL, 4)) == "REDUCTION_INTERDITE")
local corrompu = copie(placed); corrompu.noyaux[2].incubateur = 1
check("valider : slot doublon", select(2, Incubation.valider(corrompu)) == "INCUBATEUR_INVALIDE")
local corr2 = copie(placed); corr2.noyaux[2].reductionS = 99999
check("valider : réduction hors plafond", select(2, Incubation.valider(corr2)) == "REDUCTION_HORS_PLAFOND")
local corr3 = copie(placed); corr3.noyaux[2].uuid = "A"
check("valider : uuid doublon", select(2, Incubation.valider(corr3)) == "UUID_DOUBLON")

---------------------------------------------------------------------------
-- 13. Données réelles : le coup tiré est celui de la zone au rang tiré
---------------------------------------------------------------------------
if vrai then
	local parId = {}
	for _, cp in ipairs(Coups) do parId[cp.id] = cp end
	local rngR, nR = compte(Events.newRng(99))
	local ok, comptes = true, {}
	for i = 1, 3000 do
		local z = (i % 30) + 1
		local n = Incubation.tirerNoyau(ctx("r" .. i, { zone = z, L = (i % 7) + 1 }), vrai, nil, rngR)
		local cp = parId[n.scelle.coupId]
		if not cp or cp.zone ~= z or cp.rang ~= Incubation.rangIndex(n.rang) then ok = false end
		comptes[n.rang] = (comptes[n.rang] or 0) + 1
	end
	check("coup = (zone, rang) tiré", ok)
	check("4 tirages par noyau", nR() == 3000 * 4, nR())
	check("communs présents", (comptes.commun or 0) > 0)
end

print(("Incubation : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
