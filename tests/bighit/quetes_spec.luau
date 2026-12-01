local Q, QD = LOADED.Quetes, LOADED.QuetesDonnees

local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

----------------------------------------------------------------------
-- Outils de test
----------------------------------------------------------------------

local function copie(v)
	if type(v) ~= "table" then
		return v
	end
	local r = {}
	for k, x in pairs(v) do
		r[k] = copie(x)
	end
	return r
end

local function egal(a, b)
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not egal(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function nCles(t)
	local n = 0
	for _ in pairs(t or {}) do
		n += 1
	end
	return n
end

local function contient(liste, x)
	for _, v in ipairs(liste or {}) do
		if v == x then
			return true
		end
	end
	return false
end

local function ids(quetes)
	local r = {}
	for _, q in ipairs(quetes) do
		table.insert(r, q.modele)
	end
	return r
end

local function inst(id, format)
	return Q.creerInstance(QD, id, format or "quotidien")
end

local function instFaite(id, format)
	local i = inst(id, format)
	i.progres = i.objectif
	i.terminee = true
	return i
end

local T0 = 1704067200 -- 2024-01-01 00:00 UTC (lundi)
local J0 = 19723
local JOUR = 86400
local SEMAINE = 7 * JOUR

----------------------------------------------------------------------
-- Données
----------------------------------------------------------------------

local ok, erreurs = Q.validerDonnees(QD)
check("données valides", ok, erreurs and erreurs[1])
check("20 modèles", #QD.modeles == 20)
check("7 jours de calendrier", #QD.calendrier == 7)
check("50 succès", #QD.succes == 50)
local badges = {}
for _, s in ipairs(QD.succes) do
	if s.badge then
		table.insert(badges, s.id)
	end
end
check("15 badges exacts", egal(badges, { 1, 7, 12, 17, 18, 19, 20, 21, 22, 26, 34, 35, 45, 49, 50 }), #badges)
check("modèle 18 social", QD.modeles[18].sociale == true)
check("Grande Semaine 5 jours", QD.regles.grandeSemaineJoursMin == 5)
check("§1.5 : 300 frappes en 150 s", QD.modeles[1].quotidien.objectif / QD.regles.frappesAutoParSeconde == 150)
check("hebdo ≈ 50 jetons", QD.recompenses.hebdoQuete.jetons * 3 == 51)
check("hebdo ≈ 10 essence", QD.recompenses.hebdoQuete.essence * 3 == 9)
local P = QD.recompenses.piecesMinParDifficulte
check("pièces 2/4/6", P.F == 2 and P.M == 4 and P.D == 6)

check("validerDonnees(nil)", Q.validerDonnees(nil) == false)
local d1 = copie(QD)
d1.succes[5].recompense = { chance = 1 }
check("succès avec Chance refusé", Q.validerDonnees(d1) == false)
local d2 = copie(QD)
d2.modeles[1].quotidien.evenement = "achat_robux"
check("quête achat Robux refusée", Q.validerDonnees(d2) == false)
local d3 = copie(QD)
d3.succes[10].badge = true
check("16 badges refusés", Q.validerDonnees(d3) == false)
local d4 = copie(QD)
d4.calendrier[8] = { jour = 8, recompense = { sablier = 1 } }
check("calendrier de 8 jours refusé", Q.validerDonnees(d4) == false)
local d5 = copie(QD)
d5.succes[32].recompense = { noyau_legendaire_plus = 1 }
check("succès Légendaire+ garanti refusé", Q.validerDonnees(d5) == false)

----------------------------------------------------------------------
-- Temps
----------------------------------------------------------------------

check("jourUTC", Q.jourUTC(T0) == J0)
check("reset quotidien à minuit", Q.secondesAvantResetQuotidien(T0) == JOUR)
check("reset quotidien 1 h après", Q.secondesAvantResetQuotidien(T0 + 3600) == 82800)
local VENDREDI15 = 1704466800 -- 2024-01-05 15:00 UTC
check("semaine au reset", Q.semaineIndex(VENDREDI15) == 2818, Q.semaineIndex(VENDREDI15))
check("semaine juste avant", Q.semaineIndex(VENDREDI15 - 1) == 2817)
check("reset hebdo pile", Q.secondesAvantResetHebdo(VENDREDI15) == SEMAINE)
check("reset hebdo dans 1 s", Q.secondesAvantResetHebdo(VENDREDI15 - 1) == 1)

----------------------------------------------------------------------
-- Graine et rng
----------------------------------------------------------------------

check("graine déterministe", Q.graine(J0, 42, 1) == Q.graine(J0, 42, 1))
check("graine dépend du joueur", Q.graine(J0, 42, 1) ~= Q.graine(J0, 43, 1))
check("graine dépend du jour", Q.graine(J0, 42, 1) ~= Q.graine(J0 + 1, 42, 1))
local r1, r2 = Q.creerRng(123), Q.creerRng(123)
local rngOk, rngMeme = true, true
for _ = 1, 1000 do
	local a, b = r1(), r2()
	if a ~= b then
		rngMeme = false
	end
	if not (a >= 0 and a < 1) then
		rngOk = false
	end
end
check("rng dans [0,1)", rngOk)
check("rng reproductible", rngMeme)

----------------------------------------------------------------------
-- Instances
----------------------------------------------------------------------

check("noyaux quotidien débit 10 -> 8", inst(12).objectif == 8)
check("noyaux quotidien débit 25 -> 20", Q.creerInstance(QD, 12, "quotidien", { debitNoyauxParHeure = 25 }).objectif == 20)
check("noyaux quotidien débit 0,5 -> 1", Q.creerInstance(QD, 12, "quotidien", { debitNoyauxParHeure = 0.5 }).objectif == 1)
check("noyaux hebdo débit 10 -> 120", inst(12, "hebdo").objectif == 120)
check("modèle inconnu", Q.creerInstance(QD, 99, "quotidien") == nil)
check("format inconnu", Q.creerInstance(QD, 1, "mensuel") == nil)
check("tirer format inconnu -> erreur", not pcall(Q.tirer, QD, "mensuel", J0, 1, {}))

----------------------------------------------------------------------
-- Tirage
----------------------------------------------------------------------

local function tirageValide(quetes)
	if #quetes ~= 3 then
		return false
	end
	if quetes[1].difficulte ~= "F" or quetes[2].difficulte ~= "M" or quetes[3].difficulte ~= "D" then
		return false
	end
	local g = {}
	for _, q in ipairs(quetes) do
		if g[q.groupe] then
			return false
		end
		g[q.groupe] = true
	end
	return true
end

local a1 = Q.tirer(QD, "quotidien", J0, 42, { session = 5 })
local a2 = Q.tirer(QD, "quotidien", J0, 42, { session = 5 })
check("tirage déterministe", egal(ids(a1), ids(a2)))
local differe = false
for j = 1, 50 do
	if not egal(ids(Q.tirer(QD, "quotidien", J0, j, { session = 5 })), ids(a1)) then
		differe = true
	end
end
check("tirage varie selon le joueur", differe)

-- Non-répétition sur 2 jours, groupes distincts.
local e = Q.nouvelEtat()
local prev = nil
local repet, invalides = 0, 0
for d = 0, 99 do
	e = Q.mettreAJour(QD, e, T0 + d * JOUR + 3600, 777, { session = 5 })
	if not tirageValide(e.quotidien.quetes) then
		invalides += 1
	end
	local cur = ids(e.quotidien.quetes)
	if prev then
		for _, id in ipairs(cur) do
			if contient(prev, id) then
				repet += 1
			end
		end
	end
	prev = cur
end
check("100 jours : tirages valides", invalides == 0, invalides)
check("100 jours : aucune répétition sur 2 jours", repet == 0, repet)

local eh = Q.nouvelEtat()
local prevH = nil
local repetH, invH = 0, 0
for w = 0, 29 do
	eh = Q.mettreAJour(QD, eh, T0 + w * SEMAINE, 777, { session = 5 })
	if not tirageValide(eh.hebdo.quetes) then
		invH += 1
	end
	local cur = ids(eh.hebdo.quetes)
	if prevH then
		for _, id in ipairs(cur) do
			if contient(prevH, id) then
				repetH += 1
			end
		end
	end
	prevH = cur
end
check("30 semaines : tirages valides", invH == 0, invH)
check("30 semaines : aucune répétition", repetH == 0, repetH)

-- Sessions 1 et 2 : pas de 9, 17, 19.
local interdits = 0
for _, session in ipairs({ 1, 2 }) do
	for d = 0, 59 do
		local qj = Q.tirer(QD, "quotidien", J0 + d, 5, { session = session })
		local qh = Q.tirer(QD, "hebdo", 2818 + d, 5, { session = session })
		for _, q in ipairs(qj) do
			if q.modele == 9 or q.modele == 19 then
				interdits += 1
			end
		end
		for _, q in ipairs(qh) do
			if q.modele == 9 or q.modele == 17 or q.modele == 19 then
				interdits += 1
			end
		end
		if qj[3].modele ~= 7 then
			interdits += 1
		end
	end
end
check("sessions 1-2 : aucune quête réservée", interdits == 0, interdits)
local autresD = 0
for d = 0, 99 do
	if Q.tirer(QD, "quotidien", J0 + d, 5, { session = 3 })[3].modele ~= 7 then
		autresD += 1
	end
end
check("session 3 : d'autres D apparaissent", autresD > 0)

-- Session 1 deux jours de suite : la D (7) se répète par repli.
local es = Q.mettreAJour(QD, Q.nouvelEtat(), T0, 9, { session = 1 })
es = Q.mettreAJour(QD, es, T0 + JOUR, 9, { session = 1 })
check("repli : D=7 en session 1", es.quotidien.quetes[3].modele == 7)

-- Priorité de la quête 11.
local prioOk, nonPrio11 = true, 0
for d = 0, 49 do
	local q = Q.tirer(QD, "quotidien", J0 + d, 31, { session = 5, zone = 2, zMaj = 10 })
	if q[2].modele ~= 11 or not tirageValide(q) then
		prioOk = false
	end
	if Q.tirer(QD, "quotidien", J0 + d, 31, { session = 5, zone = 7, zMaj = 10 })[2].modele ~= 11 then
		nonPrio11 += 1
	end
end
check("zone < zMaj-3 : quête 11 prioritaire", prioOk)
check("zone = zMaj-3 : pas de priorité", nonPrio11 > 0)

----------------------------------------------------------------------
-- mettreAJour : idempotence et non-mutation
----------------------------------------------------------------------

local base = Q.nouvelEtat()
local m1 = Q.mettreAJour(QD, base, T0 + 100, 42, { session = 5 })
check("état d'origine intact", base.quotidien == nil and base.hebdo == nil)
local m2 = Q.mettreAJour(QD, m1, T0 + 5000, 42, { session = 5 })
check("même jour : idempotent", egal(m1, m2))
local m3 = Q.mettreAJour(QD, m1, T0 - JOUR, 42, { session = 5 })
check("temps qui recule : rien ne change", egal(m1, m3))
local m4 = Q.mettreAJour(QD, m1, T0 + JOUR, 42, { session = 5 })
check("jour suivant : nouveau tirage", m4.quotidien.jour == J0 + 1 and egal(m4.quotidien.exclus, ids(m1.quotidien.quetes)))

----------------------------------------------------------------------
-- Progression
----------------------------------------------------------------------

local function etatQuotidien(quetes, hebdoQuetes, joursComplets)
	local et = Q.nouvelEtat()
	et.quotidien = { jour = J0, quetes = quetes, exclus = {}, relancesUtilisees = 0, nbRelances = 0, retirees = {}, bonusDonne = false }
	if hebdoQuetes then
		et.hebdo = { semaine = 2817, quetes = hebdoQuetes, exclus = {}, bonusDonne = false, joursComplets = joursComplets or {}, grandeSemaineDonnee = false }
	end
	return et
end

local p0 = etatQuotidien({ inst(1), inst(8), inst(7) }, { inst(4, "hebdo"), inst(3, "hebdo"), inst(9, "hebdo") })
local p1, r = Q.appliquerEvenement(QD, p0, { type = "frappe", quantite = 299, seq = 1 })
check("299 frappes : pas finie", p1.quotidien.quetes[1].progres == 299 and not p1.quotidien.quetes[1].terminee)
check("299 frappes : aucune récompense", nCles(r.recompense) == 0)
check("entrée non modifiée", p0.quotidien.quetes[1].progres == 0 and p0.dernierSeq == 0)
local p2
p2, r = Q.appliquerEvenement(QD, p1, { type = "frappe", quantite = 5, seq = 2 })
check("plafonné à 300", p2.quotidien.quetes[1].progres == 300 and p2.quotidien.quetes[1].terminee)
check("récompense F", egal(r.recompense, { noyau_zone = 1, xp_saison = 250, pieces_min = 2 }))
local p3
p3, r = Q.appliquerEvenement(QD, p2, { type = "monstre_actif", quantite = 3, seq = 3 })
check("récompense M", egal(r.recompense, { noyau_zone = 1, xp_saison = 250, pieces_min = 4 }))
local p4
p4, r = Q.appliquerEvenement(QD, p3, { type = "lancer", ratioRecord = 0.85, seq = 4 })
check("85 % du record : non compté", p4.quotidien.quetes[3].progres == 0 and nCles(r.recompense) == 0)
check("lancer compte pour l'hebdo 4", p4.hebdo.quetes[1].progres == 1)
local p5
p5, r = Q.appliquerEvenement(QD, p4, { type = "lancer", ratioRecord = 0.9, seq = 5 })
check("D + bonus des 3 quotidiennes", egal(r.recompense, { noyau_zone = 1, xp_saison = 250, pieces_min = 6, sablier = 1, eclats = 15 }))
check("jour complet noté", p5.hebdo.joursComplets[tostring(J0)] == true)
check("bonus donné", p5.quotidien.bonusDonne == true)
local p6
p6, r = Q.appliquerEvenement(QD, p5, { type = "lancer", ratioRecord = 0.95, seq = 5 })
check("seq rejoué : ignoré", r.ignore and r.raison == "deja_traite" and egal(p6, p5))
p6, r = Q.appliquerEvenement(QD, p5, { type = "lancer", ratioRecord = 0.95, seq = 4 })
check("seq ancien : ignoré", r.raison == "deja_traite")
p6, r = Q.appliquerEvenement(QD, p5, { type = "lancer", ratioRecord = 0.95, seq = 6 })
check("après bonus : pas de double récompense", nCles(r.recompense) == 0 and p6.hebdo.quetes[1].progres == 3)

local _, rInv = Q.appliquerEvenement(QD, p0, { quantite = 1 })
check("événement sans type", rInv.ignore and rInv.raison == "evenement_invalide")
_, rInv = Q.appliquerEvenement(QD, p0, { type = "frappe", quantite = -1 })
check("quantité négative", rInv.raison == "evenement_invalide")
_, rInv = Q.appliquerEvenement(QD, p0, { type = "frappe", quantite = 0 / 0 })
check("quantité NaN", rInv.raison == "evenement_invalide")
_, rInv = Q.appliquerEvenement(QD, p0, nil)
check("événement nil", rInv.raison == "evenement_invalide")

-- Mode max (série de Perfect, hebdo 15).
local x1 = Q.appliquerEvenement(QD, p0, { type = "serie_perfect", valeur = 10 })
check("max : 10", x1.hebdo.quetes[2].progres == 10)
local x2 = Q.appliquerEvenement(QD, x1, { type = "serie_perfect", valeur = 7 })
check("max : ne recule pas", x2.hebdo.quetes[2].progres == 10)
local x3, rx = Q.appliquerEvenement(QD, x2, { type = "serie_perfect", valeur = 20 })
check("max : terminée à 15", x3.hebdo.quetes[2].progres == 15 and x3.hebdo.quetes[2].terminee)
check("récompense hebdo", egal(rx.recompense, { xp_saison = 1500, jetons = 17, essence = 3 }))

-- Condition de bande.
local b0 = etatQuotidien({ inst(1), inst(5), inst(7) })
local b1 = Q.appliquerEvenement(QD, b0, { type = "lancer", bande = 4 })
check("bande 4 : non compté", b1.quotidien.quetes[2].progres == 0)
local b2 = Q.appliquerEvenement(QD, b1, { type = "lancer", bande = 5 })
check("bande 5 : compté", b2.quotidien.quetes[2].progres == 1 and b2.quotidien.quetes[3].progres == 0)

-- Grande Semaine + 3 hebdo + Relique.
local function etatFinal(nJours, tampons)
	local qq = inst(1)
	qq.progres = 299
	local hh = inst(1, "hebdo")
	hh.progres = 4999
	local jc = {}
	for i = 1, nJours do
		jc[tostring(J0 - i)] = true
	end
	local et = etatQuotidien({ qq, instFaite(8), instFaite(7) }, { hh, instFaite(3, "hebdo"), instFaite(9, "hebdo") }, jc)
	et.tamponsRelique = tampons
	return et
end
local g1, rg = Q.appliquerEvenement(QD, etatFinal(4, 3), { type = "frappe" })
check("grande semaine : récompense complète", egal(rg.recompense, {
	noyau_zone = 1, xp_saison = 1750, pieces_min = 2, sablier = 1, eclats = 15,
	jetons = 17, essence = 3, noyau_epique_plus = 1, tampon_relique = 2, relique = 1,
	objets = { "cadre:Assidu (semaine)" },
}))
check("grande semaine : stock de tampons 1", g1.tamponsRelique == 1)
check("grande semaine : 2 quêtes terminées", #rg.terminees == 2)
check("grande semaine : donnée", g1.hebdo.grandeSemaineDonnee == true)
local _, rg2 = Q.appliquerEvenement(QD, g1, { type = "frappe" })
check("grande semaine : pas deux fois", nCles(rg2.recompense) == 0)
local g3, rg3 = Q.appliquerEvenement(QD, etatFinal(3, 3), { type = "frappe" })
check("4 jours sur 7 : pas de Grande Semaine", rg3.recompense.objets == nil and rg3.recompense.tampon_relique == 1)
check("4 tampons -> 1 Relique", rg3.recompense.relique == 1 and g3.tamponsRelique == 0)

----------------------------------------------------------------------
-- Relance
----------------------------------------------------------------------

local rel0 = etatQuotidien({ inst(1), inst(8), inst(7) })
local rel1, errR = Q.relancer(QD, rel0, T0, 42, 1, { session = 5 })
check("relance gratuite", rel1 ~= nil and errR == nil, errR)
if rel1 then
	local nq = rel1.quotidien.quetes[1]
	check("relance : nouvelle F", nq.difficulte == "F" and nq.modele ~= 1)
	check("relance : groupes distincts", tirageValide(rel1.quotidien.quetes))
	check("relance : compteur 1", rel1.quotidien.relancesUtilisees == 1)
	check("relance : entrée intacte", rel0.quotidien.relancesUtilisees == 0 and rel0.quotidien.quetes[1].modele == 1)
	local relBis = Q.relancer(QD, rel0, T0, 42, 1, { session = 5 })
	check("relance déterministe", relBis.quotidien.quetes[1].modele == nq.modele)
	local _, e2 = Q.relancer(QD, rel1, T0, 42, 2, { session = 5 })
	check("2e relance refusée", e2 == "relance_epuisee")
end
local soc = etatQuotidien({ inst(1), inst(18), inst(7) })
soc.quotidien.relancesUtilisees = 1
local soc1, eS = Q.relancer(QD, soc, T0, 42, 2, { session = 5 })
check("sociale toujours relançable", soc1 ~= nil and eS == nil, eS)
if soc1 then
	check("sociale : compteur inchangé", soc1.quotidien.relancesUtilisees == 1)
	check("sociale : nouvelle M", soc1.quotidien.quetes[2].difficulte == "M" and soc1.quotidien.quetes[2].modele ~= 18)
end
local term = etatQuotidien({ instFaite(1), inst(8), inst(7) })
local _, eT = Q.relancer(QD, term, T0, 42, 1, { session = 5 })
check("quête terminée non relançable", eT == "quete_terminee")
local _, eI = Q.relancer(QD, rel0, T0, 42, 9, { session = 5 })
check("index invalide", eI == "index_invalide")
local _, eP = Q.relancer(QD, rel0, T0 + JOUR, 42, 1, { session = 5 })
check("état périmé", eP == "etat_perime")
local _, eA = Q.relancer(QD, rel0, T0, 42, 3, { session = 1 })
check("D en session 1 : aucune alternative", eA == "aucune_alternative")
local relD = Q.relancer(QD, rel0, T0, 42, 3, { session = 5 })
check("D en session 5 : boss (19)", relD and relD.quotidien.quetes[3].modele == 19)

----------------------------------------------------------------------
-- Série
----------------------------------------------------------------------

local function serieJours(s, de, a)
	local res
	for j = de, a do
		s, res = Q.validerJourSerie(QD, s, j, 10)
	end
	return s, res
end

local s0 = Q.nouvelleSerie()
local s1, rs = Q.validerJourSerie(QD, s0, 100, 4)
check("4 min : ne compte pas", not rs.compte and rs.raison == "pas_assez_actif")
s1, rs = Q.validerJourSerie(QD, s0, 100, 5)
check("5 min : jour 1", rs.compte and rs.jourRecompense == 1 and egal(rs.recompense, { pieces_min = 10 }))
check("série d'origine intacte", s0.longue == 0 and s0.dernierJour == nil)
local _, rsd = Q.validerJourSerie(QD, s1, 100, 30)
check("même jour : déjà compté", rsd.raison == "deja_compte" and not rsd.compte)
local _, rsp = Q.validerJourSerie(QD, s1, 99, 30)
check("jour passé", rsp.raison == "jour_passe")
local _, rsi = Q.validerJourSerie(QD, s1, "x", 30)
check("jour invalide", rsi.raison == "jour_invalide")
local s7, r7 = serieJours(s1, 101, 106)
check("jour 7 : Légendaire+ et XP", r7.jourRecompense == 7 and r7.recompense.noyau_legendaire_plus == 1 and r7.recompense.xp_saison == 500)
check("palier 7 : Régulier", contient(r7.recompense.objets, "titre:Régulier"))
check("série 7", s7.longue == 7 and s7.jourCalendrier == 1)
local _, r8 = Q.validerJourSerie(QD, s7, 107, 10)
check("boucle : retour au jour 1", r8.jourRecompense == 1)

-- Grâce de la première semaine.
local sg = serieJours(Q.nouvelleSerie(), 0, 2)
local sg2, rgr = Q.validerJourSerie(QD, sg, 4, 10)
check("grâce : pas de recul", rgr.grace and rgr.recul == 0 and rgr.jourRecompense == 4 and sg2.longue == 4)

-- Bouclier puis recul.
local sb = serieJours(Q.nouvelleSerie(), 0, 9)
check("10 jours : prochain = 4", sb.jourCalendrier == 4 and sb.longue == 10)
local sb2, rb = Q.validerJourSerie(QD, sb, 11, 10)
check("bouclier absorbe 1 jour", rb.bouclierUtilise and rb.recul == 0 and rb.jourRecompense == 4 and sb2.longue == 11 and sb2.jourBouclier == 10)
local sb3, rb3 = Q.validerJourSerie(QD, sb2, 13, 10)
check("sans bouclier : recul de 2", not rb3.bouclierUtilise and rb3.recul == 2 and rb3.jourRecompense == 3)
check("série longue remise à 1, record 11", sb3.longue == 1 and sb3.record == 11)
local sb4 = serieJours(sb3, 14, 17)
local _, rb5 = Q.validerJourSerie(QD, sb4, 19, 10)
check("bouclier rechargé après 7 jours", rb5.bouclierUtilise and rb5.recul == 0)
local _, rdd = Q.validerJourSerie(QD, serieJours(Q.nouvelleSerie(), 0, 9), 12, 10)
check("2 jours manqués : bouclier + recul", rdd.bouclierUtilise and rdd.recul == 2 and rdd.jourRecompense == 2)

-- Paliers une seule fois.
local s30 = Q.nouvelleSerie()
local objets30 = {}
for j = 0, 29 do
	local rr
	s30, rr = Q.validerJourSerie(QD, s30, j, 10)
	for _, o in ipairs(rr.recompense.objets or {}) do
		table.insert(objets30, o)
	end
end
check("30 jours : paliers 7, 14, 30", egal(objets30, { "titre:Régulier", "trainee:Flamme bleue", "gant:Calendrier", "badge:Série 30 jours" }))
local s30b = Q.validerJourSerie(QD, s30, 32, 10)
check("après coupure : longue 1", s30b.longue == 1)
local s30c, r30c = serieJours(s30b, 33, 38)
check("palier 7 non redonné", s30c.longue == 7 and r30c.recompense.objets == nil)
check("record 30 conservé", s30c.record == 30)

check("boost : le plus fort", Q.boostForceEffectif(2, 3) == 3 and Q.boostForceEffectif(2, nil) == 2 and Q.boostForceEffectif(2, 1.5) == 2)
check("pièces depuis minutes", Q.piecesDepuisMinutes(10, 37.5) == 375)
check("pièces : 0 et négatif", Q.piecesDepuisMinutes(0, 5) == 0 and Q.piecesDepuisMinutes(-1, 5) == 0)

----------------------------------------------------------------------
-- Succès
----------------------------------------------------------------------

local o1, rsu = Q.evaluerSucces(QD, {}, { frappes = 1000, lancers = 1 }, 500)
check("succès 1, 2, 9", egal(rsu.debloques, { 1, 2, 9 }))
check("succès : récompenses", egal(rsu.recompense, { objets = { "titre:Débutant" }, noyau_zone = 2 }))
check("succès : badge 1", egal(rsu.badges, { 1 }))
check("succès : date", o1[2].date == 500)
local o2, rsu2 = Q.evaluerSucces(QD, o1, { frappes = 1000, lancers = 1 }, 600)
check("succès idempotents", #rsu2.debloques == 0 and o2[2].date == 500)
local _, rsu3 = Q.evaluerSucces(QD, {}, { frappes = 999 }, 1)
check("999 frappes : seuil non atteint", egal(rsu3.debloques, { 1 }))
local _, rsu4 = Q.evaluerSucces(QD, {}, { frappes = 0 / 0 }, 1)
check("stat NaN ignorée", #rsu4.debloques == 0)
local _, rz = Q.evaluerSucces(QD, {}, { zone_max = 30 }, 1)
check("zone 30 : 7 succès", egal(rz.debloques, { 16, 17, 19, 20, 21, 22, 23 }))
check("zone 30 : 5 badges", egal(rz.badges, { 17, 19, 20, 21, 22 }))
local tout = {}
for _, s in ipairs(QD.succes) do
	tout[s.compteur] = 1e9
end
local _, rt = Q.evaluerSucces(QD, {}, tout, 1)
check("tout débloqué : 50", #rt.debloques == 50)
check("tout débloqué : 15 badges", #rt.badges == 15)
check("jamais de Chance", rt.recompense.chance == nil and rt.recompense.noyau_legendaire_plus == nil)
local _, rf = Q.evaluerSucces(QD, {}, { serie_longue_max = s30c.record }, 1)
check("série 30 -> Fidèle", contient(rf.debloques, 50))
check("progression 50 %", Q.progressionSucces(QD, 2, { frappes = 500 }) == 0.5)
check("progression plafonnée", Q.progressionSucces(QD, 2, { frappes = 5000 }) == 1)
check("progression id inconnu", Q.progressionSucces(QD, 999, {}) == nil)
check("pourcentage 1/3", math.abs(Q.pourcentageJoueurs(1, 3) - 33.3) < 1e-9)
check("pourcentage 2/3", math.abs(Q.pourcentageJoueurs(2, 3) - 66.7) < 1e-9)
check("pourcentage total nul", Q.pourcentageJoueurs(0, 0) == 0)

print(("Quetes : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
