--!nonstrict
-- Achats.luau : traitement IDEMPOTENT des reçus Robux (ProcessReceipt, AXE 05 §5.6 et §5.7)
-- et catalogue des produits (AXE 06 : passes, boosts de Chance serveur, pack de départ,
-- ouverture immédiate d'un Noyau).
-- Module PUR : aucun service ni globale Roblox. L'heure (`maintenant`, en secondes) est un
-- paramètre. Aucune fonction ne modifie ses entrées : elles renvoient de nouvelles tables.
-- Idempotence : le crédit ET l'identifiant du reçu (Profil.ajouterRecu) sont écrits dans la
-- MÊME table de profil, donc dans la même sauvegarde. Si le serveur s'arrête entre le crédit
-- et la sauvegarde, rien n'est persisté, et le rejeu de Roblox ne crédite qu'une seule fois.
-- Politique : ce module est chargé AVANT Politique, il ne peut donc pas la requérir. Le
-- serveur passe `contexte.aleatoirePayeAutorise = Politique.peutAcheterNoyauPayant(pol)`.
-- Toute autre valeur que `true` vaut « joueur restreint » (prudence).
local Profil = require(script.Parent.Profil)

local M = {}

-- Décisions renvoyées par M.traiter
M.ACCORDE = "Accorde"
M.DEJA_TRAITE = "DejaTraite"
M.REFUSE = "Refuse"

M.DUREE_BOOST_S = 15 * 60 -- boosts de Chance serveur : 15 min
M.MULTS_BOOST = { [2] = true, [4] = true, [8] = true, [16] = true }
M.MAX_JOURNAL = 50 -- journal d'audit borné (FIFO) pour limiter la taille du profil
M.COMPENSATION_SABLIERS = 1 -- ouverture payée d'un Noyau déjà éclos ou introuvable

M.TYPES = { pass = true, boost_chance_serveur = true, pack = true, ouverture_noyau = true }
M.PASSES = { force_x2 = true, pieces_x2 = true }
-- Règle 2 (AXE 06 §2) : seules les Pièces et les Noyaux peuvent figurer dans un pack.
-- Jetons, Essence, Éclats, Poussière, Fragments et Clé Lunaire ne sont JAMAIS vendus.
M.CONTENU_PACK = { pieces = true, noyaux = true }

-- Catalogue par défaut. Les ProductId sont des valeurs provisoires [?].
-- Prix : passes alignés sur les médianes du genre (C8, C9) ; pack 99 R$ (cahier des charges).
-- Prix des boosts [?] à confirmer ; tous restent sous le seuil de confirmation de 400 R$.
M.CATALOGUE = {
	[900001] = { id = "pass_force_x2", type = "pass", pass = "force_x2", prix = 149, aleatoirePaye = false },
	[900002] = { id = "pass_pieces_x2", type = "pass", pass = "pieces_x2", prix = 99, aleatoirePaye = false },
	[900010] = { id = "chance_serveur_x2", type = "boost_chance_serveur", mult = 2, dureeS = 900, prix = 49, aleatoirePaye = true },
	[900011] = { id = "chance_serveur_x4", type = "boost_chance_serveur", mult = 4, dureeS = 900, prix = 99, aleatoirePaye = true },
	[900012] = { id = "chance_serveur_x8", type = "boost_chance_serveur", mult = 8, dureeS = 900, prix = 199, aleatoirePaye = true },
	[900013] = { id = "chance_serveur_x16", type = "boost_chance_serveur", mult = 16, dureeS = 900, prix = 349, aleatoirePaye = true },
	[900020] = { id = "pack_depart", type = "pack", prix = 99, contenu = { pieces = 2500, noyaux = 1 }, aleatoirePaye = true, unique = true },
	[900030] = { id = "ouvrir_noyau", type = "ouverture_noyau", prix = 25, aleatoirePaye = false },
}

local copie = Profil.copie

local function chaine(x)
	return type(x) == "string" and x ~= ""
end

local function nombreFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function entierPositif(x)
	return nombreFini(x) and x % 1 == 0 and x > 0
end

local function entierNonNegatif(x)
	return nombreFini(x) and x % 1 == 0 and x >= 0
end

---------------------------------------------------------------------------
-- Catalogue
---------------------------------------------------------------------------

-- Un produit est-il un « objet aléatoire payant » ? Les boosts de chance et les Noyaux le sont
-- toujours. Sinon, il faut un `aleatoirePaye == false` explicite (champ absent = aléatoire).
function M.estAleatoirePaye(produit)
	if type(produit) ~= "table" then
		return true
	end
	if produit.type == "boost_chance_serveur" then
		return true
	end
	if produit.type == "pack" and type(produit.contenu) == "table" and (produit.contenu.noyaux or 0) ~= 0 then
		return true
	end
	return produit.aleatoirePaye ~= false
end

function M.validerProduit(prod)
	if type(prod) ~= "table" then
		return false, "PRODUIT_INVALIDE"
	end
	if not chaine(prod.id) then
		return false, "ID_INVALIDE"
	end
	if not M.TYPES[prod.type] then
		return false, "TYPE_INVALIDE"
	end
	if prod.prix ~= nil and not entierPositif(prod.prix) then
		return false, "PRIX_INVALIDE"
	end
	if prod.aleatoirePaye ~= nil and type(prod.aleatoirePaye) ~= "boolean" then
		return false, "ALEATOIRE_INVALIDE"
	end
	if prod.type == "pass" then
		if not M.PASSES[prod.pass] then
			return false, "PASS_INCONNU"
		end
	elseif prod.type == "boost_chance_serveur" then
		if not M.MULTS_BOOST[prod.mult] then
			return false, "MULT_INVALIDE"
		end
		if prod.dureeS ~= nil and not entierPositif(prod.dureeS) then
			return false, "DUREE_INVALIDE"
		end
	elseif prod.type == "pack" then
		if type(prod.contenu) ~= "table" then
			return false, "CONTENU_INVALIDE"
		end
		for k, v in pairs(prod.contenu) do
			if not M.CONTENU_PACK[k] then
				return false, "CONTENU_INTERDIT"
			end
			if not entierNonNegatif(v) then
				return false, "CONTENU_INVALIDE"
			end
		end
	end
	-- Un produit qui touche à l'aléatoire ne peut pas se déclarer non aléatoire.
	if prod.aleatoirePaye == false and M.estAleatoirePaye(prod) then
		return false, "ALEATOIRE_MAL_DECLARE"
	end
	return true, "OK"
end

-- Renvoie (true, "OK") ou (false, code, productId fautif).
function M.validerCatalogue(cat)
	if type(cat) ~= "table" then
		return false, "CATALOGUE_INVALIDE"
	end
	local vus = {}
	for pid, prod in pairs(cat) do
		if not entierPositif(pid) then
			return false, "PRODUCT_ID_INVALIDE", pid
		end
		local ok, err = M.validerProduit(prod)
		if not ok then
			return false, err, pid
		end
		if vus[prod.id] then
			return false, "ID_DOUBLON", pid
		end
		vus[prod.id] = true
	end
	return true, "OK"
end

---------------------------------------------------------------------------
-- Données d'achat dans le profil (sous-table `achats`, créée à la demande)
---------------------------------------------------------------------------

-- À n'appeler que sur une COPIE déjà possédée par ce module.
local function avecAchats(r)
	local a = r.achats
	if type(a) ~= "table" then
		a = {}
		r.achats = a
	end
	a.passes = type(a.passes) == "table" and a.passes or {}
	a.boosts = type(a.boosts) == "table" and a.boosts or {}
	a.packs = type(a.packs) == "table" and a.packs or {}
	a.journal = type(a.journal) == "table" and a.journal or {}
	return a
end

function M.aPass(p, nom)
	return type(p) == "table"
		and type(p.achats) == "table"
		and type(p.achats.passes) == "table"
		and p.achats.passes[nom] ~= nil
end

function M.multiplicateurForce(p)
	return M.aPass(p, "force_x2") and 2 or 1
end

function M.multiplicateurPieces(p)
	return M.aPass(p, "pieces_x2") and 2 or 1
end

-- Boosts achetés par ce joueur encore actifs à `maintenant` (copies).
function M.boostsActifs(p, maintenant)
	local r = {}
	local liste = type(p) == "table" and type(p.achats) == "table" and p.achats.boosts or nil
	for _, b in ipairs(type(liste) == "table" and liste or {}) do
		if type(b) == "table" and nombreFini(b.fin) and b.fin > maintenant then
			table.insert(r, copie(b))
		end
	end
	return r
end

function M.journal(p)
	local j = type(p) == "table" and type(p.achats) == "table" and p.achats.journal or nil
	return copie(type(j) == "table" and j or {})
end

-- Second garde-fou : un reçu déjà accordé dans le journal compte comme traité.
local function journalAccorde(p, id)
	local j = type(p.achats) == "table" and p.achats.journal or nil
	for _, e in ipairs(type(j) == "table" and j or {}) do
		if type(e) == "table" and e.recu == id and e.decision == M.ACCORDE then
			return true
		end
	end
	return false
end

local function entreeJournal(recu, produit, decision, code, maintenant)
	local e = {
		recu = recu.PurchaseId,
		productId = recu.ProductId,
		joueur = recu.PlayerId,
		depense = recu.CurrencySpent,
		t = maintenant,
		decision = decision,
		code = code,
	}
	if type(produit) == "table" then
		e.produit = produit.id
		e.prix = produit.prix
		if produit.prix ~= nil and recu.CurrencySpent ~= nil and recu.CurrencySpent ~= produit.prix then
			e.ecartPrix = true -- prix modifié pendant l'achat : signalé, pas bloquant
		end
	end
	return e
end

-- Ajoute une entrée au journal. Un refus identique au dernier (même reçu, même code)
-- n'est pas répété : les rejeux de Roblox ne gonflent pas le journal.
local function journaliser(p, e)
	local r = copie(p)
	local j = avecAchats(r).journal
	local dernier = j[#j]
	if
		e.decision == M.REFUSE
		and type(dernier) == "table"
		and dernier.decision == M.REFUSE
		and dernier.recu == e.recu
		and dernier.code == e.code
	then
		return r
	end
	table.insert(j, copie(e))
	while #j > M.MAX_JOURNAL do
		table.remove(j, 1)
	end
	return r
end

---------------------------------------------------------------------------
-- Effets des produits : (copie possédée, produit, reçu, maintenant, contexte)
--   -> (profil, code, effetServeur?, details?) | (nil, erreur)
---------------------------------------------------------------------------

local EFFETS = {}

EFFETS.pass = function(r, produit, recu, maintenant)
	local a = avecAchats(r)
	if a.passes[produit.pass] ~= nil then
		-- Déjà possédé : on accorde quand même (sinon Roblox rejouerait à l'infini). Le cas
		-- est signalé dans le journal pour une compensation par le support.
		return r, "PASS_DEJA_POSSEDE"
	end
	a.passes[produit.pass] = { t = maintenant, recu = recu.PurchaseId }
	return r, "OK"
end

EFFETS.boost_chance_serveur = function(r, produit, recu, maintenant)
	local a = avecAchats(r)
	local duree = produit.dureeS or M.DUREE_BOOST_S
	local actifs = {}
	for _, b in ipairs(a.boosts) do
		if type(b) == "table" and nombreFini(b.fin) and b.fin > maintenant then
			table.insert(actifs, b)
		end
	end
	local b = { mult = produit.mult, debut = maintenant, fin = maintenant + duree, recu = recu.PurchaseId }
	table.insert(actifs, b)
	a.boosts = actifs
	-- Effet à appliquer par le serveur à TOUS les joueurs présents, seulement après une
	-- sauvegarde réussie. La chance payante ne touche jamais le Divin (C6, règle 3).
	local effet = {
		type = "chance_serveur",
		mult = produit.mult,
		debut = b.debut,
		fin = b.fin,
		acheteur = recu.PlayerId,
		recu = recu.PurchaseId,
		paye = true,
		toucheDivin = false,
	}
	return r, "OK", effet
end

EFFETS.pack = function(r, produit, recu, maintenant, contexte)
	local deja = avecAchats(r).packs[produit.id] ~= nil
	local c = produit.contenu
	local nb = c.noyaux or 0
	local ajoutes = {}
	if nb > 0 then
		-- Le contenu scellé est tiré par le serveur (Hatch, rng injecté) et fourni ici.
		local fournis = contexte.noyaux
		if type(fournis) ~= "table" or #fournis < nb then
			return nil, "NOYAU_MANQUANT"
		end
		for i = 1, nb do
			if type(fournis[i]) ~= "table" then
				return nil, "NOYAU_MANQUANT"
			end
			local n = copie(fournis[i])
			n.source = "robux"
			n.origine = "robux"
			n.paye = true -- Noyau acheté : toujours payant
			n.lie = true -- Noyau Lié : produit des coups non échangeables (règle 1)
			n.recu = recu.PurchaseId
			n.obtenuLe = maintenant
			local r2, err = Profil.ajouterNoyau(r, n, maintenant)
			if r2 == nil then
				return nil, err
			end
			r = r2
			table.insert(ajoutes, n.uuid)
		end
	end
	if (c.pieces or 0) > 0 then
		if type(r.prog) ~= "table" or not nombreFini(r.prog.pieces or 0) then
			return nil, "PROFIL_INVALIDE"
		end
		r.prog.pieces = (r.prog.pieces or 0) + c.pieces
	end
	local a = avecAchats(r)
	a.packs[produit.id] = (a.packs[produit.id] or 0) + 1
	return r, (deja and produit.unique) and "PACK_DEJA_ACHETE" or "OK", nil, { noyaux = ajoutes }
end

EFFETS.ouverture_noyau = function(r, produit, recu, maintenant, contexte)
	local uuid = contexte.cibleNoyau
	local n = chaine(uuid) and type(r.noyaux) == "table" and r.noyaux[uuid] or nil
	if n == nil then
		-- Noyau éclos entre-temps, ou intention perdue après un redémarrage : on compense
		-- plutôt que de bloquer le reçu indéfiniment.
		if type(r.ress) ~= "table" then
			return nil, "PROFIL_INVALIDE"
		end
		r.ress.sabliers = (r.ress.sabliers or 0) + M.COMPENSATION_SABLIERS
		return r, "NOYAU_ABSENT_COMPENSE"
	end
	local r2, ancien = Profil.retirerNoyau(r, uuid)
	if r2 == nil then
		return nil, ancien
	end
	local s = type(ancien.scelle) == "table" and ancien.scelle or {}
	-- Le contenu était scellé au drop : payer accélère le temps, sans rien tirer au hasard.
	-- La provenance (origine, paye, lie) du Noyau est donc conservée.
	local ex = {
		uuid = ancien.uuid,
		coupId = s.coupId,
		variante = s.variante,
		puissance = s.puissance,
		rang = ancien.rang,
		source = ancien.source,
		origine = ancien.origine,
		paye = ancien.paye,
		lie = ancien.lie == true,
		banniere = ancien.banniere,
		zoneOrigine = ancien.zone,
		recuLe = maintenant,
	}
	local r3, err = Profil.ajouterExemplaire(r2, ex, maintenant)
	if r3 == nil then
		return nil, err
	end
	return r3, "OK", nil, { exemplaire = ex.uuid }
end

---------------------------------------------------------------------------
-- Traitement d'un reçu (logique pure)
---------------------------------------------------------------------------

-- recu = { PurchaseId, ProductId, PlayerId, CurrencySpent } (ReceiptInfo de Roblox).
-- contexte = { aleatoirePayeAutorise = bool, userId = n?, noyaux = { Noyau... }?, cibleNoyau = uuid? }.
-- Renvoie (nouveau profil, décision, info) avec info = { code, entree?, effetServeur?, details? }.
-- « Accorde » : le crédit est fait EN MÉMOIRE ; il faut sauvegarder avant de répondre
-- PurchaseGranted (voir M.processReceipt).
function M.traiter(profil, recu, catalogue, maintenant, contexte)
	contexte = type(contexte) == "table" and contexte or {}
	if type(profil) ~= "table" then
		return nil, M.REFUSE, { code = "PROFIL_NON_CHARGE" }
	end
	if type(recu) ~= "table" or not chaine(recu.PurchaseId) then
		return copie(profil), M.REFUSE, { code = "RECU_INVALIDE" }
	end
	local id = recu.PurchaseId
	if Profil.recuTraite(profil, id) or journalAccorde(profil, id) then
		return copie(profil), M.DEJA_TRAITE, { code = "DEJA_DONNE" }
	end
	if not nombreFini(maintenant) then
		return copie(profil), M.REFUSE, { code = "TEMPS_INVALIDE" }
	end

	local function refuser(produit, code)
		local e = entreeJournal(recu, produit, M.REFUSE, code, maintenant)
		return journaliser(profil, e), M.REFUSE, { code = code, entree = e }
	end

	if type(catalogue) ~= "table" then
		return refuser(nil, "CATALOGUE_INVALIDE")
	end
	local produit = catalogue[recu.ProductId]
	if produit == nil then
		return refuser(nil, "PRODUIT_INCONNU")
	end
	local ok, err = M.validerProduit(produit)
	if not ok then
		return refuser(nil, err)
	end
	if contexte.userId ~= nil and recu.PlayerId ~= contexte.userId then
		return refuser(produit, "JOUEUR_DIFFERENT")
	end
	if M.estAleatoirePaye(produit) and contexte.aleatoirePayeAutorise ~= true then
		return refuser(produit, "POLITIQUE_ALEATOIRE_PAYE")
	end

	local r, code, effetServeur, details = EFFETS[produit.type](copie(profil), produit, recu, maintenant, contexte)
	if r == nil then
		return refuser(produit, code or "EFFET_ECHEC")
	end
	-- Le crédit et la marque du reçu vivent dans la même table : une seule sauvegarde.
	r = Profil.ajouterRecu(r, id)
	local e = entreeJournal(recu, produit, M.ACCORDE, code, maintenant)
	r = journaliser(r, e)
	return r, M.ACCORDE, { code = code, entree = e, effetServeur = effetServeur, details = details }
end

-- Réponse ProcessReceipt correspondant à une décision.
function M.reponseRoblox(decision, sauvegardeOk)
	if decision == M.DEJA_TRAITE then
		return Profil.ACHAT_ACCORDE
	end
	if decision == M.ACCORDE and sauvegardeOk == true then
		return Profil.ACHAT_ACCORDE
	end
	return Profil.ACHAT_NON_TRAITE
end

-- Enchaînement complet du §5.6 avec un DataStore INJECTÉ (Profil.sauvegarder).
-- Renvoie (réponse Roblox, profil en mémoire, décision, info).
-- Si la sauvegarde échoue, le profil d'ENTRÉE reste la vérité en mémoire (crédit abandonné),
-- et Roblox rejouera le reçu.
function M.processReceipt(store, cle, profil, jobId, maintenant, recu, catalogue, contexte, opts)
	if type(profil) ~= "table" then
		return Profil.ACHAT_NON_TRAITE, nil, M.REFUSE, { code = "PROFIL_NON_CHARGE" }
	end
	local p2, decision, info = M.traiter(profil, recu, catalogue, maintenant, contexte)
	if decision == M.DEJA_TRAITE then
		return Profil.ACHAT_ACCORDE, profil, decision, info
	end
	if decision == M.REFUSE then
		return Profil.ACHAT_NON_TRAITE, p2, decision, info
	end
	local sauve, code = Profil.sauvegarder(store, cle, p2, jobId, maintenant, opts)
	if sauve == nil then
		return Profil.ACHAT_NON_TRAITE, profil, M.REFUSE, { code = "SAUVEGARDE_ECHEC", cause = code }
	end
	return Profil.ACHAT_ACCORDE, sauve, decision, info
end

return M
