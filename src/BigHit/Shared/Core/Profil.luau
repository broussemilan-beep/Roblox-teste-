--!nonstrict
-- Profil.luau : schéma v1 du profil joueur (AXE 05 §5.3), verrou de session et sauvegarde
-- atomique (§5.5), idempotence des reçus Robux et des opérations (§5.6, §5.7), inventaire
-- (exemplaires et Noyaux) avec les champs `origine` et `paye`.
-- Module PUR : aucun service Roblox. Le DataStore est INJECTÉ : tout objet exposant
-- `store:UpdateAsync(cle, transformation)` (transformation(ancien) -> nouveau | nil = annuler).
-- L'heure `now` (secondes) est toujours un paramètre. Les fonctions de données ne modifient
-- jamais leurs entrées : elles renvoient de nouvelles tables.
local M = {}

M.VERSION = 1
M.VERROU_PERIME_S = 600 -- §5.5 : un verrou plus vieux est considéré comme abandonné
M.REESSAI_VERROU_S = 3 -- réessai toutes les 3 s ...
M.REESSAI_VERROU_MAX = 10 -- ... 10 fois, puis expulsion
M.ESSAIS_STORE = 3 -- tentatives sur erreur transitoire du DataStore
M.MAX_COUPS = 2000
M.MAX_NOYAUX = 60
M.MAX_RECUS = 100
M.MAX_OPS = 200
M.ZONES_MAX = 30

M.ACHAT_ACCORDE = "PurchaseGranted"
M.ACHAT_NON_TRAITE = "NotProcessedYet"

local function ensemble(liste)
	local s = {}
	for _, x in ipairs(liste) do
		s[x] = true
	end
	return s
end

M.RANGS = ensemble({ "commun", "peu_commun", "rare", "epique", "legendaire", "mythique", "celeste", "divin" })
M.VARIANTES = ensemble({ "normale", "argent", "or", "arc_en_ciel", "givre", "neon", "spectre", "orage", "nebuleuse" })
-- `source` : type de drop (§3). `origine` : comment CE joueur a acquis l'objet.
M.SOURCES = ensemble({ "lancer", "boss", "quete", "raid", "robux" })
M.ORIGINES = ensemble({ "drop", "echange", "marche", "boite", "robux", "migration", "admin", "compensation" })

-- Copie profonde (pas de cycles dans un profil sérialisable en JSON).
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
M.copie = copie

local function chaine(x)
	return type(x) == "string" and x ~= ""
end

local function nombreFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function entier(x)
	return nombreFini(x) and x % 1 == 0
end

function M.compter(t)
	local n = 0
	if type(t) == "table" then
		for _ in pairs(t) do
			n += 1
		end
	end
	return n
end

function M.cle(userId)
	return "j_" .. tostring(userId)
end

-- Profil vierge v1 (§5.3). `session` est absente : elle est posée par le verrou.
function M.nouveau(now)
	return {
		v = M.VERSION,
		rev = 0,
		creeLe = now,
		vuLe = now,
		tempsJeuS = 0,
		prog = {
			force = 0,
			pieces = 0,
			palierEntrainement = 1,
			gradeLancement = 1,
			zoneMax = 1,
			zoneActive = 1,
			renaissances = 0,
			eclipse = 0,
		},
		coups = {},
		equipes = {},
		noyaux = {},
		incubateurs = 3,
		ress = {
			eclats = 0,
			essence = 0,
			poussiere = 0,
			jetons_marche = 0,
			jetons_combat = 0,
			fragments = 0,
			sabliers = 0,
			evt = {},
		},
		pitie = {},
		quetes = { jour = 0, liste = {}, hebdo = {} },
		recus = {},
		opsAppliquees = {},
		raid = { premiereVictoire = false, victoires = 0 },
		stats = { lancers = 0, perfects = 0, critiques = 0, monstres = 0, mvp = 0 },
		antiTriche = { suspicion = 0, drapeaux = {} },
		params = { latenceMs = 0, qualiteVfx = 2, sons = true },
		tuto = 0,
	}
end

-- Plafonds vérifiés avant toute écriture.
function M.valider(p)
	if type(p) ~= "table" or p.v ~= M.VERSION or type(p.coups) ~= "table" or type(p.noyaux) ~= "table" then
		return false, "PROFIL_INVALIDE"
	end
	if M.compter(p.coups) > M.MAX_COUPS then
		return false, "PLAFOND_COUPS"
	end
	if M.compter(p.noyaux) > M.MAX_NOYAUX then
		return false, "PLAFOND_NOYAUX"
	end
	return true, "OK"
end

---------------------------------------------------------------------------
-- Verrou de session (§5.5)
---------------------------------------------------------------------------

