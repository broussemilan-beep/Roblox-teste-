local Profil, Migrations = LOADED.Profil, LOADED.Migrations

local passed, failed = 0, 0
local function check(name, cond, info)
	if cond then
		passed += 1
	else
		failed += 1
		print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or ""))
	end
end

---------------------------------------------------------------------------
-- Outils de test
---------------------------------------------------------------------------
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
	for k, x in pairs(a) do
		if not egal(x, b[k]) then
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

local function sansMeta(p)
	local r = copie(p)
	r.session = nil
	r.rev = nil
	r.vuLe = nil
	return r
end

-- Faux DataStore : un « backend » partagé, plusieurs « serveurs » qui y accèdent.
-- Latence nulle. Simule : échec transitoire (erreur lancée), échec APRÈS écriture,
-- transformation rejouée (comme UpdateAsync en cas de conflit), écriture concurrente
-- intercalée entre la lecture et la validation, et détecte toute mutation de l'entrée.
local function nouveauBackend()
	return {
		donnees = {},
		ecritures = 0,
		appels = 0,
		echecsRestants = 0,
		echecApresEcriture = false,
		rejouerTransfo = false,
		intercaler = nil,
		mutations = 0,
	}
end

local function serveur(backend)
	local s = {}
	function s:UpdateAsync(cle, transfo)
		backend.appels += 1
		if backend.echecsRestants > 0 then
			backend.echecsRestants -= 1
			error("DataStore indisponible (échec simulé)")
		end
		local stocke = backend.donnees[cle]
		local entree = copie(stocke)
		local sortie = transfo(entree)
		if not egal(entree, stocke) then
			backend.mutations += 1
		end
		if backend.intercaler then
			local f = backend.intercaler
			backend.intercaler = nil
			f() -- un autre serveur écrit pendant notre transformation
			stocke = backend.donnees[cle]
			entree = copie(stocke)
			sortie = transfo(entree) -- UpdateAsync rejoue sur la valeur fraîche
			if not egal(entree, stocke) then
				backend.mutations += 1
			end
		end
		if backend.rejouerTransfo then
			local entree2 = copie(stocke)
			sortie = transfo(entree2)
			if not egal(entree2, stocke) then
				backend.mutations += 1
			end
		end
		if sortie == nil then
			return nil
		end
		backend.donnees[cle] = copie(sortie)
		backend.ecritures += 1
		if backend.echecApresEcriture then
			backend.echecApresEcriture = false
			error("délai dépassé après écriture (simulé)")
		end
		return copie(sortie)
	end
	return s
end

local function ex(uuid, extra)
	local e = {
		uuid = uuid,
		coupId = "uppercut",
		rang = "rare",
		variante = "normale",
		puissance = 125.5,
		tier = 2,
		relances = 1,
		banniere = "b1",
		zoneOrigine = 3,
		source = "lancer",
		origine = "drop",
		paye = false,
		lie = false,
		recuLe = 10,
		nonEchangeableJusqua = 0,
		favori = false,
	}
	for k, v in pairs(extra or {}) do
		e[k] = v
	end
	return e
end

local function noyau(uuid, extra)
	local n = {
		uuid = uuid,
		zone = 4,
		rang = "epique",
		banniere = "b1",
		source = "boss",
		origine = "drop",
		paye = false,
		obtenuLe = 20,
		scelle = { coupId = "crochet", variante = "or", puissance = 900 },
		reductionS = 0,
	}
	for k, v in pairs(extra or {}) do
		n[k] = v
	end
	return n
end

local CLE = Profil.cle(1)

---------------------------------------------------------------------------
-- 1. Profil vierge
---------------------------------------------------------------------------
do
	local p = Profil.nouveau(1000)
	check("nouveau v=1", p.v == 1)
	check("nouveau rev=0", p.rev == 0)
	check("nouveau dates", p.creeLe == 1000 and p.vuLe == 1000 and p.tempsJeuS == 0)
	check("nouveau sans session", p.session == nil)
	check("nouveau incubateurs 3", p.incubateurs == 3)
	check("nouveau ress", type(p.ress.evt) == "table" and p.ress.jetons_combat == 0 and p.ress.sabliers == 0)
	check("nouveau prog", p.prog.zoneMax == 1 and p.prog.force == 0 and p.prog.eclipse == 0)
	local q = Profil.nouveau(1000)
	check("nouveau tables distinctes", p ~= q and p.coups ~= q.coups and egal(p, q))
	check("cle j_<userId>", Profil.cle(42) == "j_42")
	check("valider vierge", Profil.valider(p) == true)
