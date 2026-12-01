local Serveur, Events = LOADED.Serveur, LOADED.Events

local passed, failed = 0, 0
local function check(name, cond, info)
	if cond then
		passed += 1
	else
		failed += 1
		print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or ""))
	end
end

local function copie(t)
	local c = {}
	for k, v in pairs(t) do
		c[k] = v
	end
	return c
end

local function profilBase()
	return { force = 0, pieces = 0, palierEntr = 0, gradeLancement = 1, renaissances = 0, zone = 1, coups = {}, noyaux = {}, equipes = {}, recus = {} }
end

local function presets()
	local p1 = profilBase()
	p1.force = 500
	local p2 = profilBase()
	p2.force = 5000
	p2.coups = { { uuid = "a" }, { uuid = "b" }, { uuid = "c" }, { uuid = "d" } }
	p2.noyaux = { { uuid = "n1", fin = 50 } }
	return { p_1 = p1, p_2 = p2, p_3 = "panne" }
end

-- Banc : plateforme simulée + modules espions déterministes
local function nouveauBanc()
	local banc = {
		t = 0,
		flags = {},
		policyInfo = { aleatoire = true },
		policyErreur = false,
		dureeVol = 3,
		appels = { gain = {}, juger = {}, resoudre = {}, liberer = {}, sauvegarder = {} },
	}
	local store = { data = presets() }
	local mods = {}
	mods.Profil = {
		ACHAT_NON_TRAITE = "NotProcessedYet",
		cle = function(uid)
			return "p_" .. tostring(uid)
		end,
		nouveau = function()
			return profilBase()
		end,
		charger = function(st, cle)
			local d = st.data[cle]
			if d == "panne" then
				error("panne datastore")
			end
			return { ok = true, profil = d or profilBase() }
		end,
		sauvegarder = function(st, cle, p)
			table.insert(banc.appels.sauvegarder, cle)
			st.data[cle] = p
			return true
		end,
		liberer = function(st, cle, p)
			table.insert(banc.appels.liberer, cle)
			st.data[cle] = p
			return true
		end,
		retirerNoyau = function(p, uuid)
			local c = copie(p)
			local ns = {}
			for _, n in ipairs(p.noyaux) do
				if n.uuid ~= uuid then
					table.insert(ns, n)
				end
			end
			c.noyaux = ns
			return c
		end,
		ajouterExemplaire = function(p, ex)
			local c = copie(p)
			local cs = {}
			for i, x in ipairs(p.coups) do
				cs[i] = x
			end
			table.insert(cs, ex)
			c.coups = cs
			return c
		end,
	}
	mods.Incubation = {
		estMur = function(n, now)
			return now >= n.fin
		end,
		reveler = function(n)
			return { uuid = "ex-" .. n.uuid, coupId = "c1" }
		end,
		prixNoyau = function()
			return 49
		end,
	}
	mods.Renaissance = {
		disponible = function(p)
			return (p.force or 0) >= 1000
		end,
		appliquer = function(p)
			local c = copie(p)
			c.renaissances = p.renaissances + 1
			c.force = 0
			return c
		end,
		emplacementsCoups = function(n)
			return 3 + n
		end,
	}
	mods.Achats = {
		CATALOGUE = {},
		aPass = function()
			return false
		end,
		boostsActifs = function()
			return {}
		end,
		traiter = function(p, recu)
			if p.recus[recu.PurchaseId] then
				return "DejaTraite", p
			end
			local c = copie(p)
			c.recus = copie(p.recus)
			c.recus[recu.PurchaseId] = true
			c.pieces = p.pieces + 100
			return "Accorde", c
		end,
		reponseRoblox = function(d, okS)
			if d ~= "Refuse" and okS then
				return "PurchaseGranted"
			end
			return "NotProcessedYet"
		end,
	}
	mods.Politique = {
		pour = function(info)
			return { aleatoire = info ~= nil and info.aleatoire == true }
		end,
		peutAcheterNoyauPayant = function(pol)
			return pol.aleatoire
		end,
	}
	mods.Flags = {
		NOMS = {
			ENTRAINEMENT_ENABLED = true,
			LANCER_ENABLED = true,
			NOYAUX_ENABLED = true,
			COUPS_ENABLED = true,
			ACHATS_ENABLED = true,
			RENAISSANCE_ENABLED = true,
		},
		lire = function(cfg)
			return cfg
		end,
		actif = function(f, nom)
			return f[nom] ~= false
		end,
	}
	mods.Force = {
		forceParSeconde = function()
			return 10
		end,
		gainFrappes = function(n, dt, f)
			if n == 13 then
				error("boum")
			end
			table.insert(banc.appels.gain, { n = n, dt = dt, f = f })
			return math.min(n, math.floor(dt * 10 + 1e-9))
		end,
		coutPalier = function(k)
			return 100 * k
		end,
		coutGradeLancement = function(g)
			return 500 * g
		end,
		piecesParLancer = function()
			return 7
		end,
	}
	mods.Perfect = {
		juger = function(td, tc, tr, ping)
			table.insert(banc.appels.juger, { td = td, tc = tc, tr = tr, ping = ping })
			return { qualite = "perfect", ecart = 0.01, tRetenu = tc, accepte = true }
		end,
		niveauCharge = function()
			return 2
		end,
	}
	mods.Lancer = {
		resoudre = function(e)
			table.insert(banc.appels.resoudre, e)
			return { distance = 1234, bande = 3 }
		end,
		dureeVol = function()
			return banc.dureeVol
		end,
	}
	mods.AntiTriche = {
		nouveau = function()
			return { n = 0 }
		end,
		enregistrer = function(etat, ev)
			return { n = etat.n + 1, dernier = ev }
		end,
		suspicion = function()
			return 0
		end,
	}
	local plateforme = {
		now = function()
			return banc.t
		end,
		ping = function()
			return 0.1
		end,
		rng = Events.newRng(42),
		store = store,
		policy = function()
			if banc.policyErreur then
				error("PolicyService indisponible")
			end
			return banc.policyInfo
		end,
		flags = function()
			return banc.flags
		end,
		modules = mods,
		contenu = {},
	}
	banc.store = store
	return banc, Serveur.nouveau(plateforme)
