local Perfect, AntiTriche = LOADED.Perfect, LOADED.AntiTriche

local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

local function proche(a, b, eps)
	return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-9)
end

local function contient(liste, v)
	for _, x in ipairs(liste) do
		if x == v then
			return true
		end
	end
	return false
end

-- Générateur seedé local (Park-Miller), pour ne dépendre d'aucun aléa externe.
local function nouveauLcg(graine)
	local s = graine % 2147483647
	if s <= 0 then
		s += 2147483646
	end
	return function()
		s = (s * 48271) % 2147483647
		return s / 2147483647
	end
end
local function gauss(rng)
	local somme = 0
	for _ = 1, 12 do
		somme += rng()
	end
	return somme - 6
end

local NAN = 0 / 0

-- ===================== phaseJauge =====================
check("phase t=0", Perfect.phaseJauge(0) == 0)
check("phase t<0", Perfect.phaseJauge(-1) == 0)
check("phase NaN", Perfect.phaseJauge(NAN) == 0)
check("phase inf", Perfect.phaseJauge(math.huge) == 0)
check("phase 0,3 s = 25 %", proche(Perfect.phaseJauge(0.3), 0.25))
check("phase 0,6 s = 50 %", proche(Perfect.phaseJauge(0.6), 0.5))
check("phase 1,2 s = sommet", proche(Perfect.phaseJauge(1.2), 1))
check("phase 1,8 s redescend", proche(Perfect.phaseJauge(1.8), 0.5))
check("phase 2,4 s retour à 0", proche(Perfect.phaseJauge(2.4), 0, 1e-9))
check("phase 3,6 s 2e sommet", proche(Perfect.phaseJauge(3.6), 1, 1e-9))
check("phase aiguille ×0,6 (montée 2 s)", proche(Perfect.phaseJauge(1.0, { dureeMonteeS = 2.0 }), 0.5))
check("phase cfg invalide -> erreur", not pcall(Perfect.phaseJauge, 1, { dureeMonteeS = 0 }))
do
	local ok = true
	for i = 0, 500 do
		local p = Perfect.phaseJauge(i * 0.0137)
		if p < 0 or p > 1 then
			ok = false
		end
	end
	check("phase toujours dans [0,1]", ok)
end

-- ===================== ecart =====================
check("écart au sommet = 0", proche(Perfect.ecart(1.2), 0))
check("écart 50 ms après", proche(Perfect.ecart(1.25), 0.05))
check("écart 50 ms avant", proche(Perfect.ecart(1.15), 0.05))
check("écart 2e sommet", proche(Perfect.ecart(3.6), 0, 1e-9))
check("écart au départ = 1,2", proche(Perfect.ecart(0), 1.2))
check("écart avant le départ (pas de cible fantôme)", proche(Perfect.ecart(-0.05), 1.25))
check("écart creux entre sommets", proche(Perfect.ecart(2.4), 1.2))
check("écart NaN -> huge", Perfect.ecart(NAN) == math.huge)
check("écart cohérent avec la phase", proche(Perfect.phaseJauge(1.21), 1 - 0.01 / 1.2, 1e-9))

-- ===================== qualite =====================
check("qualité 0 critique", Perfect.qualite(0, 0) == "critique")
check("qualité 12 ms critique (borne incluse)", Perfect.qualite(0.012, 0) == "critique")
check("qualité 12,1 ms perfect", Perfect.qualite(0.0121, 0) == "perfect")
check("qualité 45 ms perfect (borne incluse)", Perfect.qualite(0.045, 0) == "perfect")
check("qualité 45,1 ms bien", Perfect.qualite(0.0451, 0) == "bien")
check("qualité 120 ms bien (borne incluse)", Perfect.qualite(0.120, 0) == "bien")
check("qualité 120,1 ms raté", Perfect.qualite(0.1201, 0) == "rate")
check("qualité écart négatif -> valeur absolue", Perfect.qualite(-0.01, 0) == "critique")
check("qualité NaN raté", Perfect.qualite(NAN, 0) == "rate")
check("qualité huge raté", Perfect.qualite(math.huge, 0) == "rate")
check("qualité bonus nil", Perfect.qualite(0.03, nil) == "perfect")
check("bonus 10 ms : 50 ms perfect", Perfect.qualite(0.050, 0.010) == "perfect")
check("bonus 10 ms : 125 ms bien", Perfect.qualite(0.125, 0.010) == "bien")
check("bonus n'élargit pas CRITIQUE", Perfect.qualite(0.013, 0.010) == "perfect")
check("bonus plafonné à 30 ms (74 ms)", Perfect.qualite(0.074, 1.0) == "perfect")
check("bonus plafonné à 30 ms (76 ms)", Perfect.qualite(0.076, 1.0) == "bien")
check("bonus négatif ignoré", Perfect.qualite(0.046, -0.02) == "bien")
check("bonus NaN ignoré", Perfect.qualite(0.046, NAN) == "bien")