end

---------------------------------------------------------------------------
-- 2. Aller-retour sans perte
---------------------------------------------------------------------------
do
	local b = nouveauBackend()
	local sA, sB = serveur(b), serveur(b)
	local p, code = Profil.charger(sA, CLE, "JOB_A", 100)
	check("AR charge nouveau", p ~= nil and code == "OK", code)
	check("AR verrou posé", p and p.session and p.session.job == "JOB_A" and p.session.t == 100)
	check("AR une écriture au verrou", b.ecritures == 1)
	local p1 = assert(Profil.ajouterExemplaire(p, ex("u-1"), 110))
	local p2 = assert(Profil.ajouterExemplaire(
		p1,
		ex("u-2", {
			rang = "mythique",
			variante = "arc_en_ciel",
			paye = true,
			origine = "robux",
			source = "robux",
			serie = 7,
			favori = true,
		}),
		111
	))
	local p3 = assert(Profil.ajouterNoyau(p2, noyau("n-1"), 112))
	local p4 = copie(p3)
	p4.ress.eclats = 12345
	p4.ress.evt.halloween = 3
	p4.prog.force = 1e15
	p4.quetes.liste = { { id = "q1", n = 2 } }
	p4.antiTriche.drapeaux = { "vitesse" }
	p4.params.sons = false
	p4.equipes = { "u-1", "u-2" }
	local avant = copie(p4)
	local s1, c1 = Profil.sauvegarder(sA, CLE, p4, "JOB_A", 160)
	check("AR sauvegarde OK", s1 ~= nil and c1 == "OK", c1)
	check("AR rev +1", s1 and s1.rev == 1)
	check("AR session rafraîchie", s1 and s1.session.t == 160 and s1.vuLe == 160)
	check("AR entrée non modifiée", egal(p4, avant))
	local l, cl = Profil.liberer(sA, CLE, s1, "JOB_A", 170)
	check("AR libération", l ~= nil and cl == "OK" and l.session == nil and l.rev == 2, cl)
	check("AR stocké sans session", b.donnees[CLE].session == nil)
	local r, cr = Profil.charger(sB, CLE, "JOB_B", 171)
	check("AR rechargé par B", r ~= nil and cr == "OK", cr)
	check("AR aucune perte", r and egal(sansMeta(r), sansMeta(p4)))
	check("AR rev conservé", r and r.rev == 2)
	check("AR série et scellé", r and r.coups["u-2"].serie == 7 and r.noyaux["n-1"].scelle.puissance == 900)
	check("AR paye/origine", r and r.coups["u-2"].paye == true and r.coups["u-2"].origine == "robux")
	check("AR transformations pures", b.mutations == 0, b.mutations)
	check("AR sauvegarde clé absente", select(2, Profil.sauvegarder(sA, "j_vide", p4, "JOB_A", 1)) == "PROFIL_ABSENT")
end