end

local J1, J2, J3 = { UserId = 1 }, { UserId = 2 }, { UserId = 3 }

-- Constantes et outils purs ------------------------------------------------
do
	local R = Serveur.REMOTES
	check("debit Frappes 6/2", R.Frappes.capacite == 6 and R.Frappes.recharge == 2)
	check("debit DebutCharge 2/0,5", R.DebutCharge.capacite == 2 and R.DebutCharge.recharge == 0.5)
	check("debit Relache 2/0,4", R.Relache.capacite == 2 and R.Relache.recharge == 0.4)
	check("debit Renaissance 1/0,1", R.Renaissance.capacite == 1 and R.Renaissance.recharge == 0.1)
	check("debit Acheter 4/2", R.Acheter.capacite == 4 and R.Acheter.recharge == 2)
	check("delai lancers 2,5", Serveur.DELAI_ENTRE_LANCERS_S == 2.5)

	local s0 = Serveur.seauNouveau(2, 0)
	local ok1, s1 = Serveur.seauPrendre(s0, 2, 0.5, 0)
	check("seau : prise ok", ok1 and s1.jetons == 1)
	check("seau : pur (ancien intact)", s0.jetons == 2 and s1 ~= s0)
	local ok2, s2 = Serveur.seauPrendre(s1, 2, 0.5, 0)
	local ok3 = Serveur.seauPrendre(s2, 2, 0.5, 0)
	check("seau : rafale épuisée", ok2 and not ok3)
	local ok4 = Serveur.seauPrendre(s2, 2, 0.5, 2)
	check("seau : recharge après 2 s", ok4)
	local ok5 = Serveur.seauPrendre(s2, 2, 0.5, -100)
	check("seau : horloge qui recule ne recharge pas", not ok5)
	local ok6, s6 = Serveur.seauPrendre(nil, 3, 1, 5)
	check("seau : nil = plein", ok6 and s6.jetons == 2)

	check("valider Frappes ok", Serveur.valider("Frappes", { n = 20 }))
	check("valider Frappes 0", Serveur.valider("Frappes", { n = 0 }))
	check("valider Frappes 21", not Serveur.valider("Frappes", { n = 21 }))
	check("valider NaN", not Serveur.valider("Frappes", { n = 0 / 0 }))
	check("valider inf", not Serveur.valider("Relache", { tClient = math.huge }))
	check("valider -inf", not Serveur.valider("Relache", { tClient = -math.huge }))
	check("valider remote inconnu", not Serveur.valider("Pirate", {}))
	check("valider DebutCharge nil", Serveur.valider("DebutCharge", nil))
	check("valider chaine 64", Serveur.valider("OuvrirNoyau", { uuid = string.rep("x", 64) }))
	check("valider chaine 65", not Serveur.valider("OuvrirNoyau", { uuid = string.rep("x", 65) }))
	check("valider Equiper vide", Serveur.valider("Equiper", { uuids = {} }))
