--!nonstrict
-- Quetes : quêtes quotidiennes et hebdomadaires, série de connexion, succès (AXE 07 §1 à §3).
-- Module PUR : aucune API Roblox. Le temps (secondes UTC), les données (QuetesDonnees),
-- l'identifiant du joueur et le contexte (session, zone...) sont des PARAMÈTRES.
-- Aucune fonction ne modifie ses arguments : on renvoie toujours de nouvelles tables.
-- Convention d'erreur : (nil, "code") pour les actions refusées, champ `raison` sinon.

local M = {}

local JOUR = 86400
local SEMAINE = 7 * JOUR
-- Le 1er janvier 1970 était un jeudi : le premier vendredi 15:00 UTC tombe à 86 400 + 54 000 s.
local ORIGINE_HEBDO = JOUR + 15 * 3600
local DEUX16 = 65536
local DEUX32 = 4294967296
local NOMBRE_OR = 0x9E3779B9

-- Sels de graine : séparent les tirages quotidiens, hebdo et les relances.
local SEL_QUOTIDIEN = 1
local SEL_HEBDO = 2
local SEL_RELANCE = 1000

local DIFFICULTES = { F = true, M = true, D = true }
local FORMATS = { "quotidien", "hebdo" }
local EVENEMENTS_INTERDITS = { achat_robux = true, connexion = true, ami_requis = true }

-- Clés autorisées dans les récompenses des succès (§3.1 : jamais de Chance, jamais de Mythique+ garanti).
local CLES_SUCCES = {
	poussiere = true, noyau_zone = true, noyau_rare_plus = true, noyau_epique_plus = true,
	sablier = true, eclats = true, jetons = true, objets = true,
}
-- Clés autorisées pour toutes les autres récompenses (quêtes, calendrier).
local CLES_RECOMPENSES = {
	poussiere = true, noyau_zone = true, noyau_rare_plus = true, noyau_epique_plus = true,
	noyau_legendaire_plus = true, sablier = true, eclats = true, jetons = true, objets = true,
	pieces_min = true, xp_saison = true, essence = true, tampon_relique = true, relique = true,
	boost_force_x2_min = true,
}

----------------------------------------------------------------------
-- Utilitaires internes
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