---------------------------------------------------------------------------
-- 3. Migrations
---------------------------------------------------------------------------
do
	local v0 = {
		userId = 77,
		creeLe = 50,
		force = 1234,
		pieces = 99,
		zone = 5,
		renaissances = 2,
		tuto = 3,
		coups = {
			{ coupId = "jab", rang = "commun", variante = "normale", puissance = 10 },
			{ coupId = "crochet", rang = "legendaire", variante = "givre", puissance = 5000, favori = true },
			{ coupId = "", rang = "rare" },
		},
		recus = { "R1", "R2" },
	}
	local avant = copie(v0)
	local m, err = Migrations.migrer(v0, 1)
	check("mig OK", m ~= nil and err == nil, err)
	check("mig v=1", m and m.v == 1)
	check("mig prog", m and m.prog.force == 1234 and m.prog.pieces == 99 and m.prog.zoneMax == 5 and m.prog.zoneActive == 5)
	check("mig renaissances/tuto/creeLe", m and m.prog.renaissances == 2 and m.tuto == 3 and m.creeLe == 50)
	check("mig 2 coups", m and Profil.compter(m.coups) == 2)
	check("mig uuid déterministe", m and m.coups["v0-77-1"] and m.coups["v0-77-1"].coupId == "jab")
	local c2 = m and m.coups["v0-77-2"]
	check("mig coup 2", c2 and c2.rang == "legendaire" and c2.variante == "givre" and c2.favori == true)
	check("mig origine/paye", c2 and c2.origine == "migration" and c2.paye == false)
	check("mig invalide signalé", m and m.antiTriche.drapeaux[1] == "migration_v0_coup_invalide_3")
	check("mig reçus conservés", m and egal(m.recus, { "R1", "R2" }))
	check("mig entrée intacte", egal(v0, avant))
	local m2 = Migrations.migrer(m, 1)
	check("mig idempotente", m2 ~= nil and m2 ~= m and egal(m2, m))
	check("mig v0 vide = nouveau(0)", egal(Migrations.migrer({}, 1), Profil.nouveau(0)))
	check("mig v=0 explicite", egal(Migrations.migrer({ v = 0 }, 1), Profil.nouveau(0)))
	local a, ea = Migrations.migrer({ v = 2 }, 1)
	check("mig VERSION_FUTURE", a == nil and ea == "VERSION_FUTURE")
	local b2, eb = Migrations.migrer(m, 2)
	check("mig MIGRATION_ABSENTE", b2 == nil and eb == "MIGRATION_ABSENTE")
	check("mig PROFIL_ABSENT", select(2, Migrations.migrer(nil, 1)) == "PROFIL_ABSENT")
	check("mig PROFIL_CORROMPU", select(2, Migrations.migrer({ v = "x" }, 1)) == "PROFIL_CORROMPU")
	check("mig cible par défaut", Migrations.CIBLE == 1 and Migrations.migrer({}).v == 1)
	check("mig profil valide", m and Profil.valider(m) == true)

	-- Chargement d'un profil v0 stocké
	local b = nouveauBackend()
	local sA = serveur(b)
	b.donnees[CLE] = copie(v0)
	local p, c = Profil.charger(sA, CLE, "JOB_A", 500)
	check("charge v0 sans migrer refusé", p == nil and c == "MIGRATION_REQUISE", c)
	check("charge v0 sans migrer : aucune écriture", b.ecritures == 0 and b.donnees[CLE].v == nil)
	p, c = Profil.charger(sA, CLE, "JOB_A", 500, { migrer = Migrations.migrer })
	check("charge v0 migré", p ~= nil and c == "OK" and p.v == 1 and p.prog.force == 1234, c)
	check("charge v0 : stocké en v1 verrouillé", b.donnees[CLE].v == 1 and b.donnees[CLE].session.job == "JOB_A")
	local s, cs = Profil.sauvegarder(sA, CLE, p, "JOB_A", 510)
	check("sauvegarde après migration", s ~= nil and cs == "OK" and s.rev == 1, cs)
	check("sauvegarde refuse profil v0 en mémoire", select(2, Profil.sauvegarder(sA, CLE, copie(v0), "JOB_A", 511)) == "PROFIL_INVALIDE")

	-- Version future : jamais écrasée
	local bf = nouveauBackend()
	local sf = serveur(bf)
	bf.donnees[CLE] = { v = 2, rev = 5, champFutur = true }
	local pf, cf = Profil.charger(sf, CLE, "JOB_A", 0, { migrer = Migrations.migrer })
	check("charge VERSION_FUTURE", pf == nil and cf == "VERSION_FUTURE", cf)
	check("VERSION_FUTURE : aucune écriture", bf.ecritures == 0 and bf.donnees[CLE].champFutur == true)
	bf.donnees[CLE] = { v = 2, rev = 0, session = { job = "JOB_A", t = 0 } }
	local zf, czf = Profil.sauvegarder(sf, CLE, Profil.nouveau(0), "JOB_A", 10)
	check("sauvegarde sur version future refusée", zf == nil and czf == "VERSION_FUTURE", czf)
	check("version future intacte", bf.donnees[CLE].v == 2 and bf.ecritures == 0)
	bf.donnees[CLE] = { v = "abc" }
	check("charge corrompu", select(2, Profil.charger(sf, CLE, "JOB_A", 0)) == "PROFIL_CORROMPU")
end

