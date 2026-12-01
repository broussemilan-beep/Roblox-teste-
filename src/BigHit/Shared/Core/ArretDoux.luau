--!nonstrict
-- ArretDoux : arrêt programmé d'un serveur.
-- Pendant les N dernières minutes avant l'arrêt : achats de Noyaux bloqués, sauvegarde forcée,
-- annonce aux joueurs. À l'arrêt : sauvegarde finale puis expulsion.
-- Le temps est un PARAMÈTRE (secondes). Aucune action n'est exécutée ici : on renvoie la liste.
-- Idempotence : on passe la date de la dernière sauvegarde forcée et la dernière annonce,
-- les actions déjà faites ne sont pas redemandées.

local Politique = require(script.Parent.Politique)
local Flags = require(script.Parent.Flags)

local M = {}

M.FENETRE_MINUTES_DEFAUT = 5

local function nombreFini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

-- p = { maintenant, arretA?, fenetreMinutes?, derniereSauvegardeForcee?, derniereAnnonceMinutes? }
function M.etat(p)
	if type(p) ~= "table" or not nombreFini(p.maintenant) then
		error("ArretDoux.etat : 'maintenant' doit être un nombre fini (secondes)")
	end
	local maintenant = p.maintenant
	local fenetreMin = M.FENETRE_MINUTES_DEFAUT
	if nombreFini(p.fenetreMinutes) and p.fenetreMinutes > 0 then
		fenetreMin = p.fenetreMinutes
	end
	local fenetreSec = fenetreMin * 60
	local dernSauv = nombreFini(p.derniereSauvegardeForcee) and p.derniereSauvegardeForcee or nil

	local r = {
		phase = "normal",
		fenetreMinutes = fenetreMin,
		achatsNoyauxBloques = false,
		sauvegardeForcee = false,
		actions = {},
	}

	local arretA = p.arretA
	if arretA == nil then
		return r
	end

	if not nombreFini(arretA) then
		-- Date d'arrêt illisible : doute => prudence
		r.phase = "doute"
		r.achatsNoyauxBloques = true
		r.sauvegardeForcee = true
		table.insert(r.actions, "bloquer_achats_noyaux")
		if dernSauv == nil then
			table.insert(r.actions, "forcer_sauvegarde")
		end
		return r
	end

	local restant = arretA - maintenant
	r.arretA = arretA
	r.debutFenetre = arretA - fenetreSec
	r.secondesRestantes = math.max(0, restant)

	if restant <= 0 then
		r.phase = "arret"
		r.achatsNoyauxBloques = true
		r.sauvegardeForcee = true
		r.minutesAnnoncees = 0
		table.insert(r.actions, "bloquer_achats_noyaux")
		if dernSauv == nil or dernSauv < arretA then
			table.insert(r.actions, "sauvegarde_finale")
		end
		table.insert(r.actions, "expulser_joueurs")
	elseif restant <= fenetreSec then
		r.phase = "fenetre"
		r.achatsNoyauxBloques = true
		r.sauvegardeForcee = true
		table.insert(r.actions, "bloquer_achats_noyaux")
		if dernSauv == nil or dernSauv < r.debutFenetre then
			table.insert(r.actions, "forcer_sauvegarde")
		end
		local minutes = math.ceil(restant / 60)
		r.minutesAnnoncees = minutes
		if p.derniereAnnonceMinutes ~= minutes then
			table.insert(r.actions, "annoncer")
		end
	else
		r.secondesAvantFenetre = restant - fenetreSec
	end
	return r
end

-- Décision finale d'achat d'un Noyau payant : politique, interrupteur, arrêt doux.
-- etatArret absent => doute => refus.
function M.autoriserAchatNoyau(politique, flags, etatArret)
	local ok = Politique.peutAcheterNoyauPayant(politique)
	if not ok then
		return false, "politique"
	end
	if not Flags.actif(flags, "noyauxPayants") then
		return false, "flag"
	end
	if type(etatArret) ~= "table" or etatArret.achatsNoyauxBloques ~= false then
		return false, "arret"
	end
	return true, nil
end

return M
