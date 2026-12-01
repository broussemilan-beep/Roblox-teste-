local Analytics, Admin = LOADED.Analytics, LOADED.Admin

local passed, failed = 0, 0
local function check(name, cond, info)
	if cond then
		passed += 1
	else
		failed += 1
		print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or ""))
	end
end

local function proche(a, b, eps)
	return type(a) == "number" and math.abs(a - b) <= (eps or 1e-9)
end

local function contient(liste, v)
	for _, x in ipairs(liste or {}) do
		if x == v then
			return true
		end
	end
	return false
end

-- Générateur seedé (Park-Miller) pour les tests statistiques
local function lcg(graine)
	local s = graine
	return function()
		s = (s * 16807) % 2147483647
		return (s - 1) / 2147483646
	end
end

local function rngInterdit()
	error("rng ne doit pas être appelé")
end

local function ids(alertes)
	local s = {}
	for _, a in ipairs(alertes) do
		s[a.id] = a
	end
	return s
end

local function alertesDe(evs, opts)
	return ids(Analytics.evaluerAlertes(Analytics.calculerIndicateurs(evs, opts)))
end

local function ev(nom, champs, t, joueur, serveur, poids)
	return { nom = nom, champs = champs, t = t or 0, joueur = joueur or 1, serveur = serveur, poids = poids }
end

-- ===================== Catalogue =====================
check("30 événements", Analytics.NB_EVENEMENTS == 30, Analytics.NB_EVENEMENTS)
do
	local vus, doublon = {}, false
	for _, n in ipairs(Analytics.NOMS) do
		if vus[n] then
			doublon = true
		end
		vus[n] = true
	end
	check("noms uniques", not doublon)
	for _, n in ipairs({
		"tuto_etape", "tuto_perfect_essai", "tuto_cadeau_choix", "tuto_interruption", "tuto_abandon",
		"tuto_passer", "tuto_reprise", "monstre_premier", "zone_reached", "noyau_drop", "noyau_open",
		"pity_trigger", "retour_pour_noyau", "boss_fin", "boost_purchase", "suspicion", "verrou_perdu",
		"creneau_saute", "quarantaine",
	}) do
		check("événement présent " .. n, Analytics.CATALOGUE[n] ~= nil)
	end
end