---------------------------------------------------------------------------
-- 4. Verrou de session : refus, expiration, verrou perdu
---------------------------------------------------------------------------
do
	-- transformation pure
	local v = Profil.verrouiller(nil, "J", 5)
	check("verrouiller nil crée", v and v.v == 1 and v.session.job == "J" and v.session.t == 5)
	local ancien = { v = 1, rev = 3, session = { job = "AUTRE", t = 0 } }
	local snap = copie(ancien)
	check("verrouiller refus à 599", Profil.verrouiller(ancien, "J", 599) == nil)
	check("verrouiller refus à t égal", Profil.verrouiller(ancien, "J", 0) == nil)
	check("verrouiller horloge en retard refusée", Profil.verrouiller(ancien, "J", -10) == nil)
	local v600 = Profil.verrouiller(ancien, "J", 600)
	check("verrouiller repris à 600", v600 and v600.session.job == "J" and v600.rev == 3)
	check("verrouiller entrée intacte", egal(ancien, snap))
	check("verrou t illisible = périmé", Profil.verrouiller({ v = 1, session = { job = "X", t = "?" } }, "J", 1) ~= nil)

	local b = nouveauBackend()
	local sA, sB = serveur(b), serveur(b)
	local pA = Profil.charger(sA, CLE, "JOB_A", 1000)
	check("A verrouille", pA ~= nil)
	local pB, cB = Profil.charger(sB, CLE, "JOB_B", 1599)
	check("B refusé à +599", pB == nil and cB == "VERROU_REFUSE", cB)
	check("refus : aucune écriture", b.ecritures == 1 and b.donnees[CLE].session.job == "JOB_A")
	local pA2, cA2 = Profil.charger(sA, CLE, "JOB_A", 1200)
	check("même job recharge", pA2 ~= nil and cA2 == "OK", cA2)
	local sA2 = Profil.sauvegarder(sA, CLE, pA2, "JOB_A", 1500)
	check("sauvegarde rafraîchit t", sA2 and sA2.session.t == 1500 and b.donnees[CLE].session.t == 1500)
	check("B refusé à 2099 (t rafraîchi)", select(2, Profil.charger(sB, CLE, "JOB_B", 2099)) == "VERROU_REFUSE")
	-- A plante sans libérer : expiration
	local pB2, cB2 = Profil.charger(sB, CLE, "JOB_B", 2100)
	check("B reprend après expiration", pB2 ~= nil and cB2 == "OK" and pB2.session.job == "JOB_B", cB2)
	check("B garde les données de A", pB2 and pB2.rev == 1)
	-- A « zombie » tente d'écrire
	local ecr = b.ecritures
	local z, cz = Profil.sauvegarder(sA, CLE, sA2, "JOB_A", 2101)
	check("zombie : VERROU_PERDU", z == nil and cz == "VERROU_PERDU", cz)
	check("zombie : rien écrit", b.ecritures == ecr and b.donnees[CLE].session.job == "JOB_B")
	check("zombie : libération refusée", select(2, Profil.liberer(sA, CLE, sA2, "JOB_A", 2102)) == "VERROU_PERDU")
	local sB3, cB3 = Profil.sauvegarder(sB, CLE, pB2, "JOB_B", 2150)
	check("B sauvegarde", sB3 ~= nil and cB3 == "OK" and sB3.rev == 2, cB3)
	-- après libération, reprise immédiate
	Profil.liberer(sB, CLE, sB3, "JOB_B", 2160)
	check("reprise immédiate après libération", select(2, Profil.charger(sA, CLE, "JOB_A", 2160)) == "OK")
	check("job invalide", select(2, Profil.charger(sA, CLE, "", 1)) == "JOB_INVALIDE")

	-- politique de réessai : 3 s, 10 fois, puis expulsion
	local d0, a0 = Profil.decisionReessaiVerrou(1)
	check("réessai 1", d0 == "reessayer" and a0 == 3)
	check("réessai 10", Profil.decisionReessaiVerrou(10) == "reessayer")
	check("expulsion 11", Profil.decisionReessaiVerrou(11) == "expulser")
	check("transformations pures (verrou)", b.mutations == 0, b.mutations)
end

