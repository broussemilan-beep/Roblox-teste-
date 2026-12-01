--!nonstrict
-- Admin.luau : commandes d'administration PURES (aucune écriture réelle).
-- Chaque commande renvoie (résultat, nouvelÉtat) : les « effets » sont des descripteurs que le
-- serveur appliquera. Droits = liste d'ids. Journal d'audit append-only chaîné par empreinte FNV-1a.
-- Commandes dangereuses : refusées tant qu'une double confirmation (demande + jeton) n'a pas eu lieu.
-- L'heure (ctx.t, secondes) et l'acteur (ctx.acteur) sont injectés.

local M = {}

M.DELAI_CONFIRMATION = 120 -- secondes de validité d'un jeton de confirmation
M.SEUIL_ACCORD_DANGEREUX = 1000000 -- au-delà, accorder demande une confirmation
M.MONTANT_MAX = 1e12
M.NOYAU_MAX = 100
M.FETE_NOM = "Frappe de l'Admin"
M.FETE_MULT_MIN = 1
M.FETE_MULT_MAX = 5
M.FETE_MULT_DANGEREUX = 3
M.FETE_DUREE_MIN = 60
M.FETE_DUREE_MAX = 7200
M.FETE_DUREE_DANGEREUSE = 3600
M.MOTIF_MAX = 200
M.HASH_INITIAL = "00000000"

local INF = math.huge

local function estFini(x)
	return type(x) == "number" and x == x and x ~= INF and x ~= -INF
end

local function estEntier(x)
	return estFini(x) and math.floor(x) == x
end

local function ensemble(liste)
	local s = {}
	for _, v in ipairs(liste) do
		s[v] = true
	end
	return s
end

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

local gelerTable = table.freeze
local function gelerProfond(v)
	if type(v) ~= "table" or gelerTable == nil then
		return v
	end
	for _, x in pairs(v) do
		gelerProfond(x)
	end
	if not (table.isfrozen and table.isfrozen(v)) then
		gelerTable(v)
	end
	return v
end

M.RESSOURCES = { "Pieces", "Eclats", "Essence", "Jetons", "Noyau" }
M.RARETES = { "Commun", "Rare", "Epique", "Legendaire", "Mythique", "Divin" }
M.RARETES_DANGEREUSES = { "Mythique", "Divin" }
M.FLAGS_DANGEREUX = { "TRADE_ENABLED", "MARKET_ENABLED", "PURCHASES_ENABLED", "SAVE_ENABLED", "RENAISSANCE_ENABLED" }

local RESSOURCES = ensemble(M.RESSOURCES)
local RARETES = ensemble(M.RARETES)
local RARETES_DANG = ensemble(M.RARETES_DANGEREUSES)
local FLAGS_DANG = ensemble(M.FLAGS_DANGEREUX)

-- ===================== Empreinte et sérialisation canonique =====================

local function canon(v)
	local t = type(v)
	if t == "table" then
		local parts = {}
		for k, x in pairs(v) do
			table.insert(parts, canon(k) .. "=" .. canon(x))
		end
		table.sort(parts)
		return "{" .. table.concat(parts, ",") .. "}"
	elseif t == "string" then
		return string.format("%q", v)
	elseif t == "number" then
		if v ~= v then
			return "nan"
		end
		return string.format("%.17g", v)
	end
	return tostring(v)
end
M.canon = canon

-- FNV-1a 32 bits sans dépassement de précision : h * 16777619 = (h << 24) + h * 403
local function fnv(s)
	local h = 2166136261
	for i = 1, #s do
		h = bit32.bxor(h, string.byte(s, i))
		h = (bit32.lshift(h, 24) + (h * 403) % 4294967296) % 4294967296
	end
	return h
end

local function hex(h)
	return string.format("%08x", h)
end

function M.empreinte(s)
	return hex(fnv(s))
end

function M.hashEntree(e)
	local t = {}
	for k, v in pairs(e) do
		if k ~= "hash" then
			t[k] = v
		end
	end
	return hex(fnv(canon(t)))
end

-- Vérifie l'intégrité du chaînage : true, ou false + index de la première entrée fautive
function M.verifierJournal(journal)
	for i, e in ipairs(journal) do
		local prec = i == 1 and M.HASH_INITIAL or journal[i - 1].hash
		if e.seq ~= i or e.precedent ~= prec or e.hash ~= M.hashEntree(e) then
			return false, i
		end
	end
	return true, nil