-- ===================== Validation =====================
do
	local okEtape = {
		id = "S01", entree = 0, sortie = 3, duree = 3, aide_max = 0,
		appareil = "telephone", orientation = "portrait", fps_moyen = 55,
	}
	local ok, err = Analytics.valider("tuto_etape", okEtape)
	check("tuto_etape valide", ok and #err == 0, err[1])

	local mauvais = table.clone(okEtape)
	mauvais.sortie = -1
	ok, err = Analytics.valider("tuto_etape", mauvais)
	check("sortie négative refusée", not ok and contient(err, "sortie:bornes"))

	mauvais = table.clone(okEtape)
	mauvais.sortie = 1
	mauvais.entree = 2
	ok, err = Analytics.valider("tuto_etape", mauvais)
	check("contrôle croisé sortie < entrée", not ok and contient(err, "sortie_avant_entree"))

	mauvais = table.clone(okEtape)
	mauvais.fps_moyen = 0 / 0
	ok, err = Analytics.valider("tuto_etape", mauvais)
	check("NaN refusé", not ok and contient(err, "fps_moyen:type"))

	mauvais = table.clone(okEtape)
	mauvais.duree = math.huge
	ok, err = Analytics.valider("tuto_etape", mauvais)
	check("infini refusé", not ok and contient(err, "duree:type"))

	mauvais = table.clone(okEtape)
	mauvais.aide_max = 1.5
	ok, err = Analytics.valider("tuto_etape", mauvais)
	check("entier exigé", not ok and contient(err, "aide_max:entier"))

	mauvais = table.clone(okEtape)
	mauvais.id = string.rep("a", 65)
	ok, err = Analytics.valider("tuto_etape", mauvais)
	check("texte trop long", not ok and contient(err, "id:longueur"))
	mauvais.id = string.rep("a", 64)
	ok = Analytics.valider("tuto_etape", mauvais)
	check("texte de 64 accepté", ok)
	mauvais.id = ""
	ok, err = Analytics.valider("tuto_etape", mauvais)
	check("texte vide refusé", not ok and contient(err, "id:longueur"))

	mauvais = table.clone(okEtape)
	mauvais.pirate = 1
	ok, err = Analytics.valider("tuto_etape", mauvais)
	check("champ inconnu refusé", not ok and contient(err, "pirate:inconnu"))

	ok, err = Analytics.valider("tuto_perfect_essai", { essai = 0, zone_jauge = "violet" })
	check("erreurs ordonnées", not ok and err[1] == "essai:bornes" and err[2] == "zone_jauge:valeur" and err[3] == "assiste:manquant" and #err == 3, table.concat(err, ","))

	ok, err = Analytics.valider("inexistant", {})
	check("événement inconnu", not ok and err[1] == "evenement_inconnu:inexistant")
	ok, err = Analytics.valider("tuto_passer", "x")
	check("champs non table", not ok and err[1] == "champs_invalides")

	ok = Analytics.valider("tuto_abandon", { etape = 4 })
	check("champ optionnel absent accepté", ok)
	ok, err = Analytics.valider("boss_fin", { p_chapeau = 0.5, palier = 2, n = 3, victoire = true, passagers = 4 })
	check("passagers > n refusé", not ok and contient(err, "passagers_superieurs_a_n"))
	ok, err = Analytics.valider("onboarding_etape", { etape = 17, nom = "x" })
	check("étape 17 hors bornes", not ok and contient(err, "etape:bornes"))
	ok = Analytics.valider("onboarding_etape", { etape = 16, nom = "x" })
	check("étape 16 acceptée", ok)
end

-- ===================== Création et Roblox =====================
do
	local champs = { etape = 1, nom = "premiere_frappe", duree = 2 }
	local e, err = Analytics.creer("onboarding_etape", champs, { t = 5, joueur = 7, serveur = "srvA" })
	check("créer valide", e ~= nil and err == nil)
	champs.duree = 99
	check("créer copie les champs", e.champs.duree == 2)
	check("catégorie", e.categorie == "onboarding")
	local r = Analytics.versRoblox(e)
	check("versRoblox onboarding", r.fonction == "LogOnboardingFunnelStepEvent" and r.etape == 1 and r.nomEtape == "premiere_frappe" and r.joueur == 7)
	local e2 = Analytics.creer("economie", { monnaie = "Pieces", sens = "source", montant = 10, raison = "frappe" }, { t = 0, joueur = 0 })
	check("joueur 0 = serveur", e2 ~= nil)
	check("versRoblox économie", Analytics.versRoblox(e2).fonction == "LogEconomyEvent")
	check("versRoblox inconnu", Analytics.versRoblox({ nom = "zzz" }) == nil)
	local e3, err3 = Analytics.creer("tuto_passer", { etape = 2 }, { t = -1, joueur = 1.5 })
	check("méta invalide", e3 == nil and contient(err3, "meta:t") and contient(err3, "meta:joueur"))
	local e4, err4 = Analytics.creer("tuto_passer", { etape = 2 })
	check("méta absente", e4 == nil and contient(err4, "meta:absente"))
end

-- ===================== Limiteur =====================
do
	local cfg = { plafondParMinute = 3, plafondParNomParMinute = 2 }
	local s0 = Analytics.nouveauLimiteur()
	local ok, s1 = Analytics.admettre(s0, { nom = "tuto_passer", t = 0 }, rngInterdit, cfg)
	check("1er admis", ok and s1.total == 1)
	check("état d'entrée intact", s0.total == 0 and s0.minute == nil)
	local s2, s3, s4, s5, s6
	ok, s2 = Analytics.admettre(s1, { nom = "tuto_passer", t = 1 }, rngInterdit, cfg)
	check("2e admis", ok and s2.total == 2)
	local raison
	ok, s3, raison = Analytics.admettre(s2, { nom = "tuto_passer", t = 2 }, rngInterdit, cfg)
	check("plafond par nom", not ok and raison == "plafond" and s3.rejets.plafond == 1)
	ok, s4 = Analytics.admettre(s3, { nom = "tuto_reprise", t = 3 }, rngInterdit, cfg)
	check("autre nom admis", ok and s4.total == 3)
	ok, s5, raison = Analytics.admettre(s4, { nom = "tuto_abandon", t = 4 }, rngInterdit, cfg)
	check("plafond global", not ok and raison == "plafond" and s5.rejets.plafond == 2)
	local sortie
	ok, s6, sortie = Analytics.admettre(s5, { nom = "quarantaine", t = 5 }, rngInterdit, cfg)
	check("critique toujours admis", ok and sortie.poids == 1 and s6.critiques == 1 and s6.total == 3)
	local s7
	ok, s7 = Analytics.admettre(s6, { nom = "tuto_passer", t = 60 }, rngInterdit, cfg)
	check("nouvelle minute réinitialise", ok and s7.minute == 1 and s7.total == 1 and s7.critiques == 0)
	local s8, s9
	ok, s8 = Analytics.admettre(s7, { nom = "tuto_passer", t = 30 }, rngInterdit, cfg)
	check("temps rétrograde reste dans la fenêtre", ok and s8.minute == 1 and s8.parNom.tuto_passer == 2)
	ok, s9, raison = Analytics.admettre(s8, { nom = "tuto_passer", t = 61 }, rngInterdit, cfg)
	check("plafond conservé après rétrograde", not ok and raison == "plafond")
	ok, _, raison = Analytics.admettre(s9, { nom = "zzz", t = 1 }, rngInterdit, cfg)
	check("événement invalide", not ok and raison == "evenement_invalide")
	ok, _, raison = Analytics.admettre(s9, { nom = "tuto_passer", t = 0 / 0 }, rngInterdit, cfg)
	check("temps NaN invalide", not ok and raison == "evenement_invalide")

	-- Échantillonnage
	local libre = { plafondParMinute = math.huge, plafondParNomParMinute = math.huge }
	ok, _, sortie = Analytics.admettre(nil, { nom = "economie", t = 0 }, function() return 0.49 end, libre)
	check("échantillon 0,5 admis, poids 2", ok and sortie.poids == 2)
	ok, _, raison = Analytics.admettre(nil, { nom = "economie", t = 0 }, function() return 0.5 end, libre)
	check("échantillon 0,5 rejeté à r=0,5", not ok and raison == "echantillon")
	ok, _, sortie = Analytics.admettre(nil, { nom = "perf_echantillon", t = 0 }, function() return 0.0999 end, libre)
	check("taux 0,1 poids 10", ok and proche(sortie.poids, 10))
	ok, _, raison = Analytics.admettre(nil, { nom = "tuto_passer", t = 0 }, rngInterdit, { taux = { tuto_passer = 0 } })
	check("taux 0 rejette sans tirage", not ok and raison == "echantillon")

	local rng = lcg(12345)
	local s = Analytics.nouveauLimiteur()
	local admis = 0
	for i = 1, 10000 do
		local a
		a, s = Analytics.admettre(s, { nom = "economie", t = i }, rng, libre)
		if a then
			admis += 1
		end
	end
	check("échantillonnage ≈ 50 %", admis >= 4700 and admis <= 5300, admis)
	check("rejets comptés", s.rejets.echantillon == 10000 - admis)
end

-- ===================== Entonnoir =====================
do
	local counts = { 100, 96, 91, 84, 84, 82, 80, 78, 75, 70, 68, 61 }
	local evs = {}
	for k, c in ipairs(counts) do
		for j = 1, c do
			table.insert(evs, ev("onboarding_etape", { etape = k, nom = "x", duree = k == 12 and 300 or 2 }, k * 10 + j * 0.001, j))
		end
	end
	table.insert(evs, ev("onboarding_etape", { etape = 2, nom = "x", duree = 1 }, 5, 500))
	table.insert(evs, ev("onboarding_etape", { etape = 2, nom = "x", duree = 50 }, 9999, 1))
	table.insert(evs, ev("onboarding_etape", { etape = 13, nom = "x" }, 9999, 1))
	table.insert(evs, ev("tuto_passer", { etape = 3 }, 1, 2))
	local agg = Analytics.agregerEntonnoir(evs)
	check("base 100", agg.base == 100)
	check("12 étapes", #agg.etapes == 12)
	check("S02 dédoublonné", agg.etapes[2].joueurs == 96)
	check("S04 taux 0,84", agg.etapes[4].taux == 0.84)
	check("S04 en alerte", agg.etapes[4].enAlerte)
	check("S06 à 82 % = seuil, pas d'alerte", not agg.etapes[6].enAlerte and agg.etapes[6].sousCible)
	check("S11 à 68 % = seuil", not agg.etapes[11].enAlerte)
	check("S12 en alerte", agg.etapes[12].enAlerte)
	check("liste d'alertes", #agg.alertes == 3 and agg.alertes[1].code == "S04" and agg.alertes[2].code == "S05" and agg.alertes[3].code == "S12")
	check("S12 lent (300 > 270)", agg.etapes[12].lent and agg.etapes[12].dureeMediane == 300)
	check("S01 non lent", not agg.etapes[1].lent and agg.etapes[1].dureeMediane == 2)
	check("S05 automatique jamais lent", not agg.etapes[5].lent)
	check("hors cohorte", agg.horsCohorte == 1)
	check("S01 non en alerte", not agg.etapes[1].enAlerte and agg.etapes[1].taux == 1)

	local petit = Analytics.agregerEntonnoir({
		ev("onboarding_etape", { etape = 1, nom = "x", duree = 999 }, 50, 1),
		ev("onboarding_etape", { etape = 1, nom = "x", duree = 2 }, 10, 1),
	})
	check("première occurrence en temps", petit.etapes[1].dureeMediane == 2 and petit.base == 1)
	local vide = Analytics.agregerEntonnoir({})
	check("entonnoir vide", vide.base == 0 and vide.etapes[1].taux == nil and #vide.alertes == 0)
end

-- ===================== Indicateurs et alertes =====================
check("26 seuils", #Analytics.SEUILS == 26)
check("aucun indicateur, aucune alerte", #Analytics.evaluerAlertes({}) == 0)
do
	local a = alertesDe({ ev("anomalie", { type = "uuid_double" }, 0, 0) })
	check("UUID double", a.uuid_double ~= nil and a.uuid_double.coupeFlags[1] == "TRADE_ENABLED" and a.uuid_double.coupeFlags[2] == "MARKET_ENABLED")
	check("pas d'UUID => pas d'alerte", alertesDe({}).uuid_double == nil)
	a = alertesDe({ ev("anomalie", { type = "couronne_survente" }, 0, 0), ev("anomalie", { type = "plainte_ip" }, 0, 0) })
	check("couronnes et plainte IP", a.couronnes ~= nil and a.plainte_ip ~= nil)

	check("offre à 299 s", alertesDe({ ev("offre_montree", { offre_id = "o", temps_session = 299 }) }).offre_avant_5min ~= nil)
	check("offre à 300 s", alertesDe({ ev("offre_montree", { offre_id = "o", temps_session = 300 }) }).offre_avant_5min == nil)

	local function sauvegardes(echecs)
		local l = {}
		for i = 1, 200 do
			table.insert(l, ev("sauvegarde", { ok = i > echecs, essai = 1 }, 0, 0))
		end
		return l
	end
	check("sauvegarde 1 % pile", alertesDe(sauvegardes(2)).echecs_sauvegarde == nil)
	check("sauvegarde 1,5 %", alertesDe(sauvegardes(3)).echecs_sauvegarde ~= nil)

	local function verrous(conf)
		local l = {}
		for i = 1, 200 do
			table.insert(l, ev("session", { phase = "debut" }, 0, i))
		end
		for _ = 1, conf do
			table.insert(l, ev("verrou_perdu", { cause = "conflit" }, 0, 0))
		end
		table.insert(l, ev("verrou_perdu", { cause = "expiration" }, 0, 0))
		return l
	end
	check("verrou 0,5 % pile", alertesDe(verrous(1)).conflits_verrou == nil)
	check("verrou 1 %", alertesDe(verrous(2)).conflits_verrou ~= nil)

	local function recus(non)
		local l = {}
		for i = 1, 200 do
			table.insert(l, ev("recu_achat", { produit_id = "P" .. (3 - math.min(i, 2)), accorde = i > non }, 0, 0))
		end
		return l
	end
	check("reçus 0,5 % pile", alertesDe(recus(1)).recus_non_accordes == nil)
	local ind = Analytics.calculerIndicateurs(recus(2))
	check("reçus 1 %", ids(Analytics.evaluerAlertes(ind)).recus_non_accordes ~= nil)
	check("produits triés", ind.produitsNonAccordes[1] == "P1" and ind.produitsNonAccordes[2] == "P2")

	local function sessions(inatt)
		local l = {}
		for i = 1, 20 do
			table.insert(l, ev("session", { phase = "fin", duree = 900, inattendue = i <= inatt }, 0, i))
		end
		return l
	end
	check("coupures 5 % pile", alertesDe(sessions(1)).coupures == nil)
	check("coupures 10 %", alertesDe(sessions(2)).coupures ~= nil)

	local function medSessions(d)
		local l = {}
		for i, x in ipairs(d) do
			table.insert(l, ev("session", { phase = "fin", duree = x }, 0, i))
		end
		return l
	end
	check("session médiane 9,67 min", alertesDe(medSessions({ 600, 560, 580 })).session_mediane ~= nil)
	check("session médiane 9,8 min pile", alertesDe(medSessions({ 588 })).session_mediane == nil)
	check("session médiane 10 min", alertesDe(medSessions({ 590, 600, 610 })).session_mediane == nil)

	local function perfs(bas)
		local l = {}
		for i = 1, 10 do
			table.insert(l, ev("perf_echantillon", { plateforme = "telephone", fps_p5 = i <= bas and 19 or 40, fps_median = 50 }))
		end
		table.insert(l, ev("perf_echantillon", { plateforme = "ordinateur", fps_p5 = 5, fps_median = 5 }))
		return l
	end
	check("FPS mobile 20 % pile", alertesDe(perfs(2)).fps_mobile == nil)
	check("FPS mobile 30 %", alertesDe(perfs(3)).fps_mobile ~= nil)
	ind = Analytics.calculerIndicateurs({
		ev("perf_echantillon", { plateforme = "telephone", fps_p5 = 10 }, 0, 1, nil, 10),
		ev("perf_echantillon", { plateforme = "tablette", fps_p5 = 60 }, 0, 1, nil, 1),
	})
	check("pondération des échantillons", proche(ind.partFpsMobileBas, 10 / 11))

	check("particules 150", alertesDe({ ev("perf_echantillon", { particules = 150 }) }).particules == nil)
	check("particules 151", alertesDe({ ev("perf_echantillon", { particules = 151 }) }).particules ~= nil)

	ind = Analytics.calculerIndicateurs({
		ev("perf_echantillon", { plateforme = "telephone", coup_special = true, fps_median = 25 }),
		ev("perf_echantillon", { plateforme = "telephone", coup_special = true, fps_median = 35 }),
		ev("perf_echantillon", { plateforme = "telephone", coup_special = true, fps_median = 28 }),
		ev("perf_echantillon", { plateforme = "ordinateur", coup_special = true, fps_median = 5 }),
	})
	check("FPS médian S08 = 28", ind.fpsMedianTelephoneS08 == 28)
	check("alerte FPS S08", ids(Analytics.evaluerAlertes(ind)).fps_s08 ~= nil)

	local function drops(k)
		local l = {}
		for i = 1, 10000 do
			table.insert(l, ev("noyau_drop", { rarete = i <= k and "Divin" or "Commun", annonce = false }))
		end
		return l
	end
	ind = Analytics.calculerIndicateurs(drops(100), { pDivin = 0.01 })
	check("z = 0 à l'attendu", proche(ind.ecartDivinsZ, 0))
	ind = Analytics.calculerIndicateurs(drops(131), { pDivin = 0.01 })
	check("z ≈ 3,1156", proche(ind.ecartDivinsZ, 31 / math.sqrt(99)) and ids(Analytics.evaluerAlertes(ind)).divins_ecart ~= nil)
	check("z ≈ 2,91 sans alerte", alertesDe(drops(129), { pDivin = 0.01 }).divins_ecart == nil)
	check("z ≈ -3,1156 alerte", alertesDe(drops(69), { pDivin = 0.01 }).divins_ecart ~= nil)
	check("sans pDivin, pas de z", Analytics.calculerIndicateurs(drops(131)).ecartDivinsZ == nil)

	local function annonces(k)
		local l = {}
		for _ = 1, k do
			table.insert(l, ev("noyau_drop", { rarete = "Divin", annonce = true }))
		end
		table.insert(l, ev("noyau_drop", { rarete = "Divin", annonce = false }))
		return l
	end
	check("20 annonces/h", alertesDe(annonces(20), { dureeHeures = 1 }).annonces_divine == nil)
	check("21 annonces/h", alertesDe(annonces(21), { dureeHeures = 1 }).annonces_divine ~= nil)
	check("42 annonces sur 2 h", alertesDe(annonces(42), { dureeHeures = 2 }).annonces_divine ~= nil)

	local function boss(jour, total, vict)
		local l = {}
		for i = 1, total do
			table.insert(l, ev("boss_fin", { n = 10, passagers = 0, victoire = i <= vict }, jour * 86400 + 100 + i))
		end
		return l
	end
	local function concat(a, b)
		local r = table.clone(a)
		for _, x in ipairs(b) do
			table.insert(r, x)
		end
		return r
	end
	check("victoires hors 2 jours consécutifs", alertesDe(concat(boss(0, 2, 1), boss(1, 5, 4))).victoires_monstres ~= nil)
	check("victoires 1 jour hors seulement", alertesDe(concat(boss(0, 2, 1), boss(1, 10, 7))).victoires_monstres == nil)
	check("victoires jours non consécutifs", alertesDe(concat(boss(0, 2, 1), boss(2, 2, 1))).victoires_monstres == nil)
	check("victoires bornes 60 % et 75 %", alertesDe(concat(boss(0, 5, 3), boss(1, 4, 3))).victoires_monstres == nil)

	check("passagers 30 % pile", alertesDe({ ev("boss_fin", { n = 10, passagers = 3, victoire = true }) }).passagers == nil)
	check("passagers 40 %", alertesDe({ ev("boss_fin", { n = 10, passagers = 4, victoire = true }) }).passagers ~= nil)

	local function mvps(serveur, liste)
		local l = {}
		for i, m in ipairs(liste) do
			table.insert(l, ev("boss_fin", { n = 5, passagers = 0, victoire = true, mvp = m }, 60 * i, 0, serveur))
		end
		return l
	end
	check("même MVP 75 %", alertesDe(mvps("A", { 7, 7, 7, 9 })).meme_mvp ~= nil)
	check("même MVP 50 %", alertesDe(mvps("B", { 7, 7, 9, 9 })).meme_mvp == nil)
	check("échantillon MVP insuffisant", Analytics.calculerIndicateurs(mvps("C", { 7, 7, 7 })).partMvpDominant == nil)

	local function joueurs(n, extra)
		local l = {}
		for i = 1, n do
			table.insert(l, ev("session", { phase = "debut" }, 0, i))
		end
		for _, x in ipairs(extra) do
			table.insert(l, x)
		end
		return l
	end
	check("macro 0,5 % pile", alertesDe(joueurs(200, { ev("suspicion", { regle = "T34", score = 0.9 }, 0, 1) })).macro == nil)
	check("macro 1 %", alertesDe(joueurs(200, {
		ev("suspicion", { regle = "T34", score = 0.9 }, 0, 1),
		ev("suspicion", { regle = "T34", score = 0.9 }, 0, 2),
		ev("suspicion", { regle = "T12", score = 0.9 }, 0, 3),
	})).macro ~= nil)
	check("inventaire 10 % pile", alertesDe(joueurs(10, { ev("inventaire_plein", { capacite = 50 }, 0, 1) })).inventaire_plein == nil)
	check("inventaire 20 %", alertesDe(joueurs(10, {
		ev("inventaire_plein", { capacite = 50 }, 0, 1),
		ev("inventaire_plein", { capacite = 50 }, 0, 2),
	})).inventaire_plein ~= nil)

	local function retours(oui)
		local l = {}
		for i = 1, 100 do
			table.insert(l, ev("retour_pour_noyau", { revenu = i <= oui }, 0, i))
		end
		return l
	end
	check("retour 44 %", alertesDe(retours(44)).retour_noyau ~= nil)
	check("retour 45 % pile", alertesDe(retours(45)).retour_noyau == nil)

	local function premiers(actifs)
		local l = {}
		for i = 1, 10 do
			table.insert(l, ev("monstre_premier", { contribution = i <= actifs and 0.05 or 0.049, palier = 1, noyau_recu = true }, 0, i))
		end
		return l
	end
	check("actifs 60 % pile (seuil 5 % inclus)", alertesDe(premiers(6)).actifs_premier_monstre == nil)
	check("actifs 50 %", alertesDe(premiers(5)).actifs_premier_monstre ~= nil)

	local essais = {
		ev("tuto_perfect_essai", { essai = 1, zone_jauge = "dore", assiste = false }, 0, 1),
		ev("tuto_perfect_essai", { essai = 1, zone_jauge = "rate", assiste = false }, 0, 2),
		ev("tuto_perfect_essai", { essai = 2, zone_jauge = "dore", assiste = false }, 0, 2),
		ev("tuto_perfect_essai", { essai = 3, zone_jauge = "dore", assiste = true }, 0, 3),
		ev("tuto_perfect_essai", { essai = 1, zone_jauge = "bon", assiste = false }, 0, 4),
		ev("tuto_perfect_essai", { essai = 9, zone_jauge = "dore", assiste = true }, 0, 5),
	}
	ind = Analytics.calculerIndicateurs(essais)
	check("Perfect 1er/2e essai 40 %", proche(ind.tauxPerfect12, 0.4))
	check("Perfect assistés 50 %", proche(ind.tauxPerfectAssistes, 0.5))
	local al = ids(Analytics.evaluerAlertes(ind))
	check("40 % pile pas d'alerte Perfect", al.perfect_12 == nil and al.perfect_assistes ~= nil)
	table.insert(essais, ev("tuto_perfect_essai", { essai = 1, zone_jauge = "rate", assiste = false }, 0, 6))
	check("Perfect 33 % alerte", alertesDe(essais).perfect_12 ~= nil)

	local function passages(n)
		local l = {}
		for i = 1, 8 do
			table.insert(l, ev("onboarding_etape", { etape = 1, nom = "x" }, 0, i))
		end
		for i = 1, n do
			table.insert(l, ev("tuto_passer", { etape = 3 }, 0, i))
		end
		table.insert(l, ev("tuto_passer", { etape = 3 }, 0, 99))
		return l
	end
	check("Passer 25 % pile", alertesDe(passages(2)).passer == nil)
	check("Passer 37,5 %", alertesDe(passages(3)).passer ~= nil)

	ind = Analytics.calculerIndicateurs({}, { ecartPerfectPlateformes = 26, surcoutAbandonMonstre = 2 })
	check("indicateurs transmis", ind.ecartPerfectPlateformes == 26 and ind.surcoutAbandonMonstre == 2)
	al = ids(Analytics.evaluerAlertes(ind))
	check("écart plateformes 26 et surcoût 2", al.ecart_perfect_plateformes ~= nil and al.abandon_monstre == nil)
	al = ids(Analytics.evaluerAlertes({ ecartPerfectPlateformes = 25, surcoutAbandonMonstre = 2.5 }))
	check("écart 25 pile et surcoût 2,5", al.ecart_perfect_plateformes == nil and al.abandon_monstre ~= nil)
	check("NaN ignoré", #Analytics.evaluerAlertes({ tauxCoupures = 0 / 0 }) == 0)
end

-- ===================== Admin =====================
local P = function(t)
	return t
end
local e0 = Admin.nouvelEtat({ admins = { 1, 2 }, flags = { FEATURE_X = false } })
check("journal vide", #e0.journal == 0 and Admin.estAdmin(e0, 1) and not Admin.estAdmin(e0, 99))

local r, e1 = Admin.executer(e0, { type = "accorder", params = P({ joueur = 5, ressource = "Pieces", montant = 100 }) }, { t = 10, acteur = 99 })
check("non-admin refusé", r.statut == "refuse" and r.raison == "droits" and #r.effets == 0)
check("refus journalisé", #e1.journal == 1 and e1.journal[1].acteur == 99 and #e0.journal == 0)

r = Admin.executer(e0, { type = "accorder", params = { joueur = 5, ressource = "Pieces", montant = 100 } }, { t = -1, acteur = 1 })
check("contexte invalide", r.statut == "refuse" and r.raison == "contexte")

local cmdC1 = { type = "accorder", id = "c1", params = { joueur = 5, ressource = "Pieces", montant = 100 } }
local r2, e2 = Admin.executer(e1, cmdC1, { t = 20, acteur = 1 })
check("accorder exécuté", r2.statut == "execute" and #r2.effets == 1 and r2.effets[1].type == "accorder" and r2.effets[1].montant == 100 and r2.effets[1].joueur == 5)
local r3, e3 = Admin.executer(e2, cmdC1, { t = 21, acteur = 1 })
check("idempotence par id", r3.statut == "deja_execute" and #r3.effets == 0 and #e3.journal == 3)

local function refusParams(params, attendu)
	local rr = Admin.executer(e3, { type = "accorder", params = params }, { t = 30, acteur = 1 })
	check("paramètres " .. attendu, rr.statut == "refuse" and rr.raison == "parametres" and contient(rr.details, attendu), rr.details and table.concat(rr.details, ","))
end
refusParams({ joueur = 5, ressource = "Pieces", montant = 0 }, "montant:bornes")
refusParams({ joueur = 5, ressource = "Pieces", montant = 1.5 }, "montant:entier")
refusParams({ joueur = 5, ressource = "Or", montant = 1 }, "ressource:valeur")
refusParams({ joueur = -3, ressource = "Pieces", montant = 1 }, "joueur:bornes")
refusParams({ joueur = 5, ressource = "Pieces", montant = 1, x = 1 }, "x:inconnu")
refusParams({ joueur = 5, ressource = "Noyau", montant = 1 }, "rarete:manquant")
refusParams({ joueur = 5, ressource = "Pieces", montant = 1, rarete = "Rare" }, "rarete:interdit")
refusParams({ joueur = 5, ressource = "Noyau", montant = 101, rarete = "Rare" }, "montant:bornes")
r = Admin.executer(e3, { type = "accorder" }, { t = 30, acteur = 1 })
check("params absents", r.raison == "parametres" and r.details[1] == "params:absents")
r = Admin.executer(e3, { type = "detruire", params = {} }, { t = 30, acteur = 1 })
check("commande inconnue", r.raison == "commande_inconnue")

r = Admin.executer(e3, { type = "accorder", params = { joueur = 5, ressource = "Pieces", montant = 1000000 } }, { t = 30, acteur = 1 })
check("accorder 1 M sans confirmation", r.statut == "execute")
r = Admin.executer(e3, { type = "accorder", params = { joueur = 5, ressource = "Pieces", montant = 2000000 } }, { t = 30, acteur = 1 })
check("accorder 2 M dangereux", r.statut == "confirmation_requise" and type(r.jeton) == "string" and #r.effets == 0)
r = Admin.executer(e3, { type = "accorder", params = { joueur = 5, ressource = "Noyau", montant = 1, rarete = "Divin" } }, { t = 30, acteur = 1 })
check("Noyau Divin dangereux", r.statut == "confirmation_requise")
r = Admin.executer(e3, { type = "accorder", params = { joueur = 5, ressource = "Noyau", montant = 1, rarete = "Rare" } }, { t = 30, acteur = 1 })
check("Noyau Rare direct", r.statut == "execute" and r.effets[1].rarete == "Rare")

-- Retirer : double confirmation
local cmdR = { type = "retirer", params = { joueur = 5, ressource = "Eclats", montant = 10 } }
local rr, ea = Admin.executer(e3, cmdR, { t = 100, acteur = 1 })
check("retirer demande confirmation", rr.statut == "confirmation_requise" and #rr.effets == 0 and ea.attente[rr.jeton] ~= nil)
local jeton = rr.jeton
r = Admin.executer(ea, { type = "retirer", params = cmdR.params, confirmation = "Jfaux" }, { t = 110, acteur = 1 })
check("jeton inconnu", r.raison == "jeton_inconnu")
r = Admin.executer(ea, { type = "retirer", params = { joueur = 5, ressource = "Eclats", montant = 11 }, confirmation = jeton }, { t = 110, acteur = 1 })
check("confirmation différente", r.raison == "confirmation_differente")
local rc, eb = Admin.executer(ea, { type = "retirer", params = cmdR.params, confirmation = jeton }, { t = 150, acteur = 2 })
check("retirer confirmé", rc.statut == "execute" and rc.effets[1].type == "retirer" and rc.effets[1].montant == 10)
check("audit demande/confirmation", rc.entree.demandePar == 1 and rc.entree.confirmePar == 2 and eb.attente[jeton] == nil)
check("état précédent garde le jeton", ea.attente[jeton] ~= nil)
r = Admin.executer(eb, { type = "retirer", params = cmdR.params, confirmation = jeton }, { t = 151, acteur = 1 })
check("jeton à usage unique", r.raison == "jeton_inconnu")
r = Admin.executer(ea, { type = "retirer", params = cmdR.params, confirmation = jeton }, { t = 221, acteur = 1 })
check("jeton expiré à 121 s", r.raison == "jeton_expire")
r = Admin.executer(ea, { type = "retirer", params = cmdR.params, confirmation = jeton }, { t = 220, acteur = 1 })
check("jeton valide à 120 s", r.statut == "execute")
check("purge des jetons", Admin.purger(ea, 221).attente[jeton] == nil and Admin.purger(ea, 220).attente[jeton] ~= nil)

-- Confirmation par un autre admin obligatoire
do
	local eB = Admin.nouvelEtat({ admins = { 1, 2 }, confirmationAutreAdmin = true })
	local d, eB1 = Admin.executer(eB, cmdR, { t = 0, acteur = 1 })
	local m = Admin.executer(eB1, { type = "retirer", params = cmdR.params, confirmation = d.jeton }, { t = 5, acteur = 1 })
	check("même admin refusé", m.raison == "meme_admin")
	local o = Admin.executer(eB1, { type = "retirer", params = cmdR.params, confirmation = d.jeton }, { t = 5, acteur = 2 })
	check("autre admin accepté", o.statut == "execute")
end

-- Flags
local rf, ef = Admin.executer(e3, { type = "flag", params = { nom = "FEATURE_X", valeur = true } }, { t = 40, acteur = 1 })
check("flag changé", rf.statut == "execute" and ef.flags.FEATURE_X == true and e3.flags.FEATURE_X == false)
check("effet flag", rf.effets[1].avant == false and rf.effets[1].apres == true)
r = Admin.executer(ef, { type = "flag", params = { nom = "FEATURE_X", valeur = true } }, { t = 41, acteur = 1 })
check("flag inchangé", r.statut == "inchange" and #r.effets == 0)
r = Admin.executer(e3, { type = "flag", params = { nom = "trade", valeur = true } }, { t = 41, acteur = 1 })
check("nom de flag invalide", r.raison == "parametres" and contient(r.details, "nom:format"))
r = Admin.executer(e3, { type = "flag", params = { nom = "FEATURE_X", valeur = {} } }, { t = 41, acteur = 1 })
check("valeur de flag invalide", r.raison == "parametres" and contient(r.details, "valeur:type"))
local rt, et = Admin.executer(e3, { type = "flag", params = { nom = "TRADE_ENABLED", valeur = false } }, { t = 42, acteur = 1 })
check("TRADE_ENABLED dangereux", rt.statut == "confirmation_requise" and et.flags.TRADE_ENABLED == nil)
local rt2, et2 = Admin.executer(et, { type = "flag", params = { nom = "TRADE_ENABLED", valeur = false }, confirmation = rt.jeton }, { t = 43, acteur = 2 })
check("TRADE_ENABLED coupé après confirmation", rt2.statut == "execute" and et2.flags.TRADE_ENABLED == false)

-- Fête « Frappe de l'Admin »
local rfe, efe = Admin.executer(e3, { type = "fete", params = { multiplicateur = 2, duree = 600 } }, { t = 1000, acteur = 1 })
check("fête lancée", rfe.statut == "execute" and rfe.effets[1].nom == "Frappe de l'Admin" and rfe.effets[1].debut == 1000 and rfe.effets[1].fin == 1600 and rfe.effets[1].multiplicateur == 2)
check("fête active", Admin.feteActive(efe, 1599) ~= nil and Admin.feteActive(efe, 1600) == nil and Admin.feteActive(e3, 1000) == nil)
r = Admin.executer(efe, { type = "fete", params = { multiplicateur = 2, duree = 600 } }, { t = 1599, acteur = 1 })
check("fête en cours", r.raison == "fete_en_cours")
r = Admin.executer(efe, { type = "fete", params = { multiplicateur = 2, duree = 600 } }, { t = 1600, acteur = 1 })
check("fête relancée à la fin", r.statut == "execute")
r = Admin.executer(e3, { type = "fete", params = { multiplicateur = 4, duree = 600 } }, { t = 0, acteur = 1 })
check("fête x4 dangereuse", r.statut == "confirmation_requise")
r = Admin.executer(e3, { type = "fete", params = { multiplicateur = 2, duree = 4000 } }, { t = 0, acteur = 1 })
check("fête longue dangereuse", r.statut == "confirmation_requise")
r = Admin.executer(e3, { type = "fete", params = { multiplicateur = 6, duree = 600 } }, { t = 0, acteur = 1 })
check("fête x6 refusée", r.raison == "parametres" and contient(r.details, "multiplicateur:bornes"))
r = Admin.executer(e3, { type = "fete", params = { multiplicateur = 2, duree = 30 } }, { t = 0, acteur = 1 })
check("fête trop courte", r.raison == "parametres" and contient(r.details, "duree:bornes"))

-- Restauration de profil
local ctxV = { t = 50, acteur = 1, versions = { [5] = { 1, 2 } } }
r = Admin.executer(e3, { type = "restaurer", params = { joueur = 5, version = 3, motif = "corruption" } }, ctxV)
check("version inconnue", r.raison == "version_inconnue")
r = Admin.executer(e3, { type = "restaurer", params = { joueur = 5, version = 2 } }, ctxV)
check("motif obligatoire", r.raison == "parametres" and contient(r.details, "motif:manquant"))
local rp, ep = Admin.executer(e3, { type = "restaurer", params = { joueur = 5, version = 2, motif = "corruption" } }, ctxV)
check("restaurer demande confirmation", rp.statut == "confirmation_requise")
local rp2, ep2 = Admin.executer(ep, { type = "restaurer", params = { joueur = 5, version = 2, motif = "corruption" }, confirmation = rp.jeton }, { t = 60, acteur = 2 })
check("restaurer confirmé", rp2.statut == "execute" and rp2.effets[1].type == "restaurer_profil" and rp2.effets[1].version == 2)

-- Journal append-only et intégrité
local okJ = Admin.verifierJournal(ep2.journal)
check("journal intègre", okJ)
local prefixe = true
for i = 1, #e3.journal do
	if not rawequal(ep2.journal[i], e3.journal[i]) then
		prefixe = false
	end
end
check("append-only (préfixe partagé)", prefixe and #ep2.journal == #e3.journal + 2)
check("chaînage", ep2.journal[2].precedent == ep2.journal[1].hash and ep2.journal[1].precedent == Admin.HASH_INITIAL)
do
	local falsifie = table.clone(ep2.journal)
	local modif = table.clone(falsifie[2])
	modif.statut = "refuse"
	falsifie[2] = modif
	local okF, idx = Admin.verifierJournal(falsifie)
	check("falsification détectée", not okF and idx == 2, idx)
	local tronque = table.clone(ep2.journal)
	table.remove(tronque, 1)
	local okT, idxT = Admin.verifierJournal(tronque)
	check("suppression détectée", not okT and idxT == 1)
end
if table.isfrozen then
	check("entrées gelées", table.isfrozen(ep2.journal[1]))
end
check("params du journal copiés", not rawequal(e2.journal[2].params, cmdC1.params) and e2.journal[2].params.montant == 100)

-- Déterminisme : même séquence => même empreinte finale
do
	local function rejouer()
		local s = Admin.nouvelEtat({ admins = { 1 } })
		local _, s1 = Admin.executer(s, { type = "accorder", params = { joueur = 3, ressource = "Jetons", montant = 7 } }, { t = 1, acteur = 1 })
		local d, s2 = Admin.executer(s1, { type = "retirer", params = { joueur = 3, ressource = "Jetons", montant = 7 } }, { t = 2, acteur = 1 })
		local _, s3 = Admin.executer(s2, { type = "retirer", params = { joueur = 3, ressource = "Jetons", montant = 7 }, confirmation = d.jeton }, { t = 3, acteur = 1 })
		return s3.journal[#s3.journal].hash, d.jeton
	end
	local h1, j1 = rejouer()
	local h2, j2 = rejouer()
	check("empreinte déterministe", h1 == h2 and j1 == j2 and #h1 == 8)
end
check("empreinte FNV-1a vide", Admin.empreinte("") == "811c9dc5")
check("empreinte FNV-1a « a »", Admin.empreinte("a") == "e40c292c")

print(("Analytique : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then
	error("tests en échec")
end