---------------------------------------------------------------------------
-- 5. Deux serveurs concurrents (écriture intercalée, transformation rejouée)
---------------------------------------------------------------------------
do
	local b = nouveauBackend()
	local sA, sB = serveur(b), serveur(b)
	local resB = {}
	b.intercaler = function()
		local p, c = Profil.charger(sB, CLE, "JOB_B", 10)
		resB = { p, c }
	end
	local pA, cA = Profil.charger(sA, CLE, "JOB_A", 10)
	check("concurrence : B gagne", resB[2] == "OK")
	check("concurrence : A refusé", pA == nil and cA == "VERROU_REFUSE", cA)
	check("concurrence : une seule écriture", b.ecritures == 1 and b.donnees[CLE].session.job == "JOB_B")

	b.rejouerTransfo = true
	local s, c = Profil.sauvegarder(sB, CLE, resB[1], "JOB_B", 20)
	check("transfo rejouée : rev +1 une seule fois", s ~= nil and c == "OK" and s.rev == 1, c)
	b.rejouerTransfo = false
	-- écriture externe (outil admin) : conflit de révision détecté
	b.donnees[CLE].rev = 7
	local z, cz = Profil.sauvegarder(sB, CLE, s, "JOB_B", 30)
	check("CONFLIT_REV", z == nil and cz == "CONFLIT_REV", cz)
	check("concurrence : pas de mutation", b.mutations == 0, b.mutations)
end

---------------------------------------------------------------------------
-- 6. Échecs transitoires
---------------------------------------------------------------------------
do
	local b = nouveauBackend()
	local s = serveur(b)
	b.echecsRestants = 2
	local p, c = Profil.charger(s, CLE, "JOB_A", 0)
	check("2 échecs puis succès", p ~= nil and c == "OK" and b.appels == 3, c)
	local b2 = nouveauBackend()
	local s2 = serveur(b2)
	b2.echecsRestants = 3
	local p2, c2 = Profil.charger(s2, CLE, "JOB_A", 0)
	check("3 échecs : ERREUR_STORE", p2 == nil and c2 == "ERREUR_STORE", c2)
	b2.echecsRestants = 1
	check("essais=1", select(2, Profil.charger(s2, CLE, "JOB_A", 0, { essais = 1 })) == "ERREUR_STORE")
	local attentes = {}
	b2.echecsRestants = 2
	Profil.charger(s2, CLE, "JOB_A", 0, { attendre = function(i)
		table.insert(attentes, i)
	end })
	check("attente injectée entre essais", egal(attentes, { 1, 2 }))

	local p1 = assert(Profil.ajouterExemplaire(p, ex("u-1"), 1))
	local snap = copie(p1)
	b.echecsRestants = 3
	local z, cz = Profil.sauvegarder(s, CLE, p1, "JOB_A", 5)
	check("sauvegarde échouée", z == nil and cz == "ERREUR_STORE", cz)
	check("stocké inchangé", b.donnees[CLE].coups["u-1"] == nil and b.donnees[CLE].rev == 0)
	check("mémoire inchangée", egal(p1, snap))
	local ok2 = Profil.sauvegarder(s, CLE, p1, "JOB_A", 6)
	check("sauvegarde après rétablissement", ok2 ~= nil and b.donnees[CLE].coups["u-1"] ~= nil)
end

