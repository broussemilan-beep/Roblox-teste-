local Profil, Achats = LOADED.Profil, LOADED.Achats

local passed, failed = 0, 0
local function check(name, cond, info)
	if cond then
		passed += 1
	else
		failed += 1
		print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or ""))
	end
end

-- Égalité profonde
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

local CAT = Achats.CATALOGUE
local PID = {}
for pid, prod in pairs(CAT) do
	PID[prod.id] = pid
end

local JOUEUR = 42
local function recu(id, nomProduit, joueur)
	local pid = PID[nomProduit]
	return { PurchaseId = id, ProductId = pid, PlayerId = joueur or JOUEUR, CurrencySpent = pid and CAT[pid].prix }
end

local function noyau(uuid, champs)
	local n = {
		uuid = uuid,
		zone = 1,
		rang = "rare",
		source = "lancer",
		origine = "drop",
		paye = false,
		scelle = { coupId = "c1", variante = "normale", puissance = 10 },
	}
	for k, v in pairs(champs or {}) do
		n[k] = v
	end
	return n
end

local AUTORISE = { aleatoirePayeAutorise = true, userId = JOUEUR }
local RESTREINT = { aleatoirePayeAutorise = false, userId = JOUEUR }
local T0 = 1000

---------------------------------------------------------------------------
-- 1. Catalogue et vecteurs chiffrés (AXE 06)
---------------------------------------------------------------------------
do
	check("catalogue par défaut valide", (Achats.validerCatalogue(CAT)))
	check("pass Force 149 R$ (C8)", CAT[PID.pass_force_x2].prix == 149)
	check("pass Pièces présent", CAT[PID.pass_pieces_x2] ~= nil and CAT[PID.pass_pieces_x2].pass == "pieces_x2")
	check("pack de départ 99 R$", CAT[PID.pack_depart].prix == 99)
	check("durée boost = 15 min = 900 s", Achats.DUREE_BOOST_S == 900)
	local mults = {}
	for _, prod in pairs(CAT) do
		if prod.type == "boost_chance_serveur" then
			mults[prod.mult] = (mults[prod.mult] or 0) + 1
			check("boost " .. prod.id .. " dure 900 s", prod.dureeS == 900)
			check("boost " .. prod.id .. " aléatoire payant", Achats.estAleatoirePaye(prod))
		end
		check("prix < 400 R$ (pas de confirmation supplémentaire) " .. prod.id, prod.prix < 400)
	end
	for _, m in ipairs({ 2, 4, 8, 16 }) do
		check("boost x" .. m .. " présent une fois", mults[m] == 1)
	end
	check("pack aléatoire payant (contient un Noyau)", Achats.estAleatoirePaye(CAT[PID.pack_depart]))
	check("pass non aléatoire", not Achats.estAleatoirePaye(CAT[PID.pass_force_x2]))
	check("ouverture non aléatoire", not Achats.estAleatoirePaye(CAT[PID.ouvrir_noyau]))
	check("champ absent = aléatoire (prudence)", Achats.estAleatoirePaye({ id = "x", type = "pass", pass = "force_x2" }))
	check("non-table = aléatoire", Achats.estAleatoirePaye(nil))

	local function code(cat)
		local ok, c = Achats.validerCatalogue(cat)
		return ok, c
	end
	local ok, c = code({ [1] = { id = "j", type = "pack", contenu = { jetons_combat = 100 } } })
	check("règle 2 : Jetons jamais vendus", not ok and c == "CONTENU_INTERDIT", c)
	ok, c = code({ [1] = { id = "e", type = "pack", contenu = { essence = 5 } } })
	check("règle 2 : Essence jamais vendue", not ok and c == "CONTENU_INTERDIT", c)
	ok, c = code({ [1] = { id = "b", type = "boost_chance_serveur", mult = 3 } })
	check("multiplicateur x3 refusé", not ok and c == "MULT_INVALIDE", c)
	ok, c = code({ [1] = { id = "b", type = "boost_chance_serveur", mult = 2, aleatoirePaye = false } })
	check("boost déclaré non aléatoire refusé", not ok and c == "ALEATOIRE_MAL_DECLARE", c)
	ok, c = code({ [1] = { id = "p", type = "pack", contenu = { noyaux = 1 }, aleatoirePaye = false } })
	check("pack à Noyau déclaré non aléatoire refusé", not ok and c == "ALEATOIRE_MAL_DECLARE", c)
	ok, c = code({ abc = { id = "p", type = "pass", pass = "force_x2" } })
	check("ProductId non entier refusé", not ok and c == "PRODUCT_ID_INVALIDE", c)
	ok, c = code({ [1] = { id = "p", type = "pass", pass = "force_x2" }, [2] = { id = "p", type = "pass", pass = "pieces_x2" } })
	check("id en doublon refusé", not ok and c == "ID_DOUBLON", c)
	ok, c = code({ [1] = { id = "p", type = "pass", pass = "vol_x2" } })
	check("pass inconnu refusé", not ok and c == "PASS_INCONNU", c)
	ok, c = code({ [1] = { id = "p", type = "pass", pass = "force_x2", prix = -5 } })
	check("prix négatif refusé", not ok and c == "PRIX_INVALIDE", c)
	ok, c = code({ [1] = { id = "p", type = "potion" } })
	check("type inconnu refusé", not ok and c == "TYPE_INVALIDE", c)
	ok, c = code({ [1] = { id = "p", type = "pack", contenu = { pieces = 1.5 } } })
	check("quantité non entière refusée", not ok and c == "CONTENU_INVALIDE", c)
	check("catalogue non-table refusé", not (Achats.validerCatalogue(nil)))