end

-- Arrivée / chargement --------------------------------------------------------
do
	local b, s = nouveauBanc()
	local r0 = s:traiter(J1, "Frappes", { n = 1 })
	check("avant arrivée : profil_non_charge", r0.code == "profil_non_charge" and r0.ok == false)
	local r1 = s:joueurArrive(J1)
	check("arrivée ok", r1.ok and r1.code == "ok" and r1.donnees.cle == "p_1")
	check("arrivée : profil lu dans le store", s:profil(J1).force == 500)
	check("double arrivée refusée", s:joueurArrive(J1).code == "deja_charge")
	check("remote inconnu", s:traiter(J1, "Teleporter", {}).code == "remote_inconnu")
	check("joueur invalide", s:traiter(nil, "Frappes", { n = 1 }).code == "joueur_invalide")
	local r3 = s:joueurArrive(J3)
	check("chargement en panne", not r3.ok and r3.code == "chargement_echoue")
	check("panne : remotes refusés", s:traiter(J3, "Frappes", { n = 1 }).code == "profil_non_charge")
	check("réponse structurée", type(r1.ok) == "boolean" and type(r1.code) == "string")
end

-- Frappes : temps serveur, plafonnement de dt ---------------------------------
do
	local b, s = nouveauBanc()
	local J = { UserId = 10 }
	s:joueurArrive(J)
	b.t = 0.5
	local r = s:traiter(J, "Frappes", { n = 5 })
	check("frappes ok", r.ok and r.donnees.gain == 5 and r.donnees.force == 5, r.code)
	check("frappes : dt serveur 0,5", b.appels.gain[1].dt == 0.5 and b.appels.gain[1].f == 10)
	b.t = 1.0
	r = s:traiter(J, "Frappes", { n = 20 })
	check("frappes plafonnées par le temps serveur", r.ok and r.donnees.gain == 5 and s:profil(J).force == 10)
	b.t = 100
	r = s:traiter(J, "Frappes", { n = 20 })
	check("dt plafonné à 2 s", b.appels.gain[3].dt == 2 and r.donnees.gain == 20 and s:profil(J).force == 30)
	b.t = 101
	r = s:traiter(J, "Frappes", { n = 0 })
	check("n = 0 accepté sans gain", r.ok and r.donnees.gain == 0 and s:profil(J).force == 30)
	b.t = 102
	local avant = s:profil(J)
	r = s:traiter(J, "Frappes", { n = 13 })
	check("erreur module -> erreur_interne", not r.ok and r.code == "erreur_interne")
	check("erreur : profil inchangé", s:profil(J) == avant and s:profil(J).force == 30)
	check("erreur journalisée", s:journaux()[#s:journaux()].code == "erreur_interne")
end

-- Validation des types : jamais de passage vers la logique ----------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J1)
	s:joueurArrive(J2)
	local invalides = {
		{ "Frappes", { n = 21 } },
		{ "Frappes", { n = -1 } },
		{ "Frappes", { n = 1.5 } },
		{ "Frappes", { n = 0 / 0 } },
		{ "Frappes", { n = math.huge } },
		{ "Frappes", { n = "5" } },
		{ "Frappes", { n = 5, force = 1e9 } },
		{ "Frappes", nil },
		{ "Frappes", "x" },
		{ "Frappes", { n = { 5 } } },
		{ "DebutCharge", { x = 1 } },
		{ "Relache", { tClient = 0 / 0 } },
		{ "Relache", { tClient = math.huge } },
		{ "Relache", { tClient = "1" } },
		{ "Relache", {} },
		{ "Relache", { tClient = 1, distance = 99999 } },
		{ "Relache", { tClient = 1, bande = 8 } },
		{ "OuvrirNoyau", { uuid = string.rep("x", 65) } },
		{ "OuvrirNoyau", { uuid = "" } },
		{ "OuvrirNoyau", { uuid = "n1", payant = "oui" } },
		{ "Placer", { uuid = "a", emplacement = 6 } },
		{ "Placer", { uuid = "a", emplacement = 0 } },
		{ "Equiper", { uuids = { "a", "b", "c", "d", "e", "f" } } },
		{ "Equiper", { uuids = { "a", 3 } } },
		{ "Equiper", { uuids = { [1] = "a", [3] = "b" } } },
		{ "Equiper", { uuids = { a = "x" } } },
		{ "Equiper", { uuids = { "a" }, extra = 1 } },
		{ "Acheter", { type = "robux" } },
		{ "Renaissance", { confirme = false } },
		{ "Renaissance", {} },
	}
	for i, cas in ipairs(invalides) do
		b.t += 20
		local joueur = (cas[1] == "Frappes" or cas[1] == "Relache") and J1 or J2
		local r = s:traiter(joueur, cas[1], cas[2])
		check("type_invalide #" .. i .. " " .. cas[1], not r.ok and r.code == "type_invalide", r.code)
	end
	check("aucune frappe transmise à Force", #b.appels.gain == 0)
	check("aucun relâché transmis à Perfect", #b.appels.juger == 0)
	check("aucun lancer résolu", #b.appels.resoudre == 0)
end

-- Débit ---------------------------------------------------------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J1)
	local oks = 0
	for _ = 1, 6 do
		if s:traiter(J1, "Frappes", { n = 1 }).ok then
			oks += 1
		end
	end
	check("rafale de 6 frappes", oks == 6)
	check("7e frappe : debit", s:traiter(J1, "Frappes", { n = 1 }).code == "debit")
	b.t = 0.5
	check("recharge 2/s : 1 jeton après 0,5 s", s:traiter(J1, "Frappes", { n = 1 }).ok)
	check("puis à nouveau debit", s:traiter(J1, "Frappes", { n = 1 }).code == "debit")
	check("seaux indépendants par remote", s:traiter(J1, "DebutCharge", {}).ok)
	s:joueurArrive(J2)
	check("seaux indépendants par joueur", s:traiter(J2, "Frappes", { n = 1 }).ok)
end

-- Ordre : débit AVANT validation du type --------------------------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J1)
	for _ = 1, 6 do
		s:traiter(J1, "Frappes", { n = 99 })
	end
	local r = s:traiter(J1, "Frappes", { n = 1 })
	check("charges invalides consomment le débit", r.code == "debit", r.code)
	check("aucune frappe créditée", #b.appels.gain == 0)
end

-- Ordre : flags AVANT débit ----------------------------------------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J1)
	b.flags = { ENTRAINEMENT_ENABLED = false }
	local tous = true
	for _ = 1, 10 do
		if s:traiter(J1, "Frappes", { n = 1 }).code ~= "desactive" then
			tous = false
		end
	end
	check("interrupteur coupé : desactive", tous)
	check("desactive avant type", s:traiter(J1, "Frappes", { n = 99 }).code == "desactive")
	b.flags = {}
	local oks = 0
	for _ = 1, 6 do
		if s:traiter(J1, "Frappes", { n = 1 }).ok then
			oks += 1
		end
	end
	check("refus desactive ne consomment pas de jetons", oks == 6)
	b.flags = { LANCER_ENABLED = false }
	check("autre interrupteur non affecté", s:traiter(J1, "DebutCharge", {}).code == "desactive")
end

-- Ordre : politique AVANT flags ------------------------------------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J2)
	b.policyInfo = { aleatoire = false }
	b.flags = { NOYAUX_ENABLED = false }
	check("politique avant flags", s:traiter(J2, "OuvrirNoyau", { uuid = "n1", payant = true }).code == "politique")
	b.policyInfo = { aleatoire = true }
	check("politique ok puis flags", s:traiter(J2, "OuvrirNoyau", { uuid = "n1", payant = true }).code == "desactive")
	b.flags = {}
	b.policyInfo = { aleatoire = false }
	for _ = 1, 10 do
		s:traiter(J2, "OuvrirNoyau", { uuid = "n1", payant = true })
	end
	local oks = 0
	for _ = 1, 4 do
		local r = s:traiter(J2, "OuvrirNoyau", { uuid = "n1" })
		if r.code == "pas_mur" then
			oks += 1
		end
	end
	check("refus politique sans jeton consommé ; gratuit permis", oks == 4)
	b.t = 10
	b.policyErreur = true
	check("PolicyService en panne : payant refusé", s:traiter(J2, "OuvrirNoyau", { uuid = "n1", payant = true }).code == "politique")
	check("PolicyService en panne : gratuit permis", s:traiter(J2, "OuvrirNoyau", { uuid = "n1" }).code == "pas_mur")
end

-- Boucle de lancer : Perfect.juger -> Lancer.resoudre, anti-triche ------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J1)
	b.t = 10
	check("début de charge", s:traiter(J1, "DebutCharge", {}).ok)
	b.t = 11
	local r = s:traiter(J1, "Relache", { tClient = 10.95 })
	check("relâché ok", r.ok, r.code)
	local jg = b.appels.juger[1]
	check("juger(tDebut, tClient, tRecu, ping)", jg and jg.td == 10 and jg.tc == 10.95 and jg.tr == 11 and jg.ping == 0.1)
	local e = b.appels.resoudre[1]
	check("resoudre : force du profil", e and e.force == 500 and e.gradeLancement == 1)
	check("resoudre : qualité serveur", e.qualite == "perfect" and e.niveauCharge == 2)
	check("resoudre : aucune donnée client", e.distance == nil and e.tClient == nil and e.bande == nil)
	check("résultat serveur", r.donnees.resultat.distance == 1234 and r.donnees.tRelache == 10.95)
	check("pièces créditées", s:profil(J1).pieces == 7 and r.donnees.pieces == 7)
	local etat = s:etat(J1)
	check("anti-triche enregistré", etat.anti.n == 1 and etat.anti.dernier.tClient == 10.95 and etat.anti.dernier.tRecu == 11)
	check("anti-triche : tolérance", math.abs(etat.anti.dernier.tolerance - 0.22) < 1e-9)
	b.t = 11.5
	check("relâché sans charge", s:traiter(J1, "Relache", { tClient = 11.4 }).code == "pas_de_charge")
	b.t = 12
	check("charge pendant le vol", s:traiter(J1, "DebutCharge", {}).code == "lancer_en_vol")
	b.t = 14.5
	check("charge après le vol", s:traiter(J1, "DebutCharge", {}).ok)
	-- Vol court pour le lancer suivant : la durée est lue au moment du relâché
	b.dureeVol = 0.5
	b.t = 15
	r = s:traiter(J1, "Relache", { tClient = 99 })
	check("tClient futur borné à tRecu", r.ok and r.donnees.tRelache == 15)
	check("anti-triche 2e relâché", s:etat(J1).anti.n == 2)
	check("fin de vol = tRecu + durée", r.donnees.finVol == 15.5)
	b.t = 15.6
	check("charge (vol court terminé)", s:traiter(J1, "DebutCharge", {}).ok)
	b.t = 16.2
	check("délai 2,5 s entre lancers", s:traiter(J1, "Relache", { tClient = 16.1 }).code == "trop_tot")
	check("trop_tot : non jugé", #b.appels.juger == 2 and s:etat(J1).anti.n == 2)
	check("trop_tot : pièces inchangées", s:profil(J1).pieces == 14)
	-- Seau Relache (2 / 0,4) après 16,2 s : ≈ 0,08 jeton ; à 19 s : ≈ 1,2 jeton.
	-- À 19 s, le délai de 2,5 s est écoulé : seule la charge consommée explique le refus.
	b.t = 16.5
	check("trop_tot : seau Relache vide juste après", s:traiter(J1, "Relache", { tClient = 16.4 }).code == "debit")
	b.t = 19
	check("trop_tot : la charge est consommée", s:traiter(J1, "Relache", { tClient = 18.9 }).code == "pas_de_charge")
end

-- Noyaux -------------------------------------------------------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J2)
	b.t = 10
	check("noyau pas mûr", s:traiter(J2, "OuvrirNoyau", { uuid = "n1" }).code == "pas_mur")
	b.t = 12
	check("noyau introuvable", s:traiter(J2, "OuvrirNoyau", { uuid = "zz" }).code == "introuvable")
	b.t = 20
	local r = s:traiter(J2, "OuvrirNoyau", { uuid = "n1", payant = true })
	check("payant : achat requis + prix", r.code == "achat_requis" and r.donnees.prix == 49)
	b.t = 60
	r = s:traiter(J2, "OuvrirNoyau", { uuid = "n1" })
	check("révélation ok", r.ok and r.donnees.exemplaire.uuid == "ex-n1")
	local p = s:profil(J2)
	check("noyau retiré", #p.noyaux == 0)
	check("exemplaire ajouté", #p.coups == 5 and p.coups[5].uuid == "ex-n1")
	b.t = 62
	check("idempotence : 2e ouverture introuvable", s:traiter(J2, "OuvrirNoyau", { uuid = "n1" }).code == "introuvable")
end

-- Coups : Equiper / Placer -----------------------------------------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J2)
	b.t = 100
	local r = s:traiter(J2, "Equiper", { uuids = { "a", "b" } })
	check("équiper ok", r.ok and s:profil(J2).equipes[1] == "a" and s:profil(J2).equipes[2] == "b")
	b.t = 103
	check("équiper doublon", s:traiter(J2, "Equiper", { uuids = { "a", "a" } }).code == "doublon")
	b.t = 106
	check("équiper non possédé", s:traiter(J2, "Equiper", { uuids = { "a", "z" } }).code == "non_possede")
	b.t = 109
	check("équiper : emplacements", s:traiter(J2, "Equiper", { uuids = { "a", "b", "c", "d" } }).code == "emplacements")
	check("équipement inchangé après refus", s:profil(J2).equipes[1] == "a")
	b.t = 112
	r = s:traiter(J2, "Placer", { uuid = "c", emplacement = 1 })
	local eq = s:profil(J2).equipes
	check("placer remplace", r.ok and eq[1] == "c" and eq[2] == "b")
	b.t = 115
	s:traiter(J2, "Placer", { uuid = "b", emplacement = 1 })
	eq = s:profil(J2).equipes
	check("placer déplace sans doublon", eq[1] == "b" and eq[2] == nil)
	b.t = 118
	check("placer hors emplacements", s:traiter(J2, "Placer", { uuid = "a", emplacement = 4 }).code == "emplacements")
	b.t = 121
	check("placer non possédé", s:traiter(J2, "Placer", { uuid = "q", emplacement = 1 }).code == "non_possede")
	b.t = 124
	check("déséquiper tout", s:traiter(J2, "Equiper", { uuids = {} }).ok and next(s:profil(J2).equipes) == nil)
end

-- Achats (pièces) et reçus Robux -------------------------------------------------
do
	local b, s = nouveauBanc()
	local J = { UserId = 20 }
	s:joueurArrive(J)
	check("palier : pièces insuffisantes", s:traiter(J, "Acheter", { type = "entr" }).code == "pieces_insuffisantes")
	local recu = { PlayerId = 20, PurchaseId = "r1", ProductId = 1 }
	check("reçu accordé", s:traiterRecu(recu) == "PurchaseGranted")
	check("reçu crédité et sauvegardé", s:profil(J).pieces == 100 and b.appels.sauvegarder[1] == "p_20")
	check("reçu rejoué : accordé", s:traiterRecu(recu) == "PurchaseGranted")
	check("idempotence : pas de double crédit", s:profil(J).pieces == 100)
	b.t = 1
	local r = s:traiter(J, "Acheter", { type = "entr" })
	check("achat palier", r.ok and s:profil(J).palierEntr == 1 and s:profil(J).pieces == 0)
	b.t = 2
	check("grade : pièces insuffisantes", s:traiter(J, "Acheter", { type = "lanc" }).code == "pieces_insuffisantes")
	check("reçu joueur absent", s:traiterRecu({ PlayerId = 99, PurchaseId = "x" }) == "NotProcessedYet")
	check("reçu invalide", s:traiterRecu(nil) == "NotProcessedYet")
end

-- Renaissance ----------------------------------------------------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J2)
	b.t = 5
	local r = s:traiter(J2, "Renaissance", { confirme = true })
	check("renaissance ok", r.ok and r.donnees.renaissances == 1 and s:profil(J2).force == 0)
	b.t = 6
	check("renaissance : débit 1/0,1", s:traiter(J2, "Renaissance", { confirme = true }).code == "debit")
	b.t = 16
	check("renaissance indisponible", s:traiter(J2, "Renaissance", { confirme = true }).code == "indisponible")
	b.t = 20
	check("emplacement débloqué par renaissance", s:traiter(J2, "Equiper", { uuids = { "a", "b", "c", "d" } }).ok)