---------------------------------------------------------------------------
-- 7. Pas de duplication (reçus Robux, opérations)
---------------------------------------------------------------------------
do
	local b = nouveauBackend()
	local sA, sB = serveur(b), serveur(b)
	local compteurGuid = 0
	-- effet d'achat : nouvel uuid à chaque appel (comme GenerateGUID)
	local function effet(pr)
		compteurGuid += 1
		return Profil.ajouterExemplaire(
			pr,
			ex("achat-" .. compteurGuid, { origine = "robux", source = "robux", paye = true }),
			5
		)
	end
	local p = Profil.charger(sA, CLE, "JOB_A", 0)
	-- A crédite en mémoire puis PLANTE avant la sauvegarde
	local credite = Profil.ajouterRecu(assert(effet(p)), "P-1")
	check("crédit en mémoire", Profil.compter(credite.coups) == 1 and Profil.recuTraite(credite, "P-1"))
	check("rien d'écrit avant sauvegarde", Profil.compter(b.donnees[CLE].coups) == 0)
	-- Roblox rejoue le reçu sur B après expiration du verrou de A
	local pB = Profil.charger(sB, CLE, "JOB_B", 600)
	local d1, pB2, c1 = Profil.traiterRecu(sB, CLE, pB, "JOB_B", 601, "P-1", effet)
	check("rejeu crédité une fois", d1 == "PurchaseGranted" and c1 == "OK", c1)
	check("stocké : 1 exemplaire + reçu", Profil.compter(b.donnees[CLE].coups) == 1 and Profil.recuTraite(b.donnees[CLE], "P-1"))
	local ecr = b.ecritures
	local d2, pB3, c2 = Profil.traiterRecu(sB, CLE, pB2, "JOB_B", 602, "P-1", effet)
	check("2e rejeu : déjà donné", d2 == "PurchaseGranted" and c2 == "DEJA_DONNE", c2)
	check("2e rejeu : pas d'écriture ni crédit", b.ecritures == ecr and Profil.compter(pB3.coups) == 1)
	-- B plante APRÈS la sauvegarde, avant de répondre : rejeu ailleurs
	local pC = Profil.charger(sA, CLE, "JOB_C", 1300)
	local d3, _, c3 = Profil.traiterRecu(sA, CLE, pC, "JOB_C", 1301, "P-1", effet)
	check("rejeu après crash post-sauvegarde", d3 == "PurchaseGranted" and c3 == "DEJA_DONNE", c3)
	check("toujours 1 exemplaire", Profil.compter(b.donnees[CLE].coups) == 1)

	-- Sauvegarde en échec : NotProcessedYet, mémoire intacte, puis succès unique
	local avant = copie(pC)
	b.echecsRestants = 3
	local d4, pC2, c4 = Profil.traiterRecu(sA, CLE, pC, "JOB_C", 1310, "P-2", effet)
	check("échec sauvegarde : NotProcessedYet", d4 == "NotProcessedYet" and c4 == "ERREUR_STORE", c4)
	check("échec sauvegarde : profil inchangé", egal(pC2, avant) and egal(pC, avant))
	local d5, pC3 = Profil.traiterRecu(sA, CLE, pC2, "JOB_C", 1311, "P-2", effet)
	check("rejeu P-2 accordé", d5 == "PurchaseGranted")
	check("P-2 crédité une seule fois", Profil.compter(b.donnees[CLE].coups) == 2)

	-- Écriture réussie mais erreur renvoyée : le rev bloque le double crédit
	b.echecApresEcriture = true
	local d6, pC4, c6 = Profil.traiterRecu(sA, CLE, pC3, "JOB_C", 1320, "P-3", effet)
	check("écrit puis erreur : NotProcessedYet", d6 == "NotProcessedYet" and c6 == "CONFLIT_REV", c6)
	check("écrit puis erreur : 3 exemplaires stockés", Profil.compter(b.donnees[CLE].coups) == 3)
	local d7, _, c7 = Profil.traiterRecu(sA, CLE, pC4, "JOB_C", 1321, "P-3", effet)
	check("rejeu sur mémoire périmée refusé", d7 == "NotProcessedYet" and c7 == "CONFLIT_REV", c7)
	check("pas de 4e exemplaire", Profil.compter(b.donnees[CLE].coups) == 3)
	local pR = Profil.charger(sA, CLE, "JOB_C", 1322)
	local d8, _, c8 = Profil.traiterRecu(sA, CLE, pR, "JOB_C", 1323, "P-3", effet)
	check("après rechargement : déjà donné", d8 == "PurchaseGranted" and c8 == "DEJA_DONNE", c8)
	check("profil non chargé", Profil.traiterRecu(sA, CLE, nil, "JOB_C", 1, "P-9", effet) == "NotProcessedYet")
	check("reçu invalide", select(3, Profil.traiterRecu(sA, CLE, pR, "JOB_C", 1, "", effet)) == "RECU_INVALIDE")
	check("pas de mutation (achats)", b.mutations == 0, b.mutations)

	-- Opérations d'échange / boîte : idempotence
	local p0 = Profil.nouveau(0)
	local function recevoir(pr)
		return Profil.ajouterExemplaire(pr, ex("t-1", { origine = "echange" }), 1)
	end
	local a, ca = Profil.appliquerOperation(p0, "trade-9", recevoir)
	check("op appliquée", a ~= nil and ca == "OK" and a.coups["t-1"] ~= nil and Profil.opAppliquee(a, "trade-9"))
	local a2, ca2 = Profil.appliquerOperation(a, "trade-9", recevoir)
	check("op rejouée ignorée", ca2 == "DEJA_APPLIQUE" and egal(a2, a) and a2 ~= a)
	local f, cf = Profil.appliquerOperation(p0, "trade-10", function()
		return nil, "OBJET_ABSENT"
	end)
	check("op en échec non marquée", f == nil and cf == "OBJET_ABSENT")
	check("op id invalide", select(2, Profil.appliquerOperation(p0, "", recevoir)) == "OP_INVALIDE")
	check("entrée op intacte", egal(p0, Profil.nouveau(0)))
	check("doublon uuid refusé", select(2, Profil.ajouterExemplaire(a, ex("t-1"), 2)) == "DOUBLON_UUID")