local function estNombre(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function contient(liste, x)
	for _, v in ipairs(liste or {}) do
		if v == x then
			return true
		end
	end
	return false
end

local function ensemble(liste)
	local s = {}
	for _, v in ipairs(liste or {}) do
		s[v] = true
	end
	return s
end

local function compterCles(t)
	local n = 0
	for _ in pairs(t or {}) do
		n += 1
	end
	return n
end

-- Ajoute src dans rec (rec est une table locale neuve, jamais un argument).
local function ajouter(rec, src)
	for k, v in pairs(src or {}) do
		if k == "objets" then
			rec.objets = rec.objets or {}
			for _, o in ipairs(v) do
				table.insert(rec.objets, o)
			end
		else
			rec[k] = (rec[k] or 0) + v
		end
	end
end

function M.fusionnerRecompenses(a, b)
	local r = {}
	ajouter(r, a)
	ajouter(r, b)
	return r
end

-- Conversion des « minutes de revenu » en pièces (arrondi inférieur).
function M.piecesDepuisMinutes(minutes, revenuParMinute)
	if not estNombre(minutes) or not estNombre(revenuParMinute) or minutes <= 0 or revenuParMinute <= 0 then
		return 0
	end
	return math.floor(minutes * revenuParMinute)
end

-- Boost gratuit non cumulable avec un boost payant : le plus fort s'applique (§2.1 jour 5).
function M.boostForceEffectif(multGratuit, multPaye)
	return math.max(multGratuit or 1, multPaye or 1)
end

----------------------------------------------------------------------
-- Hachage et aléa déterministe (graine = période + joueur)
----------------------------------------------------------------------

local function u32(x)
	return math.floor(x) % DEUX32
end

-- Multiplication modulo 2^32 exacte en flottants (découpage 16 bits).
local function mul32(a, b)
	local aLo, aHi = a % DEUX16, math.floor(a / DEUX16)
	local bLo, bHi = b % DEUX16, math.floor(b / DEUX16)
	local milieu = (aHi * bLo + aLo * bHi) % DEUX16
	return (aLo * bLo + milieu * DEUX16) % DEUX32
end

-- Mélangeur final de MurmurHash3 (bijection sur 32 bits).
local function fmix(h)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	h = mul32(h, 0x85EBCA6B)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = mul32(h, 0xC2B2AE35)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return h
end

function M.graine(periode, joueurId, sel)
	local id = math.floor(tonumber(joueurId) or 0)
	local h = fmix(u32(u32(periode or 0) + NOMBRE_OR))
	h = fmix(bit32.bxor(h, u32(id)))
	h = fmix(bit32.bxor(h, u32(math.floor(id / DEUX32))))
	h = fmix(bit32.bxor(h, u32(sel or 0)))
	return h
end

-- Générateur à compteur : rng() -> [0, 1), entièrement déterminé par la graine.
function M.creerRng(graine)
	local n = 0
	local g = u32(graine or 0)
	return function()
		n += 1
		return fmix((g + mul32(n % DEUX32, NOMBRE_OR)) % DEUX32) / DEUX32
	end
end

----------------------------------------------------------------------
-- Temps (UTC)
----------------------------------------------------------------------

function M.jourUTC(t)
	return math.floor(t / JOUR)
end

function M.semaineIndex(t)
	return math.floor((t - ORIGINE_HEBDO) / SEMAINE)
end

function M.secondesAvantResetQuotidien(t)
	return JOUR - (t % JOUR)
end

function M.secondesAvantResetHebdo(t)
	return SEMAINE - ((t - ORIGINE_HEBDO) % SEMAINE)
end

----------------------------------------------------------------------
-- Tirage des quêtes
----------------------------------------------------------------------

local function modeleParId(donnees, id)
	for _, m in ipairs(donnees.modeles) do
		if m.id == id then
			return m
		end
	end
	return nil
end

-- Crée une instance de quête (progression à 0). Nil si le modèle ou le format n'existe pas.
function M.creerInstance(donnees, idModele, format, ctx)
	ctx = ctx or {}
	local m = modeleParId(donnees, idModele)
	local s = m and m[format]
	if not s then
		return nil
	end
	local objectif = s.objectif
	if s.facteurDebit then
		local debit = ctx.debitNoyauxParHeure
		if not estNombre(debit) or debit < 0 then
			debit = donnees.regles.debitNoyauxParHeureDefaut
		end
		-- epsilon : 0,8 × 10 ne doit pas donner 9 à cause de l'arrondi flottant
		objectif = math.max(1, math.ceil(s.facteurDebit * debit - 1e-9))
	end
	return {
		modele = m.id,
		format = format,
		difficulte = s.difficulte,
		groupe = m.groupe,
		objectif = objectif,
		progres = 0,
		terminee = false,
		sociale = m.sociale == true,
	}
end

local function candidats(donnees, format, diff, session, groupesPris, exclus, idsPris)
	local r = {}
	local seuil = donnees.regles.sessionsAvantDifficiles
	for _, m in ipairs(donnees.modeles) do
		local s = m[format]
		if s and s.difficulte == diff
			and not groupesPris[m.groupe]
			and not exclus[m.id]
			and not idsPris[m.id]
			and not (s.apresSession2 and session <= seuil) then
			table.insert(r, m)
		end
	end
	return r
end

-- Tire 3 quêtes (ordre renvoyé : F, M, D) pour une période (jour ou semaine) et un joueur.
-- ctx : { session, zone, zMaj, debitNoyauxParHeure, exclus = {ids de la période précédente} }
function M.tirer(donnees, format, periode, joueurId, ctx)
	ctx = ctx or {}
	if format ~= "quotidien" and format ~= "hebdo" then
		error("Quetes.tirer : format inconnu " .. tostring(format))
	end
	local R = donnees.regles
	local rng = M.creerRng(M.graine(periode, joueurId, format == "hebdo" and SEL_HEBDO or SEL_QUOTIDIEN))
	local exclus = ensemble(ctx.exclus)
	local session = ctx.session or 1
	local prio = format == "quotidien" and estNombre(ctx.zone) and estNombre(ctx.zMaj)
		and ctx.zone < ctx.zMaj - R.ecartZonePrioritaire
	-- On tire d'abord le créneau le plus contraint (D), ou la M prioritaire.
	local ordre = prio and { "M", "D", "F" } or { "D", "M", "F" }
	local groupesPris, idsPris, parDiff = {}, {}, {}
	for _, diff in ipairs(ordre) do
		local c = candidats(donnees, format, diff, session, groupesPris, exclus, idsPris)
		if #c == 0 then
			-- Repli : la non-répétition est relâchée plutôt que de laisser un créneau vide.
			c = candidats(donnees, format, diff, session, groupesPris, {}, idsPris)
		end
		if #c == 0 then
			error("Quetes.tirer : aucun modèle disponible pour la difficulté " .. diff)
		end
		local choisi = nil
		if prio and diff == "M" then
			for _, m in ipairs(c) do
				if m.id == R.modelePrioritaire then
					choisi = m
				end
			end
		end
		if not choisi then
			choisi = c[math.floor(rng() * #c) + 1]
		end
		groupesPris[choisi.groupe] = true
		idsPris[choisi.id] = true
		parDiff[diff] = M.creerInstance(donnees, choisi.id, format, ctx)
	end
	return { parDiff.F, parDiff.M, parDiff.D }
end

local function idsDe(quetes)
	local r = {}
	for _, q in ipairs(quetes or {}) do
		table.insert(r, q.modele)
	end
	return r
end

function M.nouvelEtat()
	return { dernierSeq = 0, quotidien = nil, hebdo = nil, tamponsRelique = 0 }
end

-- Bascule de jour / de semaine si nécessaire. Idempotent ; un temps qui recule ne change rien.
function M.mettreAJour(donnees, etat, t, joueurId, ctx)
	ctx = ctx or {}
	local e = copie(etat)
	local jour, semaine = M.jourUTC(t), M.semaineIndex(t)
	local function ctxTirage(exclus)
		return {
			session = ctx.session,
			zone = ctx.zone,
			zMaj = ctx.zMaj,
			debitNoyauxParHeure = ctx.debitNoyauxParHeure,
			exclus = exclus,
		}
	end
	if e.quotidien == nil or jour > e.quotidien.jour then
		local exclus = {}
		if e.quotidien and e.quotidien.jour == jour - 1 then
			exclus = idsDe(e.quotidien.quetes)
		end
		e.quotidien = {
			jour = jour,
			quetes = M.tirer(donnees, "quotidien", jour, joueurId, ctxTirage(exclus)),
			exclus = exclus,
			relancesUtilisees = 0,
			nbRelances = 0,
			retirees = {},
			bonusDonne = false,
		}
	end
	if e.hebdo == nil or semaine > e.hebdo.semaine then
		local exclus = {}
		if e.hebdo and e.hebdo.semaine == semaine - 1 then
			exclus = idsDe(e.hebdo.quetes)
		end
		e.hebdo = {
			semaine = semaine,
			quetes = M.tirer(donnees, "hebdo", semaine, joueurId, ctxTirage(exclus)),
			exclus = exclus,
			bonusDonne = false,
			joursComplets = {},
			grandeSemaineDonnee = false,
		}
	end
	return e
end

-- Relance d'une quête quotidienne. 1 gratuite par jour ; une quête sociale se relance toujours.
function M.relancer(donnees, etat, t, joueurId, index, ctx)
	ctx = ctx or {}
	local q = etat and etat.quotidien
	if not q or q.jour ~= M.jourUTC(t) then
		return nil, "etat_perime"
	end
	local inst = q.quetes[index]
	if not inst then
		return nil, "index_invalide"
	end
	if inst.terminee then
		return nil, "quete_terminee"
	end
	local sociale = inst.sociale == true
	if not sociale and (q.relancesUtilisees or 0) >= donnees.regles.relancesGratuitesParJour then
		return nil, "relance_epuisee"
	end
	local groupesPris, idsPris = {}, {}
	for j, autre in ipairs(q.quetes) do
		if j ~= index then
			groupesPris[autre.groupe] = true
			idsPris[autre.modele] = true
		end
	end
	idsPris[inst.modele] = true
	for _, id in ipairs(q.retirees or {}) do
		idsPris[id] = true
	end
	local session = ctx.session or 1
	local c = candidats(donnees, "quotidien", inst.difficulte, session, groupesPris, ensemble(q.exclus), idsPris)
	if #c == 0 then
		c = candidats(donnees, "quotidien", inst.difficulte, session, groupesPris, {}, idsPris)
	end
	if #c == 0 then
		return nil, "aucune_alternative"
	end
	local rng = M.creerRng(M.graine(q.jour, joueurId, SEL_RELANCE + (q.nbRelances or 0)))
	local choisi = c[math.floor(rng() * #c) + 1]
	local e = copie(etat)
	local eq = e.quotidien
	eq.quetes[index] = M.creerInstance(donnees, choisi.id, "quotidien", ctx)
	eq.retirees = eq.retirees or {}
	table.insert(eq.retirees, inst.modele)
	eq.nbRelances = (eq.nbRelances or 0) + 1
	if not sociale then
		eq.relancesUtilisees = (eq.relancesUtilisees or 0) + 1
	end
	return e, nil
end

----------------------------------------------------------------------
-- Progression par événement
----------------------------------------------------------------------

local function conditionOk(s, ev)
	if not s.condition then
		return true
	end
	local v = ev[s.condition.champ]
	return estNombre(v) and v >= s.condition.min
end

local function toutesTerminees(quetes)
	if #quetes == 0 then
		return false
	end
	for _, q in ipairs(quetes) do
		if not q.terminee then
			return false
		end
	end
	return true
end

-- ev : { type, quantite? (1 par défaut), valeur? (mode max), seq? (idempotence), champs de condition }
-- Renvoie nouvelEtat, { recompense, terminees, ignore, raison }.
function M.appliquerEvenement(donnees, etat, ev)
	local res = { recompense = {}, terminees = {}, ignore = false, raison = nil }
	local function refuser(raison)
		res.ignore = true
		res.raison = raison
		return copie(etat), res
	end
	if type(ev) ~= "table" or type(ev.type) ~= "string" then
		return refuser("evenement_invalide")
	end
	local qte = ev.quantite
	if qte == nil then
		qte = 1
	end
	if not estNombre(qte) or qte < 0 then
		return refuser("evenement_invalide")
	end
	if ev.seq ~= nil then
		if not estNombre(ev.seq) then
			return refuser("evenement_invalide")
		end
		if ev.seq <= (etat.dernierSeq or 0) then
			return refuser("deja_traite")
		end
	end

	local e = copie(etat)
	if ev.seq ~= nil then
		e.dernierSeq = ev.seq
	end
	local R = donnees.recompenses
	local rec = {}

	local function traiter(bloc)
		if not bloc then
			return
		end
		for _, inst in ipairs(bloc.quetes or {}) do
			if not inst.terminee then
				local m = modeleParId(donnees, inst.modele)
				local s = m and m[inst.format]
				if s and s.evenement == ev.type and conditionOk(s, ev) then
					if s.mode == "max" then
						local v = ev.valeur
						if estNombre(v) and v > inst.progres then
							inst.progres = math.min(v, inst.objectif)
						end
					else
						inst.progres = math.min(inst.progres + qte, inst.objectif)
					end
					if inst.progres >= inst.objectif then
						inst.terminee = true
						table.insert(res.terminees, { format = inst.format, modele = inst.modele })
						if inst.format == "quotidien" then
							ajouter(rec, R.quotidienne)
							ajouter(rec, { pieces_min = R.piecesMinParDifficulte[inst.difficulte] })
						else
							ajouter(rec, R.hebdoQuete)
						end
					end
				end
			end
		end
	end
	traiter(e.quotidien)
	traiter(e.hebdo)

	local q = e.quotidien
	if q and not q.bonusDonne and toutesTerminees(q.quetes) then
		q.bonusDonne = true
		ajouter(rec, R.troisQuotidiennes)
		if e.hebdo then
			e.hebdo.joursComplets = e.hebdo.joursComplets or {}
			e.hebdo.joursComplets[tostring(q.jour)] = true
		end
	end
	local h = e.hebdo
	if h and not h.bonusDonne and toutesTerminees(h.quetes) then
		h.bonusDonne = true
		ajouter(rec, R.troisHebdo)
	end
	-- Grande Semaine : 3 hebdo + au moins 5 jours complets dans la semaine (§1.4).
	if h and h.bonusDonne and not h.grandeSemaineDonnee
		and compterCles(h.joursComplets) >= donnees.regles.grandeSemaineJoursMin then
		h.grandeSemaineDonnee = true
		ajouter(rec, R.grandeSemaine)
	end
	-- 4 tampons de Relique -> 1 Relique.
	if rec.tampon_relique then
		local n = donnees.regles.tamponsParRelique
		local stock = (e.tamponsRelique or 0) + rec.tampon_relique
		local reliques = math.floor(stock / n)
		e.tamponsRelique = stock - reliques * n
		if reliques > 0 then
			rec.relique = (rec.relique or 0) + reliques
		end
	end
	res.recompense = rec
	return e, res
end

----------------------------------------------------------------------
-- Série de connexion (§2)
----------------------------------------------------------------------

function M.nouvelleSerie()
	return {
		jourCalendrier = 1, -- prochain jour du calendrier à recevoir
		dernierJour = nil,
		longue = 0,
		record = 0,
		joursComptes = 0,
		jourBouclier = nil,
		paliers = {},
	}
end

-- Valide (ou non) le jour UTC `jour` selon les minutes actives. Idempotent sur un même jour.
function M.validerJourSerie(donnees, serie, jour, minutesActives)
	local RS = donnees.reglesSerie
	local s = copie(serie)
	s.paliers = s.paliers or {}
	local res = { compte = false, raison = nil, recompense = {}, jourRecompense = nil, bouclierUtilise = false, recul = 0, grace = false }
	if not estNombre(jour) then
		res.raison = "jour_invalide"
		return s, res
	end
	jour = math.floor(jour)
	if not estNombre(minutesActives) or minutesActives < RS.minutesActives then
		res.raison = "pas_assez_actif"
		return s, res
	end
	if s.dernierJour ~= nil then
		if jour == s.dernierJour then
			res.raison = "deja_compte"
			return s, res
		end
		if jour < s.dernierJour then
			res.raison = "jour_passe"
			return s, res
		end
		local manques = jour - s.dernierJour - 1
		if manques > 0 then
			if s.joursComptes < RS.joursGrace then
				-- Première semaine : l'absence ne pénalise ni le calendrier ni la série.
				res.grace = true
			else
				local restants = manques
				local premier = s.dernierJour + 1
				local dispo = premier
				if s.jourBouclier ~= nil then
					dispo = math.max(premier, s.jourBouclier + RS.joursEntreBoucliers)
				end
				if dispo <= jour - 1 then
					s.jourBouclier = dispo
					restants -= 1
					res.bouclierUtilise = true
				end
				if restants > 0 then
					local avant = s.jourCalendrier
					s.jourCalendrier = math.max(1, s.jourCalendrier - RS.reculJourManque)
					res.recul = avant - s.jourCalendrier
					s.longue = 0
				end
			end
		end
	end
	local jc = s.jourCalendrier
	res.recompense = M.fusionnerRecompenses(donnees.calendrier[jc].recompense, nil)
	res.jourRecompense = jc
	s.jourCalendrier = jc % #donnees.calendrier + 1
	s.longue += 1
	s.record = math.max(s.record or 0, s.longue)
	s.joursComptes += 1
	s.dernierJour = jour
	for _, p in ipairs(donnees.paliersSerie) do
		if s.longue >= p.seuil and not s.paliers[p.seuil] then
			s.paliers[p.seuil] = true
			ajouter(res.recompense, { objets = p.objets })
		end
	end
	res.compte = true
	return s, res
end

----------------------------------------------------------------------
-- Succès (§3)
----------------------------------------------------------------------

local function stat(stats, cle)
	local v = (stats or {})[cle]
	if estNombre(v) then
		return v
	end
	return 0
end

-- obtenus : { [id] = { date = t } }. Renvoie nouveauxObtenus, { debloques, recompense, badges }.
function M.evaluerSucces(donnees, obtenus, stats, t)
	local nouv = copie(obtenus or {})
	local res = { debloques = {}, recompense = {}, badges = {} }
	for _, s in ipairs(donnees.succes) do
		if not nouv[s.id] and stat(stats, s.compteur) >= s.seuil then
			nouv[s.id] = { date = t }
			table.insert(res.debloques, s.id)
			ajouter(res.recompense, s.recompense)
			if s.badge then
				table.insert(res.badges, s.id)
			end
		end
	end
	return nouv, res
end

function M.progressionSucces(donnees, id, stats)
	for _, s in ipairs(donnees.succes) do
		if s.id == id then
			return math.min(1, stat(stats, s.compteur) / s.seuil)
		end
	end
	return nil
end

-- Pourcentage de joueurs (mesuré côté serveur), arrondi au dixième.
function M.pourcentageJoueurs(nObtenu, nTotal)
	if not estNombre(nTotal) or nTotal <= 0 or not estNombre(nObtenu) then
		return 0
	end
	return math.floor(nObtenu / nTotal * 1000 + 0.5) / 10
end

----------------------------------------------------------------------
-- Validation des données
----------------------------------------------------------------------

function M.validerDonnees(donnees)
	local erreurs = {}
	local function err(msg)
		table.insert(erreurs, msg)
	end
	if type(donnees) ~= "table" then
		return false, { "données absentes" }
	end
	local function verifierCles(rec, autorisees, ou)
		if type(rec) ~= "table" then
			err(ou .. " : récompense absente")
			return
		end
		for k, v in pairs(rec) do
			if not autorisees[k] then
				err(ou .. " : clé interdite " .. tostring(k))
			elseif k ~= "objets" and (not estNombre(v) or v <= 0) then
				err(ou .. " : quantité invalide pour " .. tostring(k))
			end
		end
	end

	local modeles = donnees.modeles or {}
	if #modeles ~= 20 then
		err("20 modèles attendus, trouvé " .. #modeles)
	end
	local total = 0
	for _, liste in pairs(donnees.groupes or {}) do
		total += #liste
	end
	if total ~= #modeles then
		err("groupes incohérents : " .. total .. " entrées")
	end
	local dJour1 = false
	for i, m in ipairs(modeles) do
		if m.id ~= i then
			err(("modèle %d : id %s"):format(i, tostring(m.id)))
		end
		if not contient((donnees.groupes or {})[m.groupe], m.id) then
			err(("modèle %d : groupe %s incohérent"):format(i, tostring(m.groupe)))
		end
		for _, format in ipairs(FORMATS) do
			local s = m[format]
			if type(s) ~= "table" then
				err(("modèle %d : format %s absent"):format(i, format))
			else
				if not DIFFICULTES[s.difficulte] then
					err(("modèle %d/%s : difficulté invalide"):format(i, format))
				end
				if type(s.evenement) ~= "string" or EVENEMENTS_INTERDITS[s.evenement] then
					err(("modèle %d/%s : événement interdit ou absent"):format(i, format))
				end
				local okObj = (estNombre(s.objectif) and s.objectif > 0) or (estNombre(s.facteurDebit) and s.facteurDebit > 0)
				if not okObj then
					err(("modèle %d/%s : objectif invalide"):format(i, format))
				end
				if s.mode ~= nil and s.mode ~= "somme" and s.mode ~= "max" then
					err(("modèle %d/%s : mode invalide"):format(i, format))
				end
				if format == "quotidien" and s.difficulte == "D" and not s.apresSession2 then
					dJour1 = true
				end
			end
		end
	end
	if #modeles > 0 and not dJour1 then
		err("aucune quête difficile disponible dès la première session")
	end

	for nom, rec in pairs(donnees.recompenses or {}) do
		if nom ~= "piecesMinParDifficulte" then
			verifierCles(rec, CLES_RECOMPENSES, "récompense " .. nom)
		end
	end

	local cal = donnees.calendrier or {}
	if #cal ~= 7 then
		err("calendrier de 7 jours attendu")
	end
	for i, c in ipairs(cal) do
		verifierCles(c.recompense, CLES_RECOMPENSES, "calendrier " .. i)
	end

	local succes = donnees.succes or {}
	if #succes ~= 50 then
		err("50 succès attendus, trouvé " .. #succes)
	end
	local badges = 0
	for i, s in ipairs(succes) do
		if s.id ~= i then
			err(("succès %d : id %s"):format(i, tostring(s.id)))
		end
		if type(s.compteur) ~= "string" or not estNombre(s.seuil) or s.seuil <= 0 then
			err(("succès %d : compteur ou seuil invalide"):format(i))
		end
		verifierCles(s.recompense, CLES_SUCCES, "succès " .. i)
		if s.badge then
			badges += 1
		end
	end
	local attendus = (donnees.regles or {}).badgesAttendus
	if attendus and badges ~= attendus then
		err(("badges : %d au lieu de %d"):format(badges, attendus))
	end
	return #erreurs == 0, erreurs
end

return M
