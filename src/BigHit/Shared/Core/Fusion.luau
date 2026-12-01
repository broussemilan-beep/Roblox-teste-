--!nonstrict
-- BIG HIT : fusion standard de Noyaux (3 Noyaux de même rang -> 1 Noyau), recalibrée sur les 8 rangs de Hatch.RANGS.
-- Module PUR : aucune globale Roblox, aucun effet de bord. L'aléa (rng() -> [0,1)) et l'heure (secondes) sont des paramètres.
-- Source : Fusion V3 §2 (règles 2.2, pitié et coûts 2.3, statut Lié 2.4, anti-farm 2.5), barème recalibré de la tâche « fusion ».
local Hatch = require(script.Parent.Hatch)

local M = {}

M.NB_ENTREES = 3
M.RANG_MAX = #Hatch.RANGS -- 8 (Divin) : on ne fusionne pas des Divins

-- Barème indexé par le rang des ENTRÉES (1 = Commun ... 7 = Céleste).
M.SUCCES = { 0.50, 0.40, 0.30, 0.22, 0.15, 0.10, 0.05 } -- +1 rang
M.SAUT = { 0.03, 0.02, 0.01, 0, 0, 0, 0 } -- +2 rangs
M.PITIE = { 3, 4, 5, 7, 10, 15, 30 } -- la N-ième tentative consécutive (après N-1 échecs) est garantie

-- Plafonds de TENTATIVES par compte, indexés par le rang CIBLE (+1).
M.PLAFONDS = {
	[6] = { periode = "jour", max = 5 }, -- vers Mythique
	[7] = { periode = "jour", max = 1 }, -- vers Céleste
	[8] = { periode = "semaine", max = 1 }, -- vers Divin
}

M.PLANCHER_PUISSANCE = 70 -- la part sous 70 est reversée uniformément dans 70..99
M.PUISSANCE_HAUT_PLANCHER = 99
M.DEBIT_S = 3 -- au plus 1 fusion toutes les 3 s (Creuset)
M.DELAI_ECHANGE_S = 72 * 3600 -- Noyau reçu par échange : fusion possible 72 h après réception
M.AVERTISSEMENT = "Le contenu scellé de ces Noyaux sera perdu"