-- ===================== niveauCharge =====================
check("niveau 0 s", Perfect.niveauCharge(0) == 1)
check("niveau 0,1 s (8 %)", Perfect.niveauCharge(0.1) == 1)
check("niveau 0,35 s (29 %)", Perfect.niveauCharge(0.35) == 2)
check("niveau 0,65 s (54 %)", Perfect.niveauCharge(0.65) == 3)
check("niveau 0,9 s (75 %)", Perfect.niveauCharge(0.9) == 4)
check("niveau sommet", Perfect.niveauCharge(1.2) == 4)
check("niveau en redescente (2,3 s = 8 %)", Perfect.niveauCharge(2.3) == 1)
check("niveau NaN", Perfect.niveauCharge(NAN) == 1)
check("niveau négatif", Perfect.niveauCharge(-1) == 1)
do
	local ok = true
	for i = 0, 400 do
		local n = Perfect.niveauCharge(i * 0.011)
		if n < 1 or n > 4 or n ~= math.floor(n) then
			ok = false
		end
	end
	check("niveau toujours entier dans 1..4", ok)
end

-- ===================== juger =====================
do -- A : nominal
	local r = Perfect.juger(100, 101.2, 101.3, 0.1)
	check("A accepté", r.rejete == false and r.raison == nil)
	check("A tRetenu = tClient", r.tRetenu == 101.2)
	check("A critique", r.qualite == "critique", r.qualite)
	check("A tolérance 0,22", proche(r.tolerance, 0.22))
	check("A pas collé", r.colleBorne == false)
end
do -- B : hors tolérance -> repli prudent
	local r = Perfect.juger(100, 101.2, 101.5, 0.1)
	check("B rejeté", r.rejete and r.raison == "hors_tolerance", r.raison)
	check("B tRetenu = tRecu - ping/2", proche(r.tRetenu, 101.45))
	check("B écart 0,25", proche(r.ecartS, 0.25))
	check("B raté", r.qualite == "rate")
end
check("C futur hors plage", Perfect.juger(100, 101.6, 101.5, 0.1).raison == "hors_plage")
check("D trop tôt hors plage", Perfect.juger(100, 99.9, 100.05, 0.1).raison == "hors_plage")
do
	local r = Perfect.juger(100, 99.96, 100.05, 0.1)
	check("D avance de 40 ms tolérée mais ratée", r.rejete == false and r.qualite == "rate")
end
for _, v in ipairs({ "abc", NAN, math.huge, -math.huge, {} }) do
	local r = Perfect.juger(100, v, 101.3, 0.1)
	check("E tClient invalide " .. tostring(v), r.rejete and r.raison == "tclient_invalide")
end
check("E tClient nil", Perfect.juger(100, nil, 101.3, 0.1).raison == "tclient_invalide")
do -- F : gros ping, plafonds
	local r1 = Perfect.juger(100, 101.2, 101.75, 2.0)
	check("F tolérance plafonnée 0,60", proche(r1.tolerance, 0.60) and not r1.rejete)
	local r2 = Perfect.juger(100, 101.2, 101.85, 2.0)
	check("F au-delà de 0,60 rejeté", r2.rejete and r2.raison == "hors_tolerance")
	check("F retenue plafonnée 0,30", proche(r2.tRetenu, 101.55))
	check("F raté", r2.qualite == "rate")
end
for _, pg in ipairs({ -1, NAN, "x", nil }) do -- G : ping invalide traité comme 0
	local ok1 = Perfect.juger(100, 101.2, 101.3, pg)
	local ok2 = Perfect.juger(100, 101.2, 101.35, pg)
	check("G ping " .. tostring(pg) .. " tolérance 0,12", proche(ok1.tolerance, 0.12) and not ok1.rejete)
	check("G ping " .. tostring(pg) .. " repli sans retenue", ok2.rejete and ok2.tRetenu == 101.35)
end
do -- H : repli tombant sur le sommet -> jamais CRITIQUE
	local r = Perfect.juger(100, nil, 101.25, 0.1)
	check("H repli au sommet", proche(r.tRetenu, 101.2) and r.ecartS < 0.012)
	check("H plafonné à perfect", r.qualite == "perfect", r.qualite)
