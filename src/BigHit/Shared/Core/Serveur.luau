--!nonstrict
-- Serveur : couche serveur de BIG HIT en logique pure.
-- Toute dépendance au moteur passe par une « plateforme » injectée :
--   plateforme.now()        -> heure serveur (s)
--   plateforme.ping(joueur) -> ping (s)
--   plateforme.rng()        -> [0,1)
--   plateforme.store        -> DataStore (réel ou simulé), transmis tel quel à Profil
--   plateforme.policy(j)    -> informations de politique brutes (pour Politique.pour)
--   plateforme.flags        -> configuration des interrupteurs (table ou fonction)
--   plateforme.contenu      -> données de jeu (zones, etc.) transmises à Lancer/Renaissance
--   plateforme.jobId        -> identifiant du serveur (verrou de profil)
--   plateforme.journal(evt) -> (optionnel) puits de journalisation
--   plateforme.modules      -> (optionnel, tests) remplacement de modules par des espions
-- Ordre des gardes de chaque remote :
--   politique -> flags -> débit -> validation du type -> profil chargé -> logique.
-- Réponses structurées : { ok = bool, code = string, donnees = table|nil }.
-- Le client ne fournit JAMAIS de distance, de bande ni de rebonds : tout est recalculé ici.

local Profil = require(script.Parent.Profil)
local Achats = require(script.Parent.Achats)
local Politique = require(script.Parent.Politique)
local Incubation = require(script.Parent.Incubation)
local Flags = require(script.Parent.Flags)
local Perfect = require(script.Parent.Perfect)
local AntiTriche = require(script.Parent.AntiTriche)
local Force = require(script.Parent.Force)
local Renaissance = require(script.Parent.Renaissance)
local Lancer = require(script.Parent.Lancer)

local M = {}