assert(#M.SUCCES == M.RANG_MAX - 1 and #M.SAUT == M.RANG_MAX - 1 and #M.PITIE == M.RANG_MAX - 1, "barème de fusion incohérent")

-- ===== Outils internes =====

local function copie(v)
	if type(v) ~= "table" then return v end
	local t = {}
	for k, x in pairs(v) do t[copie(k)] = copie(x) end
	return t
end

local function tirerIndex(poids, r01)
	local acc = 0
	for i, p in ipairs(poids) do
		acc += p
		if r01 < acc then return i end
	end
	return #poids
end

local function rangFusionnable(rang)
	return type(rang) == "number" and rang % 1 == 0 and rang >= 1 and rang < M.RANG_MAX
end

-- Index de période (UTC) : jour = jours depuis l'époque ; semaine = semaines commençant le lundi (le 01/01/1970 était un jeudi).
function M.indexPeriode(periode, now)
	local jour = math.floor(now / 86400)
	if periode == "semaine" then return math.floor((jour + 3) / 7) end
	return jour
end

-- Puissance du résultat : tirage B.6 de Hatch (tranche puis valeur), plancher à 70 : toute valeur < 70 est remplacée
-- par un tirage uniforme dans 70..99 (un tirage rng supplémentaire, uniquement dans ce cas).
function M.tirerPuissance(rng)
	local poids = {}
	for i, t in ipairs(Hatch.PUISSANCE) do poids[i] = t.chance end
	local t = Hatch.PUISSANCE[tirerIndex(poids, rng())]
	local p = math.min(t.hi, t.lo + math.floor(rng() * (t.hi - t.lo + 1)))
	if p < M.PLANCHER_PUISSANCE then
		local etendue = M.PUISSANCE_HAUT_PLANCHER - M.PLANCHER_PUISSANCE + 1
		p = math.min(M.PUISSANCE_HAUT_PLANCHER, M.PLANCHER_PUISSANCE + math.floor(rng() * etendue))
	end
	return p
end

-- Variante du résultat : tirage normal B.7, aucun bonus.
function M.tirerVariante(rng)
	local poids = {}
	for i, v in ipairs(Hatch.VARIANTES) do poids[i] = v.chance end
	return Hatch.VARIANTES[tirerIndex(poids, rng())].name
end

-- ===== Coût attendu (doc 2.3) =====
-- E = (1 - (1-p)^N) / p tentatives ; chaque échec rend un Noyau : 2E + 1 Noyaux consommés par succès.
-- Variante « avecSaut » : même formule avec p + saut (le saut réinitialise aussi la pitié).
function M.coutAttendu(rang)
	if not rangFusionnable(rang) then error("Fusion.coutAttendu : rang invalide " .. tostring(rang)) end
	local p, s, n = M.SUCCES[rang], M.SAUT[rang], M.PITIE[rang]
	local e = (1 - (1 - p) ^ n) / p
	local q = p + s
	local e2 = (1 - (1 - q) ^ n) / q
	return {
		rang = rang,
		p = p,
		saut = s,
		n = n,
		tentatives = e,
		noyaux = 2 * e + 1,
		tentativesAvecSaut = e2,
		noyauxAvecSaut = 2 * e2 + 1,
	}
end

-- ===== Divulgation des probabilités (règle « combinaison ») =====
-- Probabilités affichées pour la PROCHAINE tentative, compte tenu de la pitié courante du joueur à ce rang.
function M.divulgation(rang, pitie)
	if not rangFusionnable(rang) then error("Fusion.divulgation : rang invalide " .. tostring(rang)) end
	pitie = pitie or 0
	if type(pitie) ~= "number" or pitie < 0 or pitie % 1 ~= 0 then error("Fusion.divulgation : pitié invalide " .. tostring(pitie)) end
	local p, s, n = M.SUCCES[rang], M.SAUT[rang], M.PITIE[rang]
	local garanti = pitie >= n - 1
	local brut = garanti and { 1 - s, s, 0 } or { p, s, 1 - p - s }
	local pct, somme, arrondi, top = {}, 0, false, 1
	for i, x in ipairs(brut) do
		local r = math.floor(x * 10000 + 0.5) / 100
		if math.abs(r - x * 100) > 1e-9 then arrondi = true end
		pct[i] = r
		somme += r
		if x > brut[top] then top = i end
	end
	local ecart = math.floor((100 - somme) * 100 + 0.5) / 100
	if ecart ~= 0 then pct[top] = math.floor((pct[top] + ecart) * 100 + 0.5) / 100 end
	local plafond = M.PLAFONDS[rang + 1]
	return {
		rang = rang,
		nom = Hatch.RANGS[rang].name,
		cible = rang + 1,
		nomCible = Hatch.RANGS[rang + 1].name,
		cibleSaut = s > 0 and (rang + 2) or nil,
		succes = pct[1],
		saut = pct[2],
		echec = pct[3],
		pitie = pitie,
		seuilPitie = n,
		garanti = garanti,
		garantiDans = math.max(1, n - pitie), -- « Garanti dans k » : la k-ième tentative à venir est garantie
		plafond = plafond and { periode = plafond.periode, max = plafond.max } or nil,
		avertissement = M.AVERTISSEMENT,
		arrondi = arrondi,
		disclaimer = arrondi and Hatch.DISCLAIMER_EN or nil,
	}
end

-- ===== Fusion =====
-- etat : { pitie = {[rang] = n}, compteurs = {[cible] = {periode, n}}, derniereFusion = t, dernierIdNouveau = id } (peut être nil).
-- noyaux : 3 tables { id, rang, etat = "attente", affinite?, lie?, echangeLe?, contenu? (scellé, jamais lu ni renvoyé) }.
-- Renvoie (ok, resultat, raison). resultat = { issue, garanti, rangEntree, noyau, consommes, etat } ; l'état d'entrée n'est pas modifié.
-- Ordre des tirages : issue, affinité (si entrées mélangées), variante, tranche, valeur, report de plancher (si < 70).
function M.fusionner(etat, noyaux, rng, now, idNouveau)
	if type(rng) ~= "function" then return false, nil, "rng_invalide" end
	if type(now) ~= "number" or now ~= now then return false, nil, "temps_invalide" end
	if type(idNouveau) ~= "string" or idNouveau == "" then return false, nil, "id_invalide" end
	etat = etat or {}
	if etat.dernierIdNouveau == idNouveau then return false, nil, "deja_traite" end
	if type(noyaux) ~= "table" or #noyaux ~= M.NB_ENTREES then return false, nil, "nombre_entrees" end

	local vus, rang = {}, nil
	for i = 1, M.NB_ENTREES do
		local n = noyaux[i]
		if type(n) ~= "table" or n.id == nil then return false, nil, "entree_invalide" end
		if vus[n.id] then return false, nil, "doublon" end
		vus[n.id] = true
		if n.etat ~= "attente" then return false, nil, "pas_en_attente" end
		if i == 1 then rang = n.rang elseif n.rang ~= rang then return false, nil, "rangs_differents" end
		if type(n.echangeLe) == "number" and now - n.echangeLe < M.DELAI_ECHANGE_S then return false, nil, "echange_recent" end
	end
	if type(rang) ~= "number" or rang % 1 ~= 0 or rang < 1 or rang > M.RANG_MAX then return false, nil, "rang_invalide" end
	if rang == M.RANG_MAX then return false, nil, "rang_max" end
	if type(etat.derniereFusion) == "number" and now - etat.derniereFusion < M.DEBIT_S then return false, nil, "debit" end

	local cible = rang + 1
	local plafond = M.PLAFONDS[cible]
	local idxPeriode, dejaFaits = nil, 0
	if plafond then
		idxPeriode = M.indexPeriode(plafond.periode, now)
		local c = etat.compteurs and etat.compteurs[cible]
		if c and c.periode == idxPeriode then dejaFaits = c.n or 0 end
		if dejaFaits >= plafond.max then return false, nil, "plafond" end
	end

	-- Issue (tirage serveur, scellé ensuite)
	local pitie = (etat.pitie and etat.pitie[rang]) or 0
	local p, s, n = M.SUCCES[rang], M.SAUT[rang], M.PITIE[rang]
	local garanti = pitie >= n - 1
	local r = rng()
	local issue
	if r < s then
		issue = "saut"
	elseif garanti or r < s + p then
		issue = "succes"
	else
		issue = "echec"
	end
	local rangRes = (issue == "saut" and rang + 2) or (issue == "succes" and rang + 1) or rang

	-- Affinité : conservée si les 3 entrées sont identiques, sinon tirée parmi les entrées (au prorata)
	local a1 = noyaux[1].affinite
	local melange = noyaux[2].affinite ~= a1 or noyaux[3].affinite ~= a1
	local affinite = a1
	if melange then
		local k = math.min(M.NB_ENTREES, 1 + math.floor(rng() * M.NB_ENTREES))
		affinite = noyaux[k].affinite
	end

	local variante = M.tirerVariante(rng)
	local puissance = M.tirerPuissance(rng)

	local lie = false
	local consommes = {}
	for i = 1, M.NB_ENTREES do
		if noyaux[i].lie then lie = true end
		consommes[i] = noyaux[i].id
	end

	-- Nouvel état (copie) : pitié, compteurs, débit, anti-rejeu
	local nouvel = copie(etat)
	nouvel.pitie = nouvel.pitie or {}
	nouvel.pitie[rang] = (issue == "echec") and (pitie + 1) or 0
	if plafond then
		nouvel.compteurs = nouvel.compteurs or {}
		nouvel.compteurs[cible] = { periode = idxPeriode, n = dejaFaits + 1 }
	end
	nouvel.derniereFusion = now
	nouvel.dernierIdNouveau = idNouveau

	local noyau = {
		id = idNouveau,
		rang = rangRes,
		nom = Hatch.RANGS[rangRes].name,
		etat = "attente",
		source = "fusion",
		scelle = true,
		lie = lie,
		affinite = affinite,
		creeLe = now,
		contenu = { variante = variante, puissance = puissance }, -- scellé : stockage serveur uniquement
	}

	return true, {
		issue = issue,
		garanti = garanti,
		rangEntree = rang,
		noyau = noyau,
		consommes = consommes, -- identifiants seuls : le contenu des entrées est détruit sans être révélé
		etat = nouvel,
	}, nil
end

return M