end
do -- I : heures serveur
	check("I tDebut NaN", Perfect.juger(NAN, 1, 2, 0.1).raison == "heure_serveur_invalide")
	check("I tRecu nil", Perfect.juger(1, 1, nil, 0.1).raison == "heure_serveur_invalide")
	local r = Perfect.juger(10, 9, 9.5, 0.1)
	check("I tRecu < tDebut", r.rejete and r.raison == "heure_serveur_incoherente" and r.qualite == "rate")
	local ok = pcall(Perfect.juger, {}, {}, {}, {})
	check("I entrées absurdes sans erreur", ok)
end
do -- J : repli jamais avant le début de la charge
	local r = Perfect.juger(100, nil, 100.1, 0.5)
	check("J tRetenu >= tDebut", r.tRetenu == 100)
end
do -- K : bonus de fenêtre via cfg
	check("K sans bonus : bien", Perfect.juger(100, 101.25, 101.3, 0.1).qualite == "bien")
	check("K bonus 10 ms : perfect", Perfect.juger(100, 101.25, 101.3, 0.1, { bonusFenetreS = 0.01 }).qualite == "perfect")
end
do -- L : collé à la borne
	check("L collé", Perfect.juger(100, 101.2, 101.415, 0.1).colleBorne == true)
	check("L non collé", Perfect.juger(100, 101.2, 101.3, 0.1).colleBorne == false)
	check("L rejeté jamais collé", Perfect.juger(100, 101.2, 101.6, 0.1).colleBorne == false)
end
do -- M : bornes incluses (valeurs exactes en binaire)
	local cfg = { toleranceMaxS = 0.5, avanceMaxS = 0.25 }
	check("M tolérance exacte incluse", Perfect.juger(1, 1.25, 1.75, 1, cfg).rejete == false)
	check("M tolérance dépassée", Perfect.juger(1, 1.25, 1.7578125, 1, cfg).raison == "hors_tolerance")
	check("M avance exacte incluse", Perfect.juger(1, 0.75, 1.0, 1, cfg).rejete == false)
	check("M avance dépassée", Perfect.juger(1, 0.74, 1.0, 1, cfg).raison == "hors_plage")
	check("M tClient = tRecu accepté", Perfect.juger(1, 1.5, 1.5, 0, cfg).rejete == false)
end
do -- N : idempotence et absence d'effet de bord
	local cfg = { bonusFenetreS = 0.01 }
	local a = Perfect.juger(100, 101.21, 101.3, 0.1, cfg)
	local b = Perfect.juger(100, 101.21, 101.3, 0.1, cfg)
	local egal = true
	for k, v in pairs(a) do
		if b[k] ~= v then
			egal = false
		end
	end
	check("N mêmes entrées, même jugement", egal and a ~= b)
	local nCles = 0
	for _ in pairs(cfg) do
		nCles += 1
	end
	check("N cfg non modifié", nCles == 1 and cfg.bonusFenetreS == 0.01)
end
do -- O : propriétés « jamais en faveur du client »
	local rng = nouveauLcg(4242)
	local ok, details = true, nil
	for i = 1, 800 do
		local tDebut = 50
		local tRecu = tDebut + rng() * 3
		local ping = rng() * 0.8
		local tClient = tRecu - rng() * 1.0 + (rng() - 0.5) * 0.4
		local r = Perfect.juger(tDebut, tClient, tRecu, ping)
		if Perfect.RANG[r.qualite] == nil or r.tolerance > 0.60 + 1e-12 then
			ok, details = false, "qualité/tolérance " .. i
		elseif r.rejete then
			if r.qualite == "critique" or r.tRetenu > tRecu or r.tRetenu < tDebut then
				ok, details = false, "rejet " .. i
			end
		else
			if r.tRetenu ~= tClient or tRecu - tClient > r.tolerance or tClient > tRecu or tClient < tDebut - 0.05 then
				ok, details = false, "acceptation " .. i
			end
		end
	end
	check("O invariants du jugement (800 tirages)", ok, details)
end

-- ===================== AntiTriche.ecartAuBattement / ecartType =====================
check("battement +20 ms", proche(AntiTriche.ecartAuBattement(10.02, 0, 0.5), 0.02))
check("battement -20 ms", proche(AntiTriche.ecartAuBattement(10.48, 0, 0.5), -0.02))
check("battement demi-période -> -p/2", proche(AntiTriche.ecartAuBattement(10.25, 0, 0.5), -0.25))
check("battement avec origine", proche(AntiTriche.ecartAuBattement(0.6, 0.1, 0.5), 0))
check("battement période 0 -> nil", AntiTriche.ecartAuBattement(1, 0, 0) == nil)
check("battement NaN -> nil", AntiTriche.ecartAuBattement(NAN, 0, 0.5) == nil)
check("écart-type constant", AntiTriche.ecartType({ 1, 1, 1 }) == 0)
check("écart-type {0,2}", AntiTriche.ecartType({ 0, 2 }) == 1)
check("écart-type vide", AntiTriche.ecartType({}) == 0)