end

-- ===================== État =====================

function M.nouvelEtat(config)
	config = config or {}
	local admins = {}
	for _, id in ipairs(config.admins or {}) do
		if estEntier(id) and id > 0 then
			admins[id] = true
		end
	end
	return {
		admins = admins,
		flags = copie(config.flags or {}),
		journal = {},
		attente = {},
		executees = {},
		fete = nil,
		confirmationAutreAdmin = config.confirmationAutreAdmin == true,
	}
end

function M.estAdmin(etat, id)
	return etat.admins[id] == true
end

local function cloner(etat)
	local n = {
		admins = {},
		flags = copie(etat.flags),
		journal = {},
		attente = copie(etat.attente),
		executees = copie(etat.executees),
		fete = copie(etat.fete),
		confirmationAutreAdmin = etat.confirmationAutreAdmin,
	}
	for k, v in pairs(etat.admins) do
		n.admins[k] = v
	end
	for i, e in ipairs(etat.journal) do
		n.journal[i] = e -- entrées gelées : partage sans risque (append-only)
	end
	return n
end

-- Purge les jetons expirés (nouvel état ; pas d'entrée de journal)
function M.purger(etat, t)
	local n = cloner(etat)
	for j, a in pairs(etat.attente) do
		if t - a.t > M.DELAI_CONFIRMATION then
			n.attente[j] = nil
		end
	end
	return n
end

-- ===================== Validation des paramètres =====================

local function verifEntier(errs, p, cle, min, max)
	local v = p[cle]
	if v == nil then
		table.insert(errs, cle .. ":manquant")
	elseif not estFini(v) then
		table.insert(errs, cle .. ":type")
	elseif math.floor(v) ~= v then
		table.insert(errs, cle .. ":entier")
	elseif v < min or v > max then
		table.insert(errs, cle .. ":bornes")
	end
end

local function verifNombre(errs, p, cle, min, max)
	local v = p[cle]
	if v == nil then
		table.insert(errs, cle .. ":manquant")
	elseif not estFini(v) then
		table.insert(errs, cle .. ":type")
	elseif v < min or v > max then
		table.insert(errs, cle .. ":bornes")
	end
end

local function verifTexte(errs, p, cle, optionnel, max)
	local v = p[cle]
	if v == nil then
		if not optionnel then
			table.insert(errs, cle .. ":manquant")
		end
	elseif type(v) ~= "string" then
		table.insert(errs, cle .. ":type")
	elseif #v == 0 or #v > max then
		table.insert(errs, cle .. ":longueur")
	end
end

local function verifInconnus(errs, p, autorises)
	local s = ensemble(autorises)
	local l = {}
	for k in pairs(p) do
		if not s[k] then
			table.insert(l, tostring(k) .. ":inconnu")
		end
	end
	table.sort(l)
	for _, e in ipairs(l) do
		table.insert(errs, e)
	end
end

local function validerRessource(p)
	local errs = {}
	verifEntier(errs, p, "joueur", 1, 1e15)
	local r = p.ressource
	if r == nil then
		table.insert(errs, "ressource:manquant")
	elseif type(r) ~= "string" then
		table.insert(errs, "ressource:type")
	elseif not RESSOURCES[r] then
		table.insert(errs, "ressource:valeur")
	end
	verifEntier(errs, p, "montant", 1, r == "Noyau" and M.NOYAU_MAX or M.MONTANT_MAX)
	if r == "Noyau" then
		if p.rarete == nil then
			table.insert(errs, "rarete:manquant")
		elseif type(p.rarete) ~= "string" or not RARETES[p.rarete] then
			table.insert(errs, "rarete:valeur")
		end
	elseif p.rarete ~= nil then
		table.insert(errs, "rarete:interdit")
	end
	verifTexte(errs, p, "motif", true, M.MOTIF_MAX)
	verifInconnus(errs, p, { "joueur", "ressource", "montant", "rarete", "motif" })
	return errs
end

local function effetRessource(typeEffet, p)
	return { { type = typeEffet, joueur = p.joueur, ressource = p.ressource, rarete = p.rarete, montant = p.montant } }
end

-- ===================== Catalogue des commandes =====================

local COMMANDES = {}

COMMANDES.accorder = {
	valider = validerRessource,
	dangereuse = function(p)
		if p.ressource == "Noyau" then
			return RARETES_DANG[p.rarete] == true
		end
		return p.montant > M.SEUIL_ACCORD_DANGEREUX
	end,
	executer = function(_n, p)
		return effetRessource("accorder", p)
	end,
}

COMMANDES.retirer = {
	valider = validerRessource,
	dangereuse = function()
		return true -- retirer est toujours irréversible pour le joueur
	end,
	executer = function(_n, p)
		return effetRessource("retirer", p)
	end,
}

COMMANDES.fete = {
	valider = function(p)
		local errs = {}
		verifNombre(errs, p, "multiplicateur", M.FETE_MULT_MIN, M.FETE_MULT_MAX)
		verifEntier(errs, p, "duree", M.FETE_DUREE_MIN, M.FETE_DUREE_MAX)
		verifInconnus(errs, p, { "multiplicateur", "duree" })
		return errs
	end,
	contexte = function(n, _p, ctx)
		if n.fete and ctx.t < n.fete.fin then
			return "fete_en_cours"
		end
		return nil
	end,
	dangereuse = function(p)
		return p.multiplicateur > M.FETE_MULT_DANGEREUX or p.duree > M.FETE_DUREE_DANGEREUSE
	end,
	executer = function(n, p, ctx)
		n.fete = { debut = ctx.t, fin = ctx.t + p.duree, multiplicateur = p.multiplicateur, par = ctx.acteur }
		return {
			{ type = "fete", nom = M.FETE_NOM, debut = ctx.t, fin = ctx.t + p.duree, multiplicateur = p.multiplicateur },
		}
	end,
}

COMMANDES.flag = {
	valider = function(p)
		local errs = {}
		local nom = p.nom
		if nom == nil then
			table.insert(errs, "nom:manquant")
		elseif type(nom) ~= "string" then
			table.insert(errs, "nom:type")
		elseif #nom > 64 or string.match(nom, "^[A-Z][A-Z0-9_]*$") == nil then
			table.insert(errs, "nom:format")
		end
		local v = p.valeur
		if v == nil then
			table.insert(errs, "valeur:manquant")
		elseif type(v) ~= "boolean" and not estFini(v) then
			table.insert(errs, "valeur:type")
		end
		verifInconnus(errs, p, { "nom", "valeur" })
		return errs
	end,
	inchange = function(n, p)
		return n.flags[p.nom] == p.valeur
	end,
	dangereuse = function(p)
		return FLAGS_DANG[p.nom] == true
	end,
	executer = function(n, p)
		local avant = n.flags[p.nom]
		n.flags[p.nom] = p.valeur
		return { { type = "flag", nom = p.nom, avant = avant, apres = p.valeur } }
	end,
}

COMMANDES.restaurer = {
	valider = function(p)
		local errs = {}
		verifEntier(errs, p, "joueur", 1, 1e15)
		verifEntier(errs, p, "version", 1, 1e9)
		verifTexte(errs, p, "motif", false, M.MOTIF_MAX)
		verifInconnus(errs, p, { "joueur", "version", "motif" })
		return errs
	end,
	contexte = function(_n, p, ctx)
		-- versions disponibles injectées (facultatif) : ctx.versions[joueur] = { 1, 2, ... }
		if type(ctx.versions) == "table" then
			local liste = ctx.versions[p.joueur]
			if type(liste) ~= "table" then
				return "version_inconnue"
			end
			for _, v in ipairs(liste) do
				if v == p.version then
					return nil
				end
			end
			return "version_inconnue"
		end
		return nil
	end,
	dangereuse = function()
		return true
	end,
	executer = function(_n, p)
		return { { type = "restaurer_profil", joueur = p.joueur, version = p.version } }
	end,
}

M.COMMANDES = {}
for nom in pairs(COMMANDES) do
	table.insert(M.COMMANDES, nom)
end
table.sort(M.COMMANDES)

-- ===================== Exécution =====================

local function terminer(n, base, statut, raison, extra)
	extra = extra or {}
	local prec = #n.journal > 0 and n.journal[#n.journal].hash or M.HASH_INITIAL
	local e = {
		seq = #n.journal + 1,
		t = base.t,
		acteur = base.acteur,
		commande = base.commande,
		id = base.id,
		params = copie(base.params),
		statut = statut,
		raison = raison,
		jeton = extra.jeton,
		demandePar = extra.demandePar,
		confirmePar = extra.confirmePar,
		details = copie(extra.details),
		effets = copie(extra.effets),
		precedent = prec,
	}
	e.hash = M.hashEntree(e)
	gelerProfond(e)
	n.journal[#n.journal + 1] = e
	return {
		statut = statut,
		raison = raison,
		jeton = extra.jeton,
		details = copie(extra.details),
		effets = copie(extra.effets) or {},
		entree = e,
	}, n
end

-- cmd = { type, params, id? (idempotence), confirmation? (jeton) } ; ctx = { t, acteur, versions? }
function M.executer(etat, cmd, ctx)
	local n = cloner(etat)
	ctx = type(ctx) == "table" and ctx or {}
	local t, acteur = ctx.t, ctx.acteur
	local estCmd = type(cmd) == "table"
	local typeCmd = estCmd and cmd.type or nil
	local params = estCmd and type(cmd.params) == "table" and cmd.params or nil
	local idc = estCmd and cmd.id or nil
	local base = {
		t = estFini(t) and t or nil,
		acteur = estFini(acteur) and acteur or nil,
		commande = type(typeCmd) == "string" and typeCmd or nil,
		id = type(idc) == "string" and idc or nil,
		params = params,
	}
	local function refus(raison, details)
		return terminer(n, base, "refuse", raison, { details = details })
	end

	if not estFini(t) or t < 0 or not estEntier(acteur) or acteur <= 0 then
		return refus("contexte")
	end
	if not n.admins[acteur] then
		return refus("droits")
	end
	if idc ~= nil and (type(idc) ~= "string" or #idc == 0) then
		return refus("parametres", { "id:type" })
	end
	if idc ~= nil and n.executees[idc] then
		return terminer(n, base, "deja_execute", nil)
	end
	local d = type(typeCmd) == "string" and COMMANDES[typeCmd] or nil
	if d == nil then
		return refus("commande_inconnue")
	end
	if params == nil then
		return refus("parametres", { "params:absents" })
	end
	local errs = d.valider(params)
	if #errs > 0 then
		return refus("parametres", errs)
	end

	local jetonUtilise, demandePar = nil, nil
	if cmd.confirmation ~= nil then
		local j = cmd.confirmation
		local a = type(j) == "string" and n.attente[j] or nil
		if a == nil then
			return refus("jeton_inconnu")
		end
		if t < a.t or t - a.t > M.DELAI_CONFIRMATION then
			n.attente[j] = nil
			return refus("jeton_expire")
		end
		if a.commande ~= typeCmd or a.canon ~= canon(params) or a.id ~= base.id then
			return refus("confirmation_differente")
		end
		if n.confirmationAutreAdmin and a.acteur == acteur then
			return refus("meme_admin")
		end
		jetonUtilise, demandePar = j, a.acteur
	end

	local raisonCtx = d.contexte and d.contexte(n, params, ctx) or nil
	if raisonCtx then
		return refus(raisonCtx)
	end
	if d.inchange and d.inchange(n, params) then
		if jetonUtilise then
			n.attente[jetonUtilise] = nil
		end
		if base.id then
			n.executees[base.id] = true
		end
		return terminer(n, base, "inchange", nil, { jeton = jetonUtilise })
	end
	if jetonUtilise == nil and d.dangereuse(params) then
		local jeton = "J" .. M.empreinte(canon({ acteur, t, typeCmd, params, #n.journal + 1, base.id or "" }))
		n.attente[jeton] = { t = t, acteur = acteur, commande = typeCmd, canon = canon(params), id = base.id }
		return terminer(n, base, "confirmation_requise", nil, { jeton = jeton })
	end

	if jetonUtilise then
		n.attente[jetonUtilise] = nil
	end
	local effets = d.executer(n, params, { t = t, acteur = acteur })
	if base.id then
		n.executees[base.id] = true
	end
	return terminer(n, base, "execute", nil, {
		effets = effets,
		jeton = jetonUtilise,
		demandePar = demandePar,
		confirmePar = jetonUtilise and acteur or nil,
	})
end

-- Fête active à l'instant t (ou nil)
function M.feteActive(etat, t)
	if etat.fete and t >= etat.fete.debut and t < etat.fete.fin then
		return copie(etat.fete)
	end
	return nil
end

return M