-- Vrai si un AUTRE serveur détient un verrou encore valide. Un `t` illisible = périmé.
-- Horloge d'un autre serveur en avance (now < t) : écart négatif, donc refus (prudence).
function M.verrouDetenuParAutre(ancien, jobId, now)
	if type(ancien) ~= "table" or type(ancien.session) ~= "table" then
		return false
	end
	local s = ancien.session
	if s.job == jobId then
		return false
	end
	if not nombreFini(s.t) then
		return false
	end
	return now - s.t < M.VERROU_PERIME_S
end

-- Transformation UpdateAsync du pseudo-code §5.5 (pure : copie l'ancien).
function M.verrouiller(ancien, jobId, now)
	if M.verrouDetenuParAutre(ancien, jobId, now) then
		return nil
	end
	local d = (ancien ~= nil) and copie(ancien) or M.nouveau(now)
	d.session = { job = jobId, t = now }
	return d
end

-- `echecs` = nombre de tentatives de verrou déjà refusées. Renvoie ("reessayer", délai) ou ("expulser", nil).
function M.decisionReessaiVerrou(echecs)
	if (echecs or 0) <= M.REESSAI_VERROU_MAX then
		return "reessayer", M.REESSAI_VERROU_S
	end
	return "expulser", nil
end

-- Transformation de sauvegarde : n'écrit que si NOUS détenons toujours le verrou,
-- que la version stockée n'est pas plus récente et que personne n'a écrit entre-temps (rev).
function M.transformSauvegarde(ancien, profil, jobId, now, liberer)
	if type(ancien) ~= "table" then
		return nil, "PROFIL_ABSENT"
	end
	local vAncien = ancien.v or 0
	if type(vAncien) ~= "number" or vAncien > M.VERSION then
		return nil, "VERSION_FUTURE"
	end
	if type(ancien.session) ~= "table" or ancien.session.job ~= jobId then
		return nil, "VERROU_PERDU"
	end
	if (ancien.rev or 0) ~= (profil.rev or 0) then
		return nil, "CONFLIT_REV"
	end
	local d = copie(profil)
	d.v = M.VERSION
	d.rev = (ancien.rev or 0) + 1
	d.vuLe = now
	if liberer then
		d.session = nil
	else
		d.session = { job = jobId, t = now }
	end
	return d, "OK"
end

-- Appel UpdateAsync protégé ; réessaie sur erreur lancée (latence nulle : pas d'attente
-- sauf si `attendre(i)` est injecté).
local function appelerUpdate(store, cle, transfo, essais, attendre)
	local n = math.max(1, essais or M.ESSAIS_STORE)
	local derniere = nil
	for i = 1, n do
		local ok, res = pcall(function()
			return store:UpdateAsync(cle, transfo)
		end)
		if ok then
			return true, res
		end
		derniere = res
		if i < n and attendre then
			attendre(i)
		end
	end
	return false, derniere
end

-- Charge et verrouille. opts = { migrer = fn(d, cible), essais = n, attendre = fn(i) }.
-- Renvoie (profil, "OK") ou (nil, code) avec code ∈ VERROU_REFUSE, VERSION_FUTURE,
-- MIGRATION_REQUISE, PROFIL_CORROMPU, ERREUR_STORE, JOB_INVALIDE, ou l'erreur de migration.
function M.charger(store, cle, jobId, now, opts)
	opts = opts or {}
	if not chaine(jobId) then
		return nil, "JOB_INVALIDE"
	end
	local migrer = opts.migrer
	local code = "OK"
	local function transfo(ancien)
		code = "OK" -- UpdateAsync peut rejouer la transformation : on repart de zéro
		if ancien == nil then
			return M.verrouiller(nil, jobId, now)
		end
		if type(ancien) ~= "table" then
			code = "PROFIL_CORROMPU"
			return nil
		end
		local v = ancien.v or 0
		if not entier(v) or v < 0 then
			code = "PROFIL_CORROMPU"
			return nil
		end
		if v > M.VERSION then
			code = "VERSION_FUTURE" -- serveur ancien : on n'écrit rien
			return nil
		end
		if M.verrouDetenuParAutre(ancien, jobId, now) then
			code = "VERROU_REFUSE"
			return nil
		end
		local base = ancien
		if v < M.VERSION then
			if migrer == nil then
				code = "MIGRATION_REQUISE"
				return nil
			end
			local m, err = migrer(ancien, M.VERSION)
			if m == nil then
				code = err or "MIGRATION_ECHEC"
				return nil
			end
			base = m
		end
		return M.verrouiller(base, jobId, now)
	end
	local ok, res = appelerUpdate(store, cle, transfo, opts.essais, opts.attendre)
	if not ok then
		return nil, "ERREUR_STORE", res
	end
	if res == nil then
		return nil, (code ~= "OK") and code or "ERREUR_STORE"
	end
	return copie(res), "OK"
end

-- Sauvegarde atomique. opts = { liberer = bool, essais = n, attendre = fn(i) }.
-- Renvoie (nouveau profil en mémoire, "OK") ou (nil, code). En cas d'échec, le profil
-- passé en entrée reste la vérité en mémoire (rien n'a été modifié).
-- Sur CONFLIT_REV, l'appelant doit RECHARGER (même job : verrou accordé).
function M.sauvegarder(store, cle, profil, jobId, now, opts)
	opts = opts or {}
	local valide, raison = M.valider(profil)
	if not valide then
		return nil, raison
	end
	local code = "OK"
	local function transfo(ancien)
		local d, c = M.transformSauvegarde(ancien, profil, jobId, now, opts.liberer)
		code = c
		return d
	end
	local ok, res = appelerUpdate(store, cle, transfo, opts.essais, opts.attendre)
	if not ok then
		return nil, "ERREUR_STORE", res
	end
	if res == nil then
		return nil, (code ~= "OK") and code or "ERREUR_STORE"
	end
	return copie(res), "OK"
end

-- Départ du joueur : même sauvegarde, puis session = nil.
function M.liberer(store, cle, profil, jobId, now, opts)
	local o = copie(opts or {})
	o.liberer = true
	return M.sauvegarder(store, cle, profil, jobId, now, o)
end

---------------------------------------------------------------------------
-- Idempotence (§5.6, §5.7)
---------------------------------------------------------------------------

local function contient(liste, id)
	for _, x in ipairs(liste or {}) do
		if x == id then
			return true
		end
	end
	return false
end

-- Liste bornée FIFO : les plus anciens sortent en premier.
local function ajouterBorne(liste, id, max)
	local r = copie(liste or {})
	if contient(r, id) then
		return r
	end
	table.insert(r, id)
	while #r > max do
		table.remove(r, 1)
	end
	return r
end

function M.recuTraite(p, purchaseId)
	return contient(p.recus, purchaseId)
end

function M.ajouterRecu(p, purchaseId)
	local r = copie(p)
	r.recus = ajouterBorne(p.recus, purchaseId, M.MAX_RECUS)
	return r
end

function M.opAppliquee(p, opId)
	return contient(p.opsAppliquees, opId)
end

function M.marquerOp(p, opId)
	local r = copie(p)
	r.opsAppliquees = ajouterBorne(p.opsAppliquees, opId, M.MAX_OPS)
	return r
end

-- Applique `fn(p) -> (p2?, err)` une seule fois pour `opId` (tradeId, boiteId) ;
-- l'effet et la marque sont dans la MÊME table, donc sauvegardés ensemble.
function M.appliquerOperation(p, opId, fn)
	if not chaine(opId) then
		return nil, "OP_INVALIDE"
	end
	if M.opAppliquee(p, opId) then
		return copie(p), "DEJA_APPLIQUE"
	end
	local r, err = fn(p)
	if r == nil then
		return nil, err or "OP_ECHEC"
	end
	return M.marquerOp(r, opId), "OK"
end

-- ProcessReceipt (§5.6). effet(p) -> (p2?, err). Renvoie (decision, profil en mémoire, code).
-- Le crédit et l'identifiant de reçu sont écrits dans la MÊME sauvegarde.
function M.traiterRecu(store, cle, profil, jobId, now, purchaseId, effet, opts)
	if profil == nil then
		return M.ACHAT_NON_TRAITE, nil, "PROFIL_NON_CHARGE"
	end
	if not chaine(purchaseId) then
		return M.ACHAT_NON_TRAITE, profil, "RECU_INVALIDE"
	end
	if M.recuTraite(profil, purchaseId) then
		return M.ACHAT_ACCORDE, profil, "DEJA_DONNE"
	end
	local credite, err = effet(profil)
	if credite == nil then
		return M.ACHAT_NON_TRAITE, profil, err or "EFFET_ECHEC"
	end
	credite = M.ajouterRecu(credite, purchaseId)
	local sauve, code = M.sauvegarder(store, cle, credite, jobId, now, opts)
	if sauve == nil then
		return M.ACHAT_NON_TRAITE, profil, code
	end
	return M.ACHAT_ACCORDE, sauve, "OK"
end

---------------------------------------------------------------------------
-- Inventaire : exemplaires et Noyaux
---------------------------------------------------------------------------

local function verifierProvenance(o)
	if not M.ORIGINES[o.origine] then
		return "ORIGINE_INVALIDE"
	end
	if type(o.paye) ~= "boolean" then
		return "PAYE_INVALIDE"
	end
	-- Un objet venu de Robux est forcément payant (règle des objets aléatoires payants).
	if (o.origine == "robux" or o.source == "robux") and o.paye ~= true then
		return "PAYE_INCOHERENT"
	end
	return nil
end

function M.normaliserExemplaire(ex, now)
	if type(ex) ~= "table" then
		return nil, "EX_INVALIDE"
	end
	if not chaine(ex.uuid) then
		return nil, "UUID_INVALIDE"
	end
	if not chaine(ex.coupId) then
		return nil, "COUP_INVALIDE"
	end
	if not M.RANGS[ex.rang] then
		return nil, "RANG_INVALIDE"
	end
	if not M.VARIANTES[ex.variante] then
		return nil, "VARIANTE_INVALIDE"
	end
	if not nombreFini(ex.puissance) or ex.puissance < 0 then
		return nil, "PUISSANCE_INVALIDE"
	end
	if not M.SOURCES[ex.source] then
		return nil, "SOURCE_INVALIDE"
	end
	local e = verifierProvenance(ex)
	if e then
		return nil, e
	end
	local r = copie(ex)
	r.tier = r.tier or 1
	r.relances = r.relances or 0
	r.banniere = r.banniere or ""
	r.zoneOrigine = r.zoneOrigine or 1
	r.lie = r.lie == true
	r.favori = r.favori == true
	r.recuLe = r.recuLe or now
	r.nonEchangeableJusqua = r.nonEchangeableJusqua or 0
	return r
end

function M.ajouterExemplaire(p, ex, now)
	local e, err = M.normaliserExemplaire(ex, now)
	if e == nil then
		return nil, err
	end
	if p.coups[e.uuid] ~= nil then
		return nil, "DOUBLON_UUID"
	end
	if M.compter(p.coups) >= M.MAX_COUPS then
		return nil, "PLAFOND_COUPS"
	end
	local r = copie(p)
	r.coups[e.uuid] = e
	return r, "OK"
end

-- Renvoie (nouveau profil, exemplaire retiré) ou (nil, "INTROUVABLE"). Retire aussi des équipes.
function M.retirerExemplaire(p, uuid)
	local ex = p.coups and p.coups[uuid]
	if ex == nil then
		return nil, "INTROUVABLE"
	end
	local r = copie(p)
	r.coups[uuid] = nil
	local eq = {}
	for _, u in ipairs(r.equipes or {}) do
		if u ~= uuid then
			table.insert(eq, u)
		end
	end
	r.equipes = eq
	return r, copie(ex)
end

function M.normaliserNoyau(n, now)
	if type(n) ~= "table" then
		return nil, "NOYAU_INVALIDE"
	end
	if not chaine(n.uuid) then
		return nil, "UUID_INVALIDE"
	end
	if not entier(n.zone) or n.zone < 1 or n.zone > M.ZONES_MAX then
		return nil, "ZONE_INVALIDE"
	end
	if not M.RANGS[n.rang] then
		return nil, "RANG_INVALIDE"
	end
	if not M.SOURCES[n.source] then
		return nil, "SOURCE_INVALIDE"
	end
	local e = verifierProvenance(n)
	if e then
		return nil, e
	end
	local s = n.scelle
	if
		type(s) ~= "table"
		or not chaine(s.coupId)
		or not M.VARIANTES[s.variante]
		or not nombreFini(s.puissance)
		or s.puissance < 0
	then
		return nil, "SCELLE_INVALIDE"
	end
	local r = copie(n)
	r.banniere = r.banniere or ""
	r.obtenuLe = r.obtenuLe or now
	r.reductionS = r.reductionS or 0
	return r
end

function M.ajouterNoyau(p, n, now)
	local e, err = M.normaliserNoyau(n, now)
	if e == nil then
		return nil, err
	end
	if p.noyaux[e.uuid] ~= nil then
		return nil, "DOUBLON_UUID"
	end
	if M.compter(p.noyaux) >= M.MAX_NOYAUX then
		return nil, "PLAFOND_NOYAUX"
	end
	local r = copie(p)
	r.noyaux[e.uuid] = e
	return r, "OK"
end

function M.retirerNoyau(p, uuid)
	local n = p.noyaux and p.noyaux[uuid]
	if n == nil then
		return nil, "INTROUVABLE"
	end
	local r = copie(p)
	r.noyaux[uuid] = nil
	return r, copie(n)
end

-- Vue répliquable au client : sans contenu scellé des Noyaux ni verrou.
function M.versClient(p)
	local r = copie(p)
	r.session = nil
	for _, n in pairs(r.noyaux or {}) do
		n.scelle = nil
	end
	return r
end

return M
