--!nonstrict
-- Machine à états du tutoriel BIG HIT (module pur, piloté par Shared/Data/Tutoriel).
-- avancer(etat, evenement, donnees) -> nouvelEtat, ordres  (l'état d'entrée n'est jamais modifié)
local M = {}

M.PALIERS_AIDE = { 8, 20, 45, 90, 180 } -- 180 s = joueur absent (§9.1)
M.ETAPES_INFO = { S05 = true, S11 = true, S13 = true, S14 = true }
M.RATES_AVANT_ASSISTE = 3
M.ETAPE_PASSER_MIN, M.PERFECT_PASSER_MIN, M.CIBLE_PASSER = 5, 2, "S12"

-- Copie profonde (états petits) : garantit l'absence de mutation
local function copier(t)
	if type(t) ~= "table" then return t end
	local r = {}
	for k, v in t do r[k] = copier(v) end
	return r
end

-- Accepte une liste d'étapes ou une table { etapes = {...} }
function M.etapes(donnees)
	assert(type(donnees) == "table", "donnees manquantes")
	return donnees.etapes or donnees
end

function M.etape(donnees, id)
	for _, e in M.etapes(donnees) do
		if e.id == id then return e end
	end
	return nil
end

local function premiere(donnees)
	local l = M.etapes(donnees)
	return l[1] and l[1].id or "S00"
end

local function compteursVides()
	return { frappes = 0, lancers = 0, perfect = 0, special = 0, tap = false }
end

-- Ordres d'interface émis à l'entrée d'une étape
local function ordresEntree(def, ordres)
	if not def then return end
	table.insert(ordres, { type = "etape", id = def.id, analytique = def.analytique, camera = def.camera })
	if type(def.texte) == "table" then
		table.insert(ordres, { type = "afficher", fr = def.texte.fr, en = def.texte.en })
	end
	for _, c in def.cibles or {} do
		table.insert(ordres, { type = "surligner", chemin = c.chemin, style = c.type, geste = c.geste })
	end
	if def.verif_serveur and #def.verif_serveur > 0 then
		table.insert(ordres, { type = "verif_serveur", controles = copier(def.verif_serveur) })
	end
	if def.suivante == nil then
		table.insert(ordres, { type = "fin", contextuels_actifs = true })
	end
end

local function entrer(e, donnees, id, t, ordres)
	if e.etape then e.finies[e.etape] = true end
	e.etape, e.entree_t, e.derniere_action = id, t, t
	e.c, e.aide, e.rates, e.assiste = compteursVides(), 0, 0, false
	local def = M.etape(donnees, id)
	e.fini = def ~= nil and def.suivante == nil
	ordresEntree(def, ordres)
end

-- État initial ; `sauvegarde` = { etat = "Sxx", cadeau_donne, coup_choisi, ... } ou nil
function M.initial(donnees, sauvegarde, t)
	t = t or 0
	local e = {
		etape = nil, finies = {}, force = 0, zone = 1, achats = {}, perfect_total = 0,
		cadeau_donne = false, coup = nil, noyau_place = false, minuteur_fini = false,
		boss_vaincu = false, pause = false, absent = false, pause_t = 0, fini = false,
	}
	local ordres = {}
	local id = sauvegarde and sauvegarde.etat
	if sauvegarde then
		e.cadeau_donne = sauvegarde.cadeau_donne == true
		e.coup = sauvegarde.coup_choisi
		e.perfect_total = sauvegarde.perfect_total or 0
	end
	if id and id ~= premiere(donnees) and M.etape(donnees, id) then
		-- X_REPRISE : retour à l'étape sans refaire les récompenses
		table.insert(ordres, { type = "reprise", fr = "On reprend !", en = "Let's go again!" })
		entrer(e, donnees, id, t, ordres)
	else
		entrer(e, donnees, premiere(donnees), t, ordres)
	end
	return e, ordres
end

-- Évaluation d'une condition de sortie
local function evaluer(e, cond, t)
	if type(cond) ~= "table" then return false end
	if cond.ou_tap and e.c.tap then return true end
	local ty, v = cond.type, cond.valeur
	if ty == "frappes_min" then return e.c.frappes >= v
	elseif ty == "force_min" then return e.force >= v
	elseif ty == "lancers_min" then return e.c.lancers >= v
	elseif ty == "perfect_min" then return e.c.perfect >= v
	elseif ty == "noyau_place" then return e.noyau_place
	elseif ty == "achat" then
		if type(v) == "string" then return e.achats[v] == true end
		return next(e.achats) ~= nil
	elseif ty == "minuteur_fini" then return e.minuteur_fini
	elseif ty == "coup_choisi" then return e.coup ~= nil
	elseif ty == "special_utilise" then return e.c.special >= (tonumber(v) or 1)
	elseif ty == "boss_vaincu" then return e.boss_vaincu
	elseif ty == "zone_min" then return e.zone >= v
	elseif ty == "temps_s" then return (t - e.entree_t) >= v
	elseif ty == "tap_ui" then return e.c.tap == true or (type(v) == "string" and e.c.tap == v)
	elseif ty == "etape_finie" then return e.finies[v] == true
	elseif ty == "ou" then
		local liste = cond.conditions or (type(v) == "table" and v) or {}
		for _, sous in liste do
			if evaluer(e, sous, t) then return true end
		end
		return false
	end
	return false
end
M.evaluer = function(etat, cond, t) return evaluer(etat, cond, t or 0) end

-- Enchaîne les sorties satisfaites (borné pour éviter toute boucle)
local function progresser(e, donnees, t, ordres, force)
	for _ = 1, 64 do
		local def = M.etape(donnees, e.etape)
		if not def or not def.suivante then return end
		if not force and not evaluer(e, def.sortie, t) then return end
		force = false
		entrer(e, donnees, def.suivante, t, ordres)
	end
end

local ACTIONS = {
	frappe = true, lancer = true, force = true, zone = true, achat = true, noyau_place = true,
	minuteur_fini = true, coup_choisi = true, boss_vaincu = true, tap_ui = true, debut_charge = true,
}

function M.avancer(etat, ev, donnees)
	assert(type(etat) == "table" and type(ev) == "table", "arguments invalides")
	local e, ordres = copier(etat), {}
	local t = ev.t or e.derniere_action
	local ty = ev.type
	if e.fini then return e, ordres end

	-- X_MONSTRE : pause, étape conservée ; le temps de pause ne compte pas
	if ty == "monstre_debut" then
		if not e.pause then
			e.pause, e.pause_t = true, t
			table.insert(ordres, { type = "pause", raison = "monstre" })
		end
		return e, ordres
	elseif ty == "monstre_fin" then
		if e.pause then
			local d = math.max(0, t - e.pause_t)
			e.pause, e.entree_t, e.derniere_action, e.aide = false, e.entree_t + d, t, 0
			table.insert(ordres, { type = "reprise_etape", id = e.etape })
			ordresEntree(M.etape(donnees, e.etape), ordres)
		end
		return e, ordres
	end
	if e.pause then return e, ordres end -- tout est ignoré pendant le monstre

	if ty == "passer" then
		local num = tonumber(string.match(e.etape or "", "%d+")) or 0
		if num < M.ETAPE_PASSER_MIN or e.perfect_total < M.PERFECT_PASSER_MIN
			or num >= tonumber(string.match(M.CIBLE_PASSER, "%d+")) then
			table.insert(ordres, { type = "refus", raison = "passer_interdit" })
			return e, ordres
		end
		-- Le cadeau et le choix ne se sautent jamais
		if not e.cadeau_donne then
			e.cadeau_donne, e.noyau_place = true, true
			table.insert(ordres, { type = "donner_cadeau", ecriture_immediate = true })
		end
		if e.coup == nil then table.insert(ordres, { type = "proposer_choix", defaut_s = 15 }) end
		entrer(e, donnees, M.CIBLE_PASSER, t, ordres)
		return e, ordres
	end

	if ty == "tick" then
		local dt = t - e.derniere_action
		local niv = 0
		for i = #M.PALIERS_AIDE, 1, -1 do
			if dt >= M.PALIERS_AIDE[i] then niv = i break end
		end
		if niv > e.aide then
			for n = e.aide + 1, niv do
				table.insert(ordres, { type = "aide", niveau = n, id = e.etape })
			end
			e.aide = niv
			if niv >= 5 then
				e.absent = true
				table.insert(ordres, { type = "absent", compteur = "tuto_absent" })
			elseif niv >= 4 then
				if M.ETAPES_INFO[e.etape] then
					table.insert(ordres, { type = "validation_auto", id = e.etape })
					progresser(e, donnees, t, ordres, true)
					return e, ordres
				elseif not e.assiste then
					e.assiste = true
					table.insert(ordres, { type = "assiste", id = e.etape })
				end
			end
		end
		progresser(e, donnees, t, ordres, false) -- conditions temps_s
		return e, ordres
	end

	if not ACTIONS[ty] then
		table.insert(ordres, { type = "ignore", evenement = tostring(ty) })
		return e, ordres
	end
	-- Toute action utile : remise à zéro de l'échelle d'aide
	e.derniere_action, e.aide, e.absent = t, 0, false
	if ty == "frappe" then e.c.frappes += 1
	elseif ty == "force" then e.force = math.max(e.force, tonumber(ev.valeur) or 0)
	elseif ty == "zone" then e.zone = math.max(e.zone, tonumber(ev.valeur) or 1)
	elseif ty == "achat" then e.achats[ev.id or true] = true
	elseif ty == "noyau_place" then
		if not e.cadeau_donne then
			e.cadeau_donne = true
			table.insert(ordres, { type = "donner_cadeau", ecriture_immediate = true })
		end
		e.noyau_place = true
	elseif ty == "minuteur_fini" then e.minuteur_fini = true
	elseif ty == "coup_choisi" then
		e.coup = ev.id or "defaut"
		table.insert(ordres, { type = "ecrire_choix", id = e.coup, ecriture_immediate = true })
	elseif ty == "boss_vaincu" then e.boss_vaincu = true
	elseif ty == "tap_ui" then e.c.tap = ev.id or true
	elseif ty == "lancer" then
		e.c.lancers += 1
		local perfect = ev.perfect == true
		if not perfect and e.assiste then
			perfect = true -- aucun échec possible : Perfect assisté
			table.insert(ordres, { type = "perfect_assiste" })
		end
		if perfect then
			e.c.perfect += 1
			e.perfect_total += 1
		else
			e.rates += 1
			if e.rates >= M.RATES_AVANT_ASSISTE and not e.assiste then
				e.assiste = true
				table.insert(ordres, { type = "assiste", id = e.etape })
			end
		end
		if ev.special then e.c.special += 1 end
	end
	progresser(e, donnees, t, ordres, false)
	return e, ordres
end

return M