-- ===================== AntiTriche : état et suspicion =====================
local function lancer(e, q, colle, id)
	return { type = "lancer", ecartS = e, qualite = q, colleBorne = colle, id = id }
end
local function nFois(etat, n, f)
	for i = 1, n do
		etat = AntiTriche.enregistrer(etat, f(i))
	end
	return etat
end
local function tricheur()
	return lancer(0.003, "critique", true)
end
local rngHumain = nouveauLcg(777)
local function humain()
	local e = math.abs(gauss(rngHumain) * 0.04)
	return lancer(e, Perfect.qualite(e, 0), rngHumain() < 0.1)
end

do
	local e0 = AntiTriche.nouveau()
	check("nouveau : états distincts", e0 ~= AntiTriche.nouveau())
	local p0, r0, d0 = AntiTriche.suspicion(e0)
	check("nouveau : suspicion 0", p0 == 0 and #r0 == 0 and d0.exclureClassements == false and d0.bannissement == false)

	local e99 = nFois(e0, 99, tricheur)
	check("99 lancers : bloc non clos", (AntiTriche.suspicion(e99)) == 0)
	local e100 = AntiTriche.enregistrer(e99, tricheur())
	local p100, r100, d100 = AntiTriche.suspicion(e100)
	check("tricheur 100 lancers : 1+2+1 = 4", p100 == 4, p100)
	check("tricheur raisons", contient(r100, "taux_perfect") and contient(r100, "ecart_type_faible") and contient(r100, "colle_borne"))
	check("4 < 5 : pas encore exclu", d100.exclureClassements == false and d100.journal == "suspicion")
	local e200 = nFois(e100, 100, tricheur)
	local p200, _, d200 = AntiTriche.suspicion(e200)
	check("tricheur 200 lancers : 8", p200 == 8, p200)
	check("suspicion >= 5 : exclu + revue", d200.exclureClassements and d200.revueHumaine)
	check("JAMAIS de bannissement automatique", d200.bannissement == false)
	check("immutabilité : e0 intact", #e0.lancers == 0 and e0.nLancers == 0 and #e0.fenetresLancers == 0)
	check("immutabilité : e99 intact", #e99.lancers == 99 and e99.nLancers == 99)

	local e400 = nFois(e200, 200, humain)
	local p400, r400, d400 = AntiTriche.suspicion(e400)
	check("signalement collant jusqu'à la revue", p400 == 0 and d400.exclureClassements and contient(r400, "signalement_en_attente_de_revue"))
	local leve = AntiTriche.leverSignalement(e400)
	local pl, _, dl = AntiTriche.suspicion(leve)
	check("revue humaine favorable : levée", pl == 0 and dl.exclureClassements == false)
	check("levée sans effet de bord", e400.signale == true)
end

do -- humain ordinaire : aucune suspicion
	local e = nFois(AntiTriche.nouveau(), 300, humain)
	local p, _, d = AntiTriche.suspicion(e)
	check("humain 300 lancers : 0", p == 0, p)
	check("humain non exclu", d.exclureClassements == false)
end

do -- humain très régulier : Perfect > 92 % mais dispersion humaine -> jamais exclu
	local function expert(i)
		local e = if i % 25 == 0 then 0.08 else (i % 24) * 0.0016
		return lancer(e, Perfect.qualite(e, 0), false)
	end
	local e = nFois(AntiTriche.nouveau(), 500, expert)
	local p, r, d = AntiTriche.suspicion(e)
	check("expert : seulement taux_perfect", contient(r, "taux_perfect") and not contient(r, "ecart_type_faible"))
	check("expert 500 lancers : 2 points (2 blocs retenus)", p == 2, p)
	check("expert non exclu", d.exclureClassements == false)
end

-- ===================== Anti-macro par écart au battement =====================
do
	local function macro(i)
		return { type = "frappe", t = i * 0.5 + 0.001, origineS = 0, periodeS = 0.5 }
	end
	local e19 = nFois(AntiTriche.nouveau(), 19, macro)
	check("macro 19 frappes : pas de bloc", select(3, AntiTriche.suspicion(e19)).ignorerFrappesBoss == false)
	local e20 = AntiTriche.enregistrer(e19, macro(20))
	local p, r, d = AntiTriche.suspicion(e20)
	check("macro détectée au bloc de 20", d.ignorerFrappesBoss and p == 1 and contient(r, "macro_battement"))
	check("macro seule : pas d'exclusion", d.exclureClassements == false)

	local rng = nouveauLcg(99)
	local function humainBoss(i)
		return { type = "frappe", t = 3 + i * 0.5 + gauss(rng) * 0.03, origineS = 3, periodeS = 0.5 }
	end
	local eh = nFois(e20, 100, humainBoss)
	check("macro oubliée après 5 blocs humains", select(3, AntiTriche.suspicion(eh)).ignorerFrappesBoss == false)
	local eh2 = nFois(AntiTriche.nouveau(), 200, humainBoss)
	check("humain au rythme : jamais macro", select(3, AntiTriche.suspicion(eh2)).ignorerFrappesBoss == false)

	-- Décision de Milan : intervalles parfaitement constants (0,502 s) mais dérive au battement -> PAS macro.
	local function regulier(i)
		return { type = "frappe", t = i * 0.502, origineS = 0, periodeS = 0.5 }
	end
	local er = nFois(AntiTriche.nouveau(), 20, regulier)
	check("intervalle constant hors battement : pas macro", select(3, AntiTriche.suspicion(er)).ignorerFrappesBoss == false)

	local function precalcule()
		return { type = "frappe", ecartBattementS = 0 }
	end
	local ep = nFois(AntiTriche.nouveau(), 20, precalcule)
	check("écart précalculé accepté", select(3, AntiTriche.suspicion(ep)).ignorerFrappesBoss == true)

	-- 1 bloc tricheur (4) + macro (1) = 5 -> exclusion
	local ec = nFois(nFois(AntiTriche.nouveau(), 20, macro), 100, tricheur)
	local pc, _, dc = AntiTriche.suspicion(ec)
	check("tricheur + macro = 5 -> exclu", pc == 5 and dc.exclureClassements and dc.bannissement == false, pc)
end

-- ===================== Idempotence et événements invalides =====================
do
	local e0 = AntiTriche.nouveau()
	local e1 = AntiTriche.enregistrer(e0, lancer(0.01, "critique", false, "L1"))
	local e2 = AntiTriche.enregistrer(e1, lancer(0.01, "critique", false, "L1"))
	check("même id : état identique", rawequal(e1, e2) and e2.nLancers == 1)
	check("NaN ignoré", rawequal(AntiTriche.enregistrer(e1, lancer(NAN, "perfect", false)), e1))
	check("écart négatif ignoré", rawequal(AntiTriche.enregistrer(e1, lancer(-1, "perfect", false)), e1))
	check("qualité absente ignorée", rawequal(AntiTriche.enregistrer(e1, { type = "lancer", ecartS = 0.01 }), e1))
	check("type inconnu ignoré", rawequal(AntiTriche.enregistrer(e1, { type = "inconnu" }), e1))
	check("événement nil ignoré", rawequal(AntiTriche.enregistrer(e1, nil), e1))
	check("frappe invalide ignorée", rawequal(AntiTriche.enregistrer(e1, { type = "frappe", t = 1, periodeS = 0 }), e1))
	local e3 = AntiTriche.enregistrer(e1, { type = "lancer", id = "L2" })
	check("invalide ne consomme pas l'id", rawequal(e3, e1))
	local e4 = AntiTriche.enregistrer(e3, lancer(0.02, "perfect", false, "L2"))
	check("id L2 ensuite accepté", e4.nLancers == 2)
	check("état invalide -> erreur", not pcall(AntiTriche.enregistrer, nil, lancer(0, "perfect", false)))
	local eb = nFois(AntiTriche.nouveau(), 300, function(i)
		return lancer(0.03, "perfect", false, "id" .. i)
	end)
	check("mémoire des ids bornée", #eb.ordreIds <= 256 and eb.nLancers == 300)
end

-- ===================== Intégration juger -> AntiTriche =====================
do
	local e = AntiTriche.nouveau()
	for i = 1, 100 do
		local tDebut = 1000 * i
		local r = Perfect.juger(tDebut, tDebut + 1.2, tDebut + 1.35, 0.1)
		e = AntiTriche.enregistrer(e, { type = "lancer", ecartS = r.ecartS, qualite = r.qualite, colleBorne = r.colleBorne, id = "j" .. i })
	end
	local p, r = AntiTriche.suspicion(e)
	check("script « toujours au sommet » : 3 points", p == 3 and contient(r, "taux_perfect") and contient(r, "ecart_type_faible") and not contient(r, "colle_borne"), p)
end

print(("Perfect : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