end

-- Départ -----------------------------------------------------------------------
do
	local b, s = nouveauBanc()
	s:joueurArrive(J1)
	b.t = 1
	-- dt serveur = 1 s depuis l'arrivée : gain = min(5, 10) = 5 -> 500 + 5
	local rf = s:traiter(J1, "Frappes", { n = 5 })
	check("frappes avant départ", rf.ok and rf.donnees.gain == 5)
	local r = s:joueurPart(J1)
	check("départ ok", r.ok and b.appels.liberer[1] == "p_1")
	check("profil libéré écrit", b.store.data.p_1.force == 505, b.store.data.p_1.force)
	check("après départ : profil_non_charge", s:traiter(J1, "Frappes", { n = 1 }).code == "profil_non_charge")
	check("départ idempotent", s:joueurPart(J1).code == "absent")
	check("réarrivée possible", s:joueurArrive(J1).ok and s:profil(J1).force == 505)
end

-- Fumée avec les modules RÉELS (formes de réponse seulement) ----------------------
do
	local tr = 1000
	local ok, err = pcall(function()
		local reel = Serveur.nouveau({
			now = function()
				return tr
			end,
			ping = function()
				return 0.05
			end,
			rng = Events.newRng(7),
			store = nil,
			policy = function()
				return {}
			end,
			flags = nil,
		})
		local J = { UserId = 77 }
		local ra = reel:joueurArrive(J)
		check("réel : arrivée structurée", type(ra.ok) == "boolean" and type(ra.code) == "string")
		check("réel : type invalide", reel:traiter(J, "Frappes", { n = 999 }).code == "type_invalide")
		tr += 1
		local r2 = reel:traiter(J, "Frappes", { n = 3 })
		check("réel : frappes structurées", type(r2.ok) == "boolean" and type(r2.code) == "string")
		local r3 = reel:traiter(J, "Relache", { tClient = tr })
		local attendu = ra.ok and "pas_de_charge" or "profil_non_charge"
		check("réel : relâché sans charge", r3.code == attendu, r3.code)
		tr += 5
		local r4 = reel:traiter(J, "DebutCharge", {})
		tr += 0.8
		local r5 = reel:traiter(J, "Relache", { tClient = tr - 0.05 })
		check("réel : charge/relâché structurés", type(r4.ok) == "boolean" and type(r5.ok) == "boolean" and type(r5.code) == "string")
		if r5.ok then
			check("réel : résultat serveur présent", type(r5.donnees.resultat) == "table")
		end
		tr += 20
		local r6 = reel:traiter(J, "Acheter", { type = "entr" })
		local r7 = reel:traiter(J, "Renaissance", { confirme = true })
		check("réel : achat/renaissance structurés", type(r6.code) == "string" and type(r7.code) == "string")
		check("réel : reçu absent", reel:traiterRecu({ PlayerId = 5, PurchaseId = "z" }) == "NotProcessedYet")
	end)
	check("réel : aucune exception ne s'échappe", ok, err)
end

print(("Serveur : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then
	error("tests en échec")
end