end

---------------------------------------------------------------------------
-- 8. Inventaire : validation, plafonds, retrait
---------------------------------------------------------------------------
do
	local p = Profil.nouveau(0)
	local snap = copie(p)
	local e1 = ex("x")
	e1.paye = nil
	check("paye absent", select(2, Profil.ajouterExemplaire(p, e1, 0)) == "PAYE_INVALIDE")
	check("paye non booléen", select(2, Profil.ajouterExemplaire(p, ex("x", { paye = "oui" }), 0)) == "PAYE_INVALIDE")
	check("origine invalide", select(2, Profil.ajouterExemplaire(p, ex("x", { origine = "vol" }), 0)) == "ORIGINE_INVALIDE")
	local e2 = ex("x")
	e2.origine = nil
	check("origine absente", select(2, Profil.ajouterExemplaire(p, e2, 0)) == "ORIGINE_INVALIDE")
	check("robux non payé", select(2, Profil.ajouterExemplaire(p, ex("x", { origine = "robux", source = "robux" }), 0)) == "PAYE_INCOHERENT")
	check("source robux non payée", select(2, Profil.ajouterExemplaire(p, ex("x", { source = "robux" }), 0)) == "PAYE_INCOHERENT")
	check("rang invalide", select(2, Profil.ajouterExemplaire(p, ex("x", { rang = "ultime" }), 0)) == "RANG_INVALIDE")
	check("variante invalide", select(2, Profil.ajouterExemplaire(p, ex("x", { variante = "rouge" }), 0)) == "VARIANTE_INVALIDE")
	check("puissance négative", select(2, Profil.ajouterExemplaire(p, ex("x", { puissance = -1 }), 0)) == "PUISSANCE_INVALIDE")
	check("puissance NaN", select(2, Profil.ajouterExemplaire(p, ex("x", { puissance = 0 / 0 }), 0)) == "PUISSANCE_INVALIDE")
	check("source invalide", select(2, Profil.ajouterExemplaire(p, ex("x", { source = "magie" }), 0)) == "SOURCE_INVALIDE")
	check("uuid vide", select(2, Profil.ajouterExemplaire(p, ex(""), 0)) == "UUID_INVALIDE")
	check("pas un exemplaire", select(2, Profil.ajouterExemplaire(p, 5, 0)) == "EX_INVALIDE")
	check("entrée intacte après refus", egal(p, snap))
	local minimal = {
		uuid = "m",
		coupId = "jab",
		rang = "commun",
		variante = "normale",
		puissance = 0,
		source = "quete",
		origine = "boite",
		paye = false,
	}
	local pm = assert(Profil.ajouterExemplaire(p, minimal, 77))
	local em = pm.coups.m
	check("valeurs par défaut", em.tier == 1 and em.relances == 0 and em.recuLe == 77 and em.lie == false and em.favori == false)
	check("ajout pur", Profil.compter(p.coups) == 0 and egal(p, snap))

	-- plafond 2 000
	local big = Profil.nouveau(0)
	for i = 1, 2000 do
		big.coups["c" .. i] = ex("c" .. i)
	end
	check("plafond 2000", select(2, Profil.ajouterExemplaire(big, ex("c2001"), 0)) == "PLAFOND_COUPS")
	local big2 = copie(big)
	big2.coups.c1 = nil
	check("1999 + 1 accepté", Profil.ajouterExemplaire(big2, ex("c2001"), 0) ~= nil)
	local trop = copie(big)
	trop.coups.extra = ex("extra")
	local bS = nouveauBackend()
	check("sauvegarde > plafond refusée", select(2, Profil.sauvegarder(serveur(bS), CLE, trop, "J", 0)) == "PLAFOND_COUPS")
	check("aucun appel store si invalide", bS.appels == 0)

	-- retrait
	local q = assert(Profil.ajouterExemplaire(p, ex("r1"), 0))
	q = assert(Profil.ajouterExemplaire(q, ex("r2"), 0))
	q = copie(q)
	q.equipes = { "r1", "r2" }
	local qs = copie(q)
	local q2, retire = Profil.retirerExemplaire(q, "r1")
	check("retrait", q2 and q2.coups.r1 == nil and retire.uuid == "r1")
	check("retrait des équipes", q2 and egal(q2.equipes, { "r2" }))
	check("retrait pur", egal(q, qs))
	check("retrait introuvable", select(2, Profil.retirerExemplaire(q, "zz")) == "INTROUVABLE")

	-- Noyaux
	check("noyau scellé requis", select(2, Profil.ajouterNoyau(p, noyau("n", { scelle = { coupId = "x" } }), 0)) == "SCELLE_INVALIDE")
	check("noyau zone 0", select(2, Profil.ajouterNoyau(p, noyau("n", { zone = 0 }), 0)) == "ZONE_INVALIDE")
	check("noyau zone 31", select(2, Profil.ajouterNoyau(p, noyau("n", { zone = 31 }), 0)) == "ZONE_INVALIDE")
	check("noyau zone 30", Profil.ajouterNoyau(p, noyau("n", { zone = 30 }), 0) ~= nil)
	check("noyau robux non payé", select(2, Profil.ajouterNoyau(p, noyau("n", { origine = "robux", source = "robux" }), 0)) == "PAYE_INCOHERENT")
	check("noyau robux payé", Profil.ajouterNoyau(p, noyau("n", { origine = "robux", source = "robux", paye = true }), 0) ~= nil)
	local pn = p
	for i = 1, 60 do
		pn = assert(Profil.ajouterNoyau(pn, noyau("n" .. i), 0))
	end
	check("plafond 60 noyaux", select(2, Profil.ajouterNoyau(pn, noyau("n61"), 0)) == "PLAFOND_NOYAUX")
	check("noyau doublon", select(2, Profil.ajouterNoyau(pn, noyau("n1"), 0)) == "DOUBLON_UUID")
	local pn2, nr = Profil.retirerNoyau(pn, "n1")
	check("retrait noyau", pn2 and Profil.compter(pn2.noyaux) == 59 and nr.scelle.coupId == "crochet")
	check("retrait noyau introuvable", select(2, Profil.retirerNoyau(pn, "zz")) == "INTROUVABLE")

	-- vue client : scellé jamais répliqué
	local pv = copie(pn)
	pv.session = { job = "J", t = 1 }
	local vc = Profil.versClient(pv)
	check("client sans scellé", vc.noyaux.n1.scelle == nil and vc.session == nil)
	check("client : original intact", pv.noyaux.n1.scelle ~= nil and pv.session ~= nil)
end

---------------------------------------------------------------------------
-- 9. Listes bornées (reçus 100, opérations 200)
---------------------------------------------------------------------------
do
	local p = Profil.nouveau(0)
	for i = 1, 105 do
		p = Profil.ajouterRecu(p, "R" .. i)
	end
	check("reçus bornés à 100", #p.recus == 100)
	check("FIFO reçus", p.recus[1] == "R6" and p.recus[100] == "R105")
	check("ancien reçu oublié", not Profil.recuTraite(p, "R1") and Profil.recuTraite(p, "R105"))
	local p2 = Profil.ajouterRecu(p, "R50")
	check("reçu existant non dupliqué", #p2.recus == 100 and egal(p2.recus, p.recus))
	local o = Profil.nouveau(0)
	for i = 1, 205 do
		o = Profil.marquerOp(o, "op" .. i)
	end
	check("ops bornées à 200", #o.opsAppliquees == 200 and o.opsAppliquees[1] == "op6")
	check("op récente connue", Profil.opAppliquee(o, "op205") and not Profil.opAppliquee(o, "op5"))
end

print(("Profil : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then
	error("tests en échec")
end