M.DELAI_ENTRE_LANCERS_S = 2.5 -- §6.2 : au moins 2,5 s entre deux lancers
M.DT_MAX_FRAPPES_S = 2 -- crédit de temps maximal par paquet de frappes (pas d'accumulation)
M.N_MAX_FRAPPES = 20
M.CHAINE_MAX = 64 -- §6.1 : chaînes de plus de 64 caractères rejetées
M.EQUIPES_MAX = 5
M.MAX_JOURNAL = 200
M.DUREE_VOL_DEFAUT_S = 2.5
M.PING_MAX_S = 1
M.SEUIL_SUSPICION = 5 -- §7.3 : exclusion des classements, jamais de bannissement
M.EPSILON = 1e-9

-- §6.2 : capacité / recharge (jetons par seconde) et interrupteur associé
M.REMOTES = {
	Frappes = { capacite = 6, recharge = 2, flag = "ENTRAINEMENT_ENABLED" },
	DebutCharge = { capacite = 2, recharge = 0.5, flag = "LANCER_ENABLED" },
	Relache = { capacite = 2, recharge = 0.4, flag = "LANCER_ENABLED" },
	OuvrirNoyau = { capacite = 4, recharge = 1, flag = "NOYAUX_ENABLED" },
	Placer = { capacite = 2, recharge = 0.5, flag = "COUPS_ENABLED" },
	Equiper = { capacite = 2, recharge = 0.5, flag = "COUPS_ENABLED" },
	Acheter = { capacite = 4, recharge = 2, flag = "ACHATS_ENABLED" },
	Renaissance = { capacite = 1, recharge = 0.1, flag = "RENAISSANCE_ENABLED" },
}

local REELS = {
	Profil = Profil,
	Achats = Achats,
	Politique = Politique,
	Incubation = Incubation,
	Flags = Flags,
	Perfect = Perfect,
	AntiTriche = AntiTriche,
	Force = Force,
	Renaissance = Renaissance,
	Lancer = Lancer,
}

---------------------------------------------------------------------------
-- Outils purs
---------------------------------------------------------------------------

local function estFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function estEntier(x, a, b)
	return estFini(x) and x % 1 == 0 and x >= a and x <= b
end

local function estChaine(s)
	return type(s) == "string" and #s >= 1 and #s <= M.CHAINE_MAX
end

local function num(x, defaut)
	if estFini(x) then
		return x
	end
	return defaut
end

local function copieSuperficielle(t)
	local c = {}
	for k, v in pairs(t) do
		c[k] = v
	end
	return c
end

-- Nouvelle table = t + modifications (t n'est jamais modifiée)
local function avec(t, modifs)
	local c = copieSuperficielle(t)
	for k, v in pairs(modifs) do
		c[k] = v
	end
	return c
end

function M.reponse(ok, code, donnees)
	return { ok = ok, code = code, donnees = donnees }
end
local rep = M.reponse

-- Table « plate » : uniquement les clés autorisées, aucune valeur table/fonction
local function plate(c, cles)
	if type(c) ~= "table" then
		return false
	end
	for k, v in pairs(c) do
		if type(k) ~= "string" or not cles[k] then
			return false
		end
		local tv = type(v)
		if tv ~= "number" and tv ~= "string" and tv ~= "boolean" then
			return false
		end
	end
	return true
end

-- Liste séquentielle de 0..max chaînes valides
local function listeChaines(t, max)
	if type(t) ~= "table" then
		return false
	end
	local n = 0
	for k, v in pairs(t) do
		n += 1
		if n > max then
			return false
		end
		if type(k) ~= "number" or k % 1 ~= 0 or k < 1 or k > max then
			return false
		end
		if not estChaine(v) then
			return false
		end
	end
	for i = 1, n do
		if t[i] == nil then
			return false
		end
	end
	return true
end

local VALIDATEURS = {
	Frappes = function(c)
		return plate(c, { n = true }) and estEntier(c.n, 0, M.N_MAX_FRAPPES)
	end,
	DebutCharge = function(c)
		return c == nil or plate(c, {})
	end,
	Relache = function(c)
		return plate(c, { tClient = true }) and estFini(c.tClient)
	end,
	OuvrirNoyau = function(c)
		return plate(c, { uuid = true, payant = true })
			and estChaine(c.uuid)
			and (c.payant == nil or type(c.payant) == "boolean")
	end,
	Placer = function(c)
		return plate(c, { uuid = true, emplacement = true })
			and estChaine(c.uuid)
			and estEntier(c.emplacement, 1, M.EQUIPES_MAX)
	end,
	Equiper = function(c)
		if type(c) ~= "table" then
			return false
		end
		for k in pairs(c) do
			if k ~= "uuids" then
				return false
			end
		end
		return listeChaines(c.uuids, M.EQUIPES_MAX)
	end,
	Acheter = function(c)
		return plate(c, { type = true }) and (c.type == "entr" or c.type == "lanc")
	end,
	Renaissance = function(c)
		return plate(c, { confirme = true }) and c.confirme == true
	end,
}

-- Validation de type d'une charge utile (pure)
function M.valider(nom, charge)
	local v = VALIDATEURS[nom]
	if v == nil then
		return false
	end
	local ok, r = pcall(v, charge)
	return ok and r == true
end

-- Seau à jetons (pur) : nouvel état plein
function M.seauNouveau(capacite, now)
	return { jetons = capacite, t = now }
end

-- Prend un jeton ; renvoie (accepte, nouveauSeau). L'ancien seau n'est pas modifié.
-- Une horloge qui recule ne recharge rien.
function M.seauPrendre(seau, capacite, recharge, now)
	local jetons, t = capacite, now
	if seau ~= nil then
		local dt = now - seau.t
		if not estFini(dt) or dt < 0 then
			dt = 0
			t = seau.t
		end
		jetons = math.min(capacite, seau.jetons + dt * recharge)
	end
	if jetons >= 1 - M.EPSILON then
		return true, { jetons = math.max(0, jetons - 1), t = t }
	end
	return false, { jetons = jetons, t = t }
end

---------------------------------------------------------------------------
-- Adaptateurs de formes de retour (signatures connues, formes de retour non documentées)
---------------------------------------------------------------------------

local function extraireProfil(a, b, ancien)
	if type(a) == "table" then
		if type(a.profil) == "table" then
			return a.profil
		end
		if a.ok == false or a.erreur ~= nil or (a.statut ~= nil and a.statut ~= "ok") then
			return nil
		end
		return a
	end
	if type(b) == "table" then
		if type(b.profil) == "table" then
			return b.profil
		end
		return b
	end
	return ancien
end

local function extraireExemplaire(a, b)
	if type(a) == "table" then
		if type(a.exemplaire) == "table" then
			return a.exemplaire
		end
		if a.etat == "revele" and type(b) == "table" then
			return b
		end
		return a
	end
	if type(b) == "table" then
		return b.exemplaire or b
	end
	return nil
end

local function decisionAchat(a, b)
	if type(a) == "string" then
		return a, (type(b) == "table" and (b.profil or b)) or nil
	end
	if type(a) == "table" then
		if type(a.decision) == "string" then
			return a.decision, a.profil
		end
		if type(b) == "string" then
			return b, a
		end
	end
	return nil, nil
end

local function lireJugement(a, b, c, tDebut, tRecu)
	local qualite, ecart, tRetenu, accepte, niveau
	if type(a) == "table" then
		qualite = a.qualite or a.rang
		ecart = a.ecart or a.ecartS
		tRetenu = a.tRetenu
		accepte = a.accepte
		if accepte == nil then
			accepte = a.tClientAccepte
		end
		niveau = a.niveauCharge
	else
		qualite, ecart, tRetenu = a, b, c
	end
	if not estFini(tRetenu) then
		tRetenu = tRecu
	end
	-- Jamais en faveur du client : borné à [tDebut - 0,05 ; tRecu]
	tRetenu = math.max(tDebut - 0.05, math.min(tRecu, tRetenu))
	return qualite, ecart, tRetenu, accepte, niveau
end

local function trouver(coll, uuid)
	if type(coll) ~= "table" then
		return nil
	end
	local direct = coll[uuid]
	if type(direct) == "table" then
		return direct
	end
	for _, x in pairs(coll) do
		if type(x) == "table" and x.uuid == uuid then
			return x
		end
	end
	return nil
end

local function nomConnu(noms, nom)
	if type(noms) ~= "table" then
		return true
	end
	if noms[nom] ~= nil then
		return true
	end
	for _, v in pairs(noms) do
		if v == nom then
			return true
		end
	end
	return false
end

local function idDe(joueur)
	local tj = type(joueur)
	if tj ~= "table" and tj ~= "userdata" then
		return nil
	end
	local ok, id = pcall(function()
		return joueur.UserId or joueur.userId
	end)
	if ok and estFini(id) then
		return id
	end
	return nil
end

local function equipesListe(p)
	local eq = type(p.equipes) == "table" and p.equipes or {}
	local out = {}
	for i = 1, M.EQUIPES_MAX do
		if eq[i] ~= nil then
			out[i] = eq[i]
		end
	end
	return out
end

local function coupsEquipes(p)
	local out = {}
	local eq = equipesListe(p)
	for i = 1, M.EQUIPES_MAX do
		local u = eq[i]
		if u ~= nil then
			local ex = trouver(p.coups, u)
			if ex then
				table.insert(out, ex)
			end
		end
	end
	return out
end

-- Politique : prédicats par remote (lus sur la charge brute, de façon défensive)
local PREDICATS_POLITIQUE = {
	OuvrirNoyau = function(Pol, pol, c)
		if type(c) == "table" and c.payant == true then
			if pol == nil then
				return false
			end
			local ok, r = pcall(Pol.peutAcheterNoyauPayant, pol)
			return ok and r == true
		end
		return true
	end,
}

---------------------------------------------------------------------------
-- Instance
---------------------------------------------------------------------------

local Methodes = {}
Methodes.__index = Methodes

function M.nouveau(plateforme, options)
	assert(type(plateforme) == "table", "Serveur.nouveau : plateforme requise")
	local inj = type(plateforme.modules) == "table" and plateforme.modules or {}
	local mods = {}
	for nom, reel in pairs(REELS) do
		mods[nom] = inj[nom] or reel
	end
	return setmetatable({
		p = plateforme,
		opts = options or {},
		mods = mods,
		joueurs = {},
		seaux = {},
		enChargement = {},
		journal = {},
	}, Methodes)
end

function Methodes:_now()
	local f = self.p.now
	if type(f) ~= "function" then
		return 0
	end
	local ok, t = pcall(f)
	if ok and estFini(t) then
		return t
	end
	return 0
end

function Methodes:_jobId()
	return self.p.jobId or "local"
end

function Methodes:_journaliser(evt)
	local j = self.journal
	table.insert(j, evt)
	while #j > M.MAX_JOURNAL do
		table.remove(j, 1)
	end
	if type(self.p.journal) == "function" then
		pcall(self.p.journal, evt)
	end
end

function Methodes:journaux()
	return self.journal
end

function Methodes:_ping(joueur)
	local f = self.p.ping
	if type(f) ~= "function" then
		return 0
	end
	local ok, v = pcall(f, joueur)
	if not ok or not estFini(v) or v < 0 then
		return 0
	end
	return math.min(v, M.PING_MAX_S)
end

function Methodes:_politique(joueur)
	local info = nil
	if type(self.p.policy) == "function" then
		local ok, i = pcall(self.p.policy, joueur)
		if ok then
			info = i
		end
	end
	local okP, pol = pcall(self.mods.Politique.pour, info)
	if okP and type(pol) == "table" then
		return pol
	end
	return nil
end

function Methodes:_flagActif(nom)
	if nom == nil then
		return true
	end
	local cfg = self.p.flags
	if type(cfg) == "function" then
		local ok, c = pcall(cfg)
		cfg = ok and c or nil
	end
	if cfg == nil then
		return true
	end
	local F = self.mods.Flags
	if not nomConnu(F.NOMS, nom) then
		return true -- interrupteur inconnu du module : rien à couper
	end
	local okL, flags = pcall(F.lire, cfg)
	if not okL or type(flags) ~= "table" then
		flags = cfg
	end
	local okA, actif = pcall(F.actif, flags, nom)
	if not okA then
		return true
	end
	return actif ~= false
end

function Methodes:_contenu()
	return self.p.contenu or self.opts.contenu
end

function Methodes:_forceParSeconde(p, now)
	local A = self.mods.Achats
	local okPass, pass = pcall(A.aPass, p, "force_x2")
	local okB, boosts = pcall(A.boostsActifs, p, now)
	local ok, f = pcall(
		self.mods.Force.forceParSeconde,
		num(p.palierEntr, 0),
		1,
		(okB and boosts) or {},
		okPass and pass == true,
		self.opts.cfgForce
	)
	if ok and estFini(f) and f >= 0 then
		return f
	end
	return 1
end

function Methodes:_emplacements(p)
	local ok, n = pcall(self.mods.Renaissance.emplacementsCoups, num(p.renaissances, 0), self.opts.cfgRenaissance)
	if ok and estFini(n) then
		return math.max(0, math.min(M.EQUIPES_MAX, math.floor(n)))
	end
	return 3
end

function Methodes:profil(joueur)
	local uid = idDe(joueur)
	local j = uid and self.joueurs[uid]
	return j and j.profil or nil
end

function Methodes:etat(joueur)
	local uid = idDe(joueur)
	return uid and self.joueurs[uid] or nil
end

---------------------------------------------------------------------------
-- Cycle de vie des joueurs
---------------------------------------------------------------------------

function Methodes:joueurArrive(joueur)
	local uid = idDe(joueur)
	if uid == nil then
		return rep(false, "joueur_invalide")
	end
	if self.joueurs[uid] or self.enChargement[uid] then
		return rep(false, "deja_charge")
	end
	self.enChargement[uid] = true
	local now = self:_now()
	local P = self.mods.Profil
	local okCle, cle = pcall(P.cle, uid)
	if not okCle or cle == nil then
		cle = tostring(uid)
	end
	local profil = nil
	if self.p.store ~= nil then
		local ok, a, b = pcall(P.charger, self.p.store, cle, self:_jobId(), now, self.opts.optsProfil)
		if ok then
			profil = extraireProfil(a, b, nil)
		end
	else
		local ok, a = pcall(P.nouveau, now)
		if ok and type(a) == "table" then
			profil = a
		end
	end
	self.enChargement[uid] = nil
	if type(profil) ~= "table" then
		self:_journaliser({ t = now, uid = uid, code = "chargement_echoue" })
		return rep(false, "chargement_echoue")
	end
	local okA, anti = pcall(self.mods.AntiTriche.nouveau)
	self.joueurs[uid] = {
		joueur = joueur,
		profil = profil,
		cle = cle,
		anti = (okA and type(anti) == "table") and anti or {},
		suspicion = 0,
		exclusClassements = false,
		arrivee = now,
		derniereFrappe = now,
		tDebutCharge = nil,
		dernierLancer = -math.huge,
		finVol = -math.huge,
	}
	return rep(true, "ok", { cle = cle })
end

function Methodes:joueurPart(joueur)
	local uid = idDe(joueur)
	local j = uid and self.joueurs[uid]
	if not j then
		return rep(false, "absent")
	end
	-- Retiré AVANT la sauvegarde : plus aucune action acceptée pendant l'écriture
	self.joueurs[uid] = nil
	self.seaux[uid] = nil
	local sauvegardeOk = true
	if self.p.store ~= nil then
		local ok, a = pcall(self.mods.Profil.liberer, self.p.store, j.cle, j.profil, self:_jobId(), self:_now(), self.opts.optsProfil)
		sauvegardeOk = ok and a ~= false and not (type(a) == "table" and a.ok == false)
	end
	if not sauvegardeOk then
		self:_journaliser({ t = self:_now(), uid = uid, code = "sauvegarde_echouee" })
		return rep(false, "sauvegarde_echouee")
	end
	return rep(true, "ok")
end

function Methodes:sauvegarderTous()
	local n = 0
	if self.p.store == nil then
		return n
	end
	for uid, j in pairs(self.joueurs) do
		local ok, a = pcall(self.mods.Profil.sauvegarder, self.p.store, j.cle, j.profil, self:_jobId(), self:_now(), self.opts.optsProfil)
		if ok and a ~= false then
			n += 1
		else
			self:_journaliser({ t = self:_now(), uid = uid, code = "sauvegarde_echouee" })
		end
	end
	return n
end

---------------------------------------------------------------------------
-- Gestionnaires métier (appelés après toutes les gardes)
---------------------------------------------------------------------------

local G = {}

function G.Frappes(self, j, joueur, c, now)
	local dt = now - j.derniereFrappe
	if not estFini(dt) or dt < 0 then
		dt = 0
	end
	dt = math.min(dt, M.DT_MAX_FRAPPES_S)
	j.derniereFrappe = math.max(j.derniereFrappe, now)
	local fParS = self:_forceParSeconde(j.profil, now)
	local g = self.mods.Force.gainFrappes(c.n, dt, fParS, self.opts.cfgForce)
	local gain = type(g) == "table" and (g.gain or g.force) or g
	if not estFini(gain) or gain < 0 then
		gain = 0
	end
	j.profil = avec(j.profil, { force = num(j.profil.force, 0) + gain })
	return rep(true, "ok", { gain = gain, force = j.profil.force })
end

function G.DebutCharge(self, j, joueur, c, now)
	if now < j.finVol then
		return rep(false, "lancer_en_vol")
	end
	j.tDebutCharge = now
	return rep(true, "ok", { tDebutCharge = now })
end

function G.Relache(self, j, joueur, c, now)
	local tDebut = j.tDebutCharge
	if tDebut == nil then
		return rep(false, "pas_de_charge")
	end
	j.tDebutCharge = nil -- une charge = un relâché, même en cas de refus
	if now - j.dernierLancer < M.DELAI_ENTRE_LANCERS_S then
		return rep(false, "trop_tot")
	end
	local ping = self:_ping(joueur)
	local a, b, cc = self.mods.Perfect.juger(tDebut, c.tClient, now, ping, self.opts.cfgPerfect)
	local qualite, ecart, tRetenu, accepte, niveau = lireJugement(a, b, cc, tDebut, now)

	-- Anti-triche branché à CHAQUE relâché jugé (avant la résolution)
	local ev = {
		type = "lancer",
		t = now,
		tDebutCharge = tDebut,
		tClient = c.tClient,
		tRecu = now,
		tRetenu = tRetenu,
		ping = ping,
		tolerance = math.min(0.60, ping + 0.12),
		qualite = qualite,
		ecart = ecart,
		accepte = accepte,
	}
	local AT = self.mods.AntiTriche
	local okE, nouvelAnti = pcall(AT.enregistrer, j.anti, ev, self.opts.cfgAntiTriche)
	if okE and type(nouvelAnti) == "table" then
		j.anti = nouvelAnti
	end
	local okS, s = pcall(AT.suspicion, j.anti, self.opts.cfgAntiTriche)
	local score = okS and (type(s) == "table" and (s.score or s.suspicion) or s) or 0
	if estFini(score) then
		j.suspicion = score
		if score >= M.SEUIL_SUSPICION and not j.exclusClassements then
			j.exclusClassements = true
			self:_journaliser({ t = now, uid = idDe(joueur), code = "suspicion", score = score })
		end
	end

	if not estFini(niveau) then
		local okN, n = pcall(self.mods.Perfect.niveauCharge, tRetenu - tDebut, self.opts.cfgPerfect)
		niveau = (okN and estFini(n)) and n or 0
	end

	-- Entrée de Lancer.resoudre construite UNIQUEMENT depuis le profil et le jugement serveur
	local p = j.profil
	local okPass, passPieces = pcall(self.mods.Achats.aPass, p, "pieces_x2")
	passPieces = okPass and passPieces == true
	local okB, boosts = pcall(self.mods.Achats.boostsActifs, p, now)
	local e = {
		force = num(p.force, 0),
		gradeLancement = num(p.gradeLancement, 1),
		zone = num(p.zone, 1),
		renaissances = num(p.renaissances, 0),
		qualite = qualite,
		ecart = ecart,
		niveauCharge = niveau,
		coups = coupsEquipes(p),
		boosts = (okB and boosts) or {},
		passPieces = passPieces,
	}
	local r = self.mods.Lancer.resoudre(e, self:_contenu(), self.opts.cfgLancer, self.p.rng)
	if type(r) ~= "table" then
		error("Lancer.resoudre : résultat invalide")
	end
	local gainPieces = r.pieces
	if not estFini(gainPieces) then
		local okP, gp = pcall(self.mods.Force.piecesParLancer, e.force, e.gradeLancement, qualite, passPieces, self.opts.cfgForce)
		gainPieces = (okP and estFini(gp)) and gp or 0
	end
	gainPieces = math.max(0, gainPieces)
	local okD, duree = pcall(self.mods.Lancer.dureeVol, r, self.opts.cfgVisuel)
	if not okD or not estFini(duree) or duree < 0 then
		duree = M.DUREE_VOL_DEFAUT_S
	end
	j.dernierLancer = now
	j.finVol = now + duree
	-- Gains crédités immédiatement (§9 : rien n'est perdu si le joueur part)
	j.profil = avec(p, { pieces = num(p.pieces, 0) + gainPieces })
	return rep(true, "ok", {
		resultat = r,
		qualite = qualite,
		tRelache = tRetenu,
		pieces = gainPieces,
		finVol = j.finVol,
	})
end

function G.OuvrirNoyau(self, j, joueur, c, now)
	local p = j.profil
	local n = trouver(p.noyaux, c.uuid)
	if not n then
		return rep(false, "introuvable")
	end
	local I = self.mods.Incubation
	if not I.estMur(n, now) then
		if c.payant == true then
			local okP, prix = pcall(I.prixNoyau, n, now, nil, self.opts.cfgIncubation)
			return rep(false, "achat_requis", { uuid = c.uuid, prix = okP and prix or nil })
		end
		return rep(false, "pas_mur")
	end
	local a, b = I.reveler(n, now, self.opts.cfgIncubation)
	local ex = extraireExemplaire(a, b)
	if type(ex) ~= "table" then
		return rep(false, "revelation_echouee")
	end
	local P = self.mods.Profil
	local p2 = extraireProfil(P.retirerNoyau(p, c.uuid))
	if type(p2) ~= "table" or trouver(p2.noyaux, c.uuid) ~= nil then
		error("Profil.retirerNoyau : noyau non retiré") -- évite toute révélation multiple
	end
	local p3 = extraireProfil(P.ajouterExemplaire(p2, ex, now))
	if type(p3) ~= "table" then
		error("Profil.ajouterExemplaire : profil invalide")
	end
	j.profil = p3
	return rep(true, "ok", { exemplaire = ex })
end

function G.Equiper(self, j, joueur, c, now)
	local p = j.profil
	local vu = {}
	for _, u in ipairs(c.uuids) do
		if vu[u] then
			return rep(false, "doublon")
		end
		vu[u] = true
	end
	for _, u in ipairs(c.uuids) do
		if not trouver(p.coups, u) then
			return rep(false, "non_possede")
		end
	end
	if #c.uuids > self:_emplacements(p) then
		return rep(false, "emplacements")
	end
	local eq = {}
	for i, u in ipairs(c.uuids) do
		eq[i] = u
	end
	j.profil = avec(p, { equipes = eq })
	return rep(true, "ok", { equipes = eq })
end

function G.Placer(self, j, joueur, c, now)
	local p = j.profil
	if c.emplacement > self:_emplacements(p) then
		return rep(false, "emplacements")
	end
	if not trouver(p.coups, c.uuid) then
		return rep(false, "non_possede")
	end
	local ancien = equipesListe(p)
	local eq = {}
	for i = 1, M.EQUIPES_MAX do
		if ancien[i] ~= nil and ancien[i] ~= c.uuid then
			eq[i] = ancien[i]
		end
	end
	eq[c.emplacement] = c.uuid
	j.profil = avec(p, { equipes = eq })
	return rep(true, "ok", { equipes = eq })
end

function G.Acheter(self, j, joueur, c, now)
	local p = j.profil
	local F = self.mods.Force
	local cout, modifs
	if c.type == "entr" then
		local k = num(p.palierEntr, 0) + 1
		cout = F.coutPalier(k, self.opts.cfgForce)
		modifs = { palierEntr = k }
	else
		local g = num(p.gradeLancement, 1) + 1
		cout = F.coutGradeLancement(g, self.opts.cfgForce)
		modifs = { gradeLancement = g }
	end
	if not estFini(cout) or cout < 0 then
		return rep(false, "palier_inexistant")
	end
	if type(self.opts.palierDebloque) == "function" and not self.opts.palierDebloque(p, c.type, modifs) then
		return rep(false, "palier_verrouille")
	end
	local pieces = num(p.pieces, 0)
	if pieces < cout then
		return rep(false, "pieces_insuffisantes", { cout = cout })
	end
	modifs.pieces = pieces - cout
	j.profil = avec(p, modifs)
	return rep(true, "ok", { cout = cout, pieces = modifs.pieces })
end

function G.Renaissance(self, j, joueur, c, now)
	local p = j.profil
	local R = self.mods.Renaissance
	local a = R.disponible(p, self:_contenu(), self.opts.cfgRenaissance)
	local dispo = a == true or (type(a) == "table" and (a.ok == true or a.disponible == true))
	if not dispo then
		return rep(false, "indisponible")
	end
	local p2 = extraireProfil(R.appliquer(p))
	if type(p2) ~= "table" or p2 == p then
		error("Renaissance.appliquer : profil invalide")
	end
	j.profil = p2
	j.tDebutCharge = nil
	return rep(true, "ok", { renaissances = p2.renaissances })
end

---------------------------------------------------------------------------
-- Point d'entrée des remotes
---------------------------------------------------------------------------

function Methodes:_refus(uid, nom, code, now)
	self:_journaliser({ t = now, uid = uid, remote = nom, code = code })
	return rep(false, code)
end

function Methodes:traiter(joueur, nom, charge)
	local spec = M.REMOTES[nom]
	if spec == nil then
		return rep(false, "remote_inconnu")
	end
	local uid = idDe(joueur)
	if uid == nil then
		return rep(false, "joueur_invalide")
	end
	local now = self:_now()

	-- ① politique
	local pol = self:_politique(joueur)
	local pred = PREDICATS_POLITIQUE[nom]
	if pred and not pred(self.mods.Politique, pol, charge) then
		return self:_refus(uid, nom, "politique", now)
	end
	-- ② interrupteurs
	if not self:_flagActif(spec.flag) then
		return self:_refus(uid, nom, "desactive", now)
	end
	-- ③ débit (le jeton est consommé même si la charge est invalide)
	local seaux = self.seaux[uid]
	if seaux == nil then
		seaux = {}
		self.seaux[uid] = seaux
	end
	local okD, nouveau = M.seauPrendre(seaux[nom], spec.capacite, spec.recharge, now)
	seaux[nom] = nouveau
	if not okD then
		return self:_refus(uid, nom, "debit", now)
	end
	-- ④ validation du type
	if not M.valider(nom, charge) then
		return self:_refus(uid, nom, "type_invalide", now)
	end
	-- ⑤ profil chargé
	local j = self.joueurs[uid]
	if not j then
		return self:_refus(uid, nom, "profil_non_charge", now)
	end
	-- ⑥ logique
	local ok, r = pcall(G[nom], self, j, joueur, charge, now, pol)
	if not ok then
		self:_journaliser({ t = now, uid = uid, remote = nom, code = "erreur_interne", erreur = tostring(r) })
		return rep(false, "erreur_interne")
	end
	if not r.ok then
		self:_journaliser({ t = now, uid = uid, remote = nom, code = r.code })
	end
	return r
end

-- Reçus Robux (MarketplaceService.ProcessReceipt) : jamais déclenchés par un remote client.
-- Renvoie "PurchaseGranted" ou "NotProcessedYet".
function Methodes:traiterRecu(recu)
	local NON = self.mods.Profil.ACHAT_NON_TRAITE or "NotProcessedYet"
	if type(recu) ~= "table" then
		return NON
	end
	local uid = recu.PlayerId
	local j = estFini(uid) and self.joueurs[uid] or nil
	if not j then
		return NON
	end
	local now = self:_now()
	local A = self.mods.Achats
	local ctx = { userId = uid, politique = self:_politique(j.joueur) }
	local ok, a, b = pcall(A.traiter, j.profil, recu, self.opts.catalogue or A.CATALOGUE, now, ctx)
	if not ok then
		self:_journaliser({ t = now, uid = uid, code = "achat_erreur", erreur = tostring(a) })
		return NON
	end
	local decision, p2 = decisionAchat(a, b)
	if decision == nil then
		return NON
	end
	local sauvegardeOk = true
	if type(p2) == "table" and p2 ~= j.profil then
		j.profil = p2
		if self.p.store ~= nil then
			local okS, s = pcall(self.mods.Profil.sauvegarder, self.p.store, j.cle, p2, self:_jobId(), now, self.opts.optsProfil)
			sauvegardeOk = okS and s ~= false and not (type(s) == "table" and s.ok == false)
		end
	end
	local okR, r = pcall(A.reponseRoblox, decision, sauvegardeOk)
	if okR and type(r) == "string" then
		return r
	end
	return NON
end

return M