end

---------------------------------------------------------------------------
-- 2. Pass Force : accordé, pur, journalisé
---------------------------------------------------------------------------
local p0 = Profil.nouveau(0)
local snapP0 = Profil.copie(p0)
local snapCat = Profil.copie(CAT)
local p1, d1, i1 = Achats.traiter(p0, recu("r1", "pass_force_x2"), CAT, T0, { userId = JOUEUR })
do
	check("pass accordé (même à un joueur restreint : non aléatoire)", d1 == Achats.ACCORDE, i1 and i1.code)
	check("pass possédé", Achats.aPass(p1, "force_x2"))
	check("multiplicateur Force x2", Achats.multiplicateurForce(p1) == 2)
	check("Pièces non touchées", Achats.multiplicateurPieces(p1) == 1)
	check("profil d'origine sans pass", Achats.multiplicateurForce(p0) == 1)
	check("reçu marqué dans le même profil", Profil.recuTraite(p1, "r1"))
	check("entrée non modifiée (profil)", egal(p0, snapP0))
	check("entrée non modifiée (catalogue)", egal(CAT, snapCat))
	local j = Achats.journal(p1)
	check("journal : 1 entrée", #j == 1)
	check("journal : prix 149, décision, produit", j[1].prix == 149 and j[1].decision == "Accorde" and j[1].produit == "pass_force_x2")
	check("journal : pas d'écart de prix", j[1].ecartPrix == nil)
	check("pas d'effet serveur pour un pass", i1.effetServeur == nil)
end

---------------------------------------------------------------------------
-- 3. Idempotence pure
---------------------------------------------------------------------------
do
	local p = p1
	for k = 1, 5 do
		local q, d, i = Achats.traiter(p, recu("r1", "pass_force_x2"), CAT, T0 + k, { userId = JOUEUR })
		check("rejeu " .. k .. " : DejaTraite", d == Achats.DEJA_TRAITE and i.code == "DEJA_DONNE")
		check("rejeu " .. k .. " : profil identique", egal(q, p1))
		check("rejeu " .. k .. " : nouvelle table", q ~= p)
		p = q
	end
	-- Même reçu, catalogue absent : le reçu déjà traité prime (aucune erreur).
	local _, d = Achats.traiter(p1, recu("r1", "pass_force_x2"), nil, T0)
	check("reçu traité reconnu avant le catalogue", d == Achats.DEJA_TRAITE)
	-- Second achat du même pass avec un autre reçu
	local q, d2, i2 = Achats.traiter(p1, recu("r2", "pass_force_x2"), CAT, T0 + 10, {})
	check("pass déjà possédé : accordé et signalé", d2 == Achats.ACCORDE and i2.code == "PASS_DEJA_POSSEDE")
	check("pass : première acquisition conservée", q.achats.passes.force_x2.recu == "r1")
	check("journal porte le signalement", Achats.journal(q)[2].code == "PASS_DEJA_POSSEDE")
	-- Écart de prix signalé
	local rr = recu("r3", "pass_pieces_x2")
	rr.CurrencySpent = 10
	local q3 = Achats.traiter(p0, rr, CAT, T0, {})
	check("écart de prix journalisé", Achats.journal(q3)[1].ecartPrix == true)
end

---------------------------------------------------------------------------
-- 4. Politique et boosts de Chance serveur
---------------------------------------------------------------------------
do
	local q, d, i = Achats.traiter(p0, recu("b1", "chance_serveur_x8"), CAT, T0, nil)
	check("boost sans politique : refusé (prudence)", d == Achats.REFUSE and i.code == "POLITIQUE_ALEATOIRE_PAYE", i.code)
	check("refus : reçu non marqué", not Profil.recuTraite(q, "b1"))
	check("refus : aucun boost", #Achats.boostsActifs(q, T0) == 0)
	check("refus journalisé", #Achats.journal(q) == 1 and Achats.journal(q)[1].decision == "Refuse")
	local q2 = Achats.traiter(q, recu("b1", "chance_serveur_x8"), CAT, T0 + 5, nil)
	check("refus rejoué : journal non gonflé", #Achats.journal(q2) == 1)

	local _, dR = Achats.traiter(p0, recu("b1", "chance_serveur_x8"), CAT, T0, RESTREINT)
	check("boost joueur restreint : refusé", dR == Achats.REFUSE)
	local _, dS = Achats.traiter(p0, recu("b1", "chance_serveur_x8"), CAT, T0, { aleatoirePayeAutorise = "true" })
	check("politique mal typée : refusée", dS == Achats.REFUSE)

	local qa, da, ia = Achats.traiter(q, recu("b1", "chance_serveur_x8"), CAT, T0, AUTORISE)
	check("boost autorisé : accordé", da == Achats.ACCORDE, ia.code)
	local e = ia.effetServeur
	check("effet serveur x8", e and e.type == "chance_serveur" and e.mult == 8)
	check("effet serveur : 15 min", e and e.debut == T0 and e.fin == T0 + 900)
	check("effet serveur : payé, ne touche pas le Divin", e and e.paye == true and e.toucheDivin == false)
	check("effet serveur : acheteur", e and e.acheteur == JOUEUR and e.recu == "b1")
	check("boost actif à T0+899", #Achats.boostsActifs(qa, T0 + 899) == 1)
	check("boost expiré à T0+900", #Achats.boostsActifs(qa, T0 + 900) == 0)

	-- x8 : [T0, T0+900[ ; x2 : [T0+100, T0+1000[ ; x4 : [T0+900, T0+1800[
	local qb = Achats.traiter(qa, recu("b2", "chance_serveur_x2"), CAT, T0 + 100, AUTORISE)
	check("deux boosts actifs", #Achats.boostsActifs(qb, T0 + 100) == 2)
	local qc = Achats.traiter(qb, recu("b3", "chance_serveur_x4"), CAT, T0 + 900, AUTORISE)
	check("boost expiré purgé à l'achat", #qc.achats.boosts == 2)
	check("à T0+999 : x2 et x4 encore actifs", #Achats.boostsActifs(qc, T0 + 999) == 2)
	local actifs = Achats.boostsActifs(qc, T0 + 1000)
	check("à T0+1000 : seul le x4 reste", #actifs == 1 and actifs[1].mult == 4)
	check("à T0+1800 : plus aucun boost", #Achats.boostsActifs(qc, T0 + 1800) == 0)
	local _, dx = Achats.traiter(qc, recu("b1", "chance_serveur_x8"), CAT, T0 + 2000, AUTORISE)
	check("boost rejoué : DejaTraite", dx == Achats.DEJA_TRAITE)
end

---------------------------------------------------------------------------
-- 5. Pack de départ et Noyaux payés
---------------------------------------------------------------------------
do
	local fourni = noyau("nl1")
	local snapF = Profil.copie(fourni)
	local ctx = { aleatoirePayeAutorise = true, userId = JOUEUR, noyaux = { fourni } }
	local q, d, i = Achats.traiter(p0, recu("rp1", "pack_depart"), CAT, T0, ctx)
	check("pack accordé", d == Achats.ACCORDE, i.code)
	check("pack : +2500 Pièces", q.prog.pieces == 2500)
	local n = q.noyaux.nl1
	check("pack : Noyau ajouté", n ~= nil)
	check("Noyau acheté marqué paye", n and n.paye == true)
	check("Noyau acheté : origine et source robux", n and n.origine == "robux" and n.source == "robux")
	check("Noyau acheté : Lié", n and n.lie == true)
	check("Noyau acheté : reçu et date", n and n.recu == "rp1" and n.obtenuLe == T0)
	check("Noyau fourni non modifié", egal(fourni, snapF))
	check("détails : uuid du Noyau", i.details and i.details.noyaux[1] == "nl1")

	local _, dM, iM = Achats.traiter(p0, recu("rp1", "pack_depart"), CAT, T0, AUTORISE)
	check("pack sans Noyau fourni : refusé", dM == Achats.REFUSE and iM.code == "NOYAU_MANQUANT", iM.code)
	local _, dR, iR = Achats.traiter(p0, recu("rp1", "pack_depart"), CAT, T0, { userId = JOUEUR, noyaux = { noyau("nl1") } })
	check("pack joueur restreint : refusé", dR == Achats.REFUSE and iR.code == "POLITIQUE_ALEATOIRE_PAYE")

	local q2, d2, i2 = Achats.traiter(q, recu("rp2", "pack_depart"), CAT, T0 + 1, { aleatoirePayeAutorise = true, noyaux = { noyau("nl2") } })
	check("second pack : accordé et signalé", d2 == Achats.ACCORDE and i2.code == "PACK_DEJA_ACHETE")
	check("second pack : 5000 Pièces", q2.prog.pieces == 5000)
	check("compteur de packs = 2", q2.achats.packs.pack_depart == 2)

	local _, dD, iD = Achats.traiter(q, recu("rp3", "pack_depart"), CAT, T0, { aleatoirePayeAutorise = true, noyaux = { noyau("nl1") } })
	check("uuid de Noyau en doublon : refusé", dD == Achats.REFUSE and iD.code == "DOUBLON_UUID")

	local plein = Profil.nouveau(0)
	for k = 1, Profil.MAX_NOYAUX do
		plein = Profil.ajouterNoyau(plein, noyau("f" .. k), 0)
	end
	local qp, dp, ip = Achats.traiter(plein, recu("rp4", "pack_depart"), CAT, T0, { aleatoirePayeAutorise = true, noyaux = { noyau("nx") } })
	check("plafond de Noyaux : refusé", dp == Achats.REFUSE and ip.code == "PLAFOND_NOYAUX", ip.code)
	check("plafond : reçu non marqué, Pièces intactes", not Profil.recuTraite(qp, "rp4") and qp.prog.pieces == 0)
end

---------------------------------------------------------------------------
-- 6. Ouverture immédiate d'un Noyau
---------------------------------------------------------------------------
do
	local p = Profil.ajouterNoyau(Profil.nouveau(0), noyau("n1"), 0)
	local q, d, i = Achats.traiter(p, recu("o1", "ouvrir_noyau"), CAT, T0, { cibleNoyau = "n1" })
	check("ouverture accordée (non aléatoire, joueur restreint)", d == Achats.ACCORDE, i.code)
	check("Noyau retiré", q.noyaux.n1 == nil)
	local ex = q.coups.n1
	check("exemplaire créé avec le contenu scellé", ex and ex.coupId == "c1" and ex.puissance == 10 and ex.rang == "rare")
	check("provenance conservée (gratuit reste gratuit)", ex and ex.paye == false and ex.origine == "drop" and ex.lie == false)
	check("exemplaire : date", ex and ex.recuLe == T0)

	local pl = Profil.ajouterNoyau(Profil.nouveau(0), noyau("n2", { source = "robux", origine = "robux", paye = true, lie = true }), 0)
	local ql = Achats.traiter(pl, recu("o2", "ouvrir_noyau"), CAT, T0, { cibleNoyau = "n2" })
	check("Noyau Lié ouvert : exemplaire payé et lié", ql.coups.n2 and ql.coups.n2.paye == true and ql.coups.n2.lie == true)

	local qa, da, ia = Achats.traiter(p, recu("o3", "ouvrir_noyau"), CAT, T0, { cibleNoyau = "absent" })
	check("Noyau absent : compensation", da == Achats.ACCORDE and ia.code == "NOYAU_ABSENT_COMPENSE")
	check("compensation : +1 sablier", qa.ress.sabliers == 1)
	check("compensation : Noyau existant intact", qa.noyaux.n1 ~= nil)
	local qs = Achats.traiter(p, recu("o4", "ouvrir_noyau"), CAT, T0, nil)
	check("cible perdue : compensation", qs.ress.sabliers == 1)
	local qr, dr = Achats.traiter(qa, recu("o3", "ouvrir_noyau"), CAT, T0 + 1, { cibleNoyau = "absent" })
	check("compensation rejouée : une seule fois", dr == Achats.DEJA_TRAITE and qr.ress.sabliers == 1)
end

---------------------------------------------------------------------------
-- 7. Erreurs
---------------------------------------------------------------------------
do
	local q, d, i = Achats.traiter(nil, recu("x", "pass_force_x2"), CAT, T0)
	check("profil non chargé : refusé", q == nil and d == Achats.REFUSE and i.code == "PROFIL_NON_CHARGE")
	local _, dn, inn = Achats.traiter(p0, nil, CAT, T0)
	check("reçu nil : refusé", dn == Achats.REFUSE and inn.code == "RECU_INVALIDE")
	local _, dv, iv = Achats.traiter(p0, { PurchaseId = "", ProductId = PID.pass_force_x2 }, CAT, T0)
	check("PurchaseId vide : refusé", dv == Achats.REFUSE and iv.code == "RECU_INVALIDE")
	local _, dnum, inum = Achats.traiter(p0, { PurchaseId = 123, ProductId = PID.pass_force_x2 }, CAT, T0)
	check("PurchaseId numérique : refusé", dnum == Achats.REFUSE and inum.code == "RECU_INVALIDE")
	local qi, di, ii = Achats.traiter(p0, { PurchaseId = "z", ProductId = 1 }, CAT, T0)
	check("produit inconnu : refusé", di == Achats.REFUSE and ii.code == "PRODUIT_INCONNU")
	check("produit inconnu : journalisé", Achats.journal(qi)[1].code == "PRODUIT_INCONNU")
	local _, dc, ic = Achats.traiter(p0, recu("z", "pass_force_x2"), nil, T0)
	check("catalogue absent : refusé", dc == Achats.REFUSE and ic.code == "CATALOGUE_INVALIDE")
	local _, dt, it = Achats.traiter(p0, recu("z", "pass_force_x2"), CAT, 0 / 0)
	check("temps NaN : refusé", dt == Achats.REFUSE and it.code == "TEMPS_INVALIDE")
	local _, dj, ij = Achats.traiter(p0, recu("z", "pass_force_x2", 7), CAT, T0, { userId = JOUEUR })
	check("reçu d'un autre joueur : refusé", dj == Achats.REFUSE and ij.code == "JOUEUR_DIFFERENT")
	local _, dm, im = Achats.traiter(p0, { PurchaseId = "z", ProductId = 5 }, { [5] = { id = "b", type = "boost_chance_serveur", mult = 3 } }, T0, AUTORISE)
	check("produit invalide au catalogue : refusé", dm == Achats.REFUSE and im.code == "MULT_INVALIDE")
	check("entrée intacte après erreurs", egal(p0, snapP0))
end

---------------------------------------------------------------------------
-- 8. Journal borné
---------------------------------------------------------------------------
do
	local p = Profil.nouveau(0)
	for k = 1, 60 do
		p = Achats.traiter(p, recu("o" .. k, "ouvrir_noyau"), CAT, T0 + k, {})
	end
	local j = Achats.journal(p)
	check("journal borné à MAX_JOURNAL", #j == Achats.MAX_JOURNAL, #j)
	check("journal FIFO : plus ancienne = o11", j[1].recu == "o11")
	check("60 compensations distinctes", p.ress.sabliers == 60)
	local _, d = Achats.traiter(p, recu("o1", "ouvrir_noyau"), CAT, T0, {})
	check("reçu sorti du journal mais présent dans recus : DejaTraite", d == Achats.DEJA_TRAITE)
end

---------------------------------------------------------------------------
-- 9. Réponses Roblox
---------------------------------------------------------------------------
do
	check("Accorde + sauvegarde OK", Achats.reponseRoblox(Achats.ACCORDE, true) == Profil.ACHAT_ACCORDE)
	check("Accorde sans sauvegarde", Achats.reponseRoblox(Achats.ACCORDE, false) == Profil.ACHAT_NON_TRAITE)
	check("DejaTraite", Achats.reponseRoblox(Achats.DEJA_TRAITE) == Profil.ACHAT_ACCORDE)
	check("Refuse", Achats.reponseRoblox(Achats.REFUSE, true) == Profil.ACHAT_NON_TRAITE)
end

---------------------------------------------------------------------------
-- 10. Interruptions avec un DataStore simulé (§5.6)
---------------------------------------------------------------------------
do
	local store = { data = {}, panne = false }
	function store:UpdateAsync(cle, f)
		if self.panne then
			error("panne DataStore")
		end
		local n = f(self.data[cle])
		if n ~= nil then
			self.data[cle] = Profil.copie(n)
		end
		return n
	end
	local CLE = Profil.cle(JOUEUR)
	local p = Profil.charger(store, CLE, "job1", T0)
	check("profil chargé", p ~= nil)
	local ctx = { aleatoirePayeAutorise = true, userId = JOUEUR, noyaux = { noyau("nlA") } }
	local r = recu("rp9", "pack_depart")

	-- Crédit fait en mémoire, mais la sauvegarde échoue
	store.panne = true
	local rep, mem, dec, info = Achats.processReceipt(store, CLE, p, "job1", T0 + 1, r, CAT, ctx)
	check("panne : NotProcessedYet", rep == Profil.ACHAT_NON_TRAITE)
	check("panne : profil en mémoire inchangé", mem == p and mem.prog.pieces == 0 and not Profil.recuTraite(mem, "rp9"))
	check("panne : code", dec == Achats.REFUSE and info.code == "SAUVEGARDE_ECHEC" and info.cause == "ERREUR_STORE")
	check("panne : rien d'écrit", store.data[CLE].prog.pieces == 0)

	-- Roblox rejoue : crédit unique
	store.panne = false
	local rep2, mem2, dec2 = Achats.processReceipt(store, CLE, mem, "job1", T0 + 2, r, CAT, ctx)
	check("rejeu : PurchaseGranted", rep2 == Profil.ACHAT_ACCORDE and dec2 == Achats.ACCORDE)
	check("rejeu : 2500 Pièces une seule fois", mem2.prog.pieces == 2500 and store.data[CLE].prog.pieces == 2500)
	check("stocké : reçu et crédit ensemble", Profil.recuTraite(store.data[CLE], "rp9") and store.data[CLE].noyaux.nlA ~= nil)

	-- Arrêt après la sauvegarde, avant l'accusé : nouveau serveur, nouveau rejeu
	local p3 = Profil.charger(store, CLE, "job2", T0 + 2 + Profil.VERROU_PERIME_S)
	check("rechargé par un autre serveur", p3 ~= nil)
	local rep3, mem3, dec3 = Achats.processReceipt(store, CLE, p3, "job2", T0 + 700, r, CAT, ctx)
	check("après redémarrage : PurchaseGranted sans crédit", rep3 == Profil.ACHAT_ACCORDE and dec3 == Achats.DEJA_TRAITE)
	check("après redémarrage : toujours 2500 Pièces", mem3.prog.pieces == 2500 and store.data[CLE].prog.pieces == 2500)
	check("après redémarrage : un seul Noyau", Profil.compter(store.data[CLE].noyaux) == 1)

	-- L'ancien serveur a perdu le verrou : il ne peut rien accorder
	local rep4, _, _, info4 = Achats.processReceipt(store, CLE, mem2, "job1", T0 + 701, recu("r10", "pass_force_x2"), CAT, ctx)
	check("verrou perdu : NotProcessedYet", rep4 == Profil.ACHAT_NON_TRAITE and info4.cause == "VERROU_PERDU", info4.cause)
	check("verrou perdu : pass non écrit", not Achats.aPass(store.data[CLE], "force_x2"))

	-- Refus de politique : rien n'est écrit
	local rep5 = Achats.processReceipt(store, CLE, mem3, "job2", T0 + 702, recu("b9", "chance_serveur_x16"), CAT, { userId = JOUEUR })
	check("refus politique : NotProcessedYet", rep5 == Profil.ACHAT_NON_TRAITE)
	check("refus politique : store intact", not Profil.recuTraite(store.data[CLE], "b9"))

	local rep6, mem6 = Achats.processReceipt(store, CLE, nil, "job2", T0, r, CAT, ctx)
	check("profil non chargé : NotProcessedYet", rep6 == Profil.ACHAT_NON_TRAITE and mem6 == nil)
end

print(("Achats : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then
	error("tests en échec")
end
