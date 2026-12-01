--!nonstrict
-- Politique : façade PURE et testable de PolicyService.
-- Le serveur appelle PolicyService:GetPolicyInfoForPlayerAsync(player) dans un pcall,
-- puis passe la table obtenue (ou nil / { erreur = ... } en cas d'échec) à Politique.pour.
-- Aucun accès au vrai service ici : tout est injecté.
-- Règle d'or : en cas de doute (table absente, champ manquant, mauvais type), on choisit
-- le comportement le plus prudent, c'est-à-dire « joueur restreint ».
-- Les noms exacts des champs PolicyService restent [?] (voir Conformité §3) : ils sont
-- centralisés dans M.CHAMPS pour être corrigés à un seul endroit.

local M = {}

-- Noms (supposés) des champs renvoyés par PolicyService [?]
M.CHAMPS = {
	aleatoiresRestreints = "ArePaidRandomItemsRestricted",
	echangePaye = "IsPaidItemTradingAllowed",
	publicites = "AreAdsAllowed",
	liens = "AllowedExternalLinkReferences",
}

-- Provenance d'un objet : vrai = « payant » (issu directement ou indirectement de Robux).
-- « boost_paye » : objet obtenu pendant un boost de chance payé. Règle marquée [?] :
-- traité comme payant par prudence (les modificateurs de probabilité sont dans le champ
-- de la règle « Paid Random Items »).
M.ORIGINES = {
	gratuit = false,
	quete = false,
	boss = false,
	monstre = false,
	tutoriel = false,
	evenement = false,
	robux = true,
	bundle = true,
	boost_paye = true, -- [?] à confirmer
	ouverture_immediate = true, -- ouverture payée en Robux
}

-- Construit la politique d'un joueur à partir de la structure injectée.
-- Renvoie TOUJOURS une nouvelle table complète.
function M.pour(joueurInfo)
	local fiable = type(joueurInfo) == "table" and joueurInfo.erreur == nil
	local src = fiable and joueurInfo or {}
	local douteux = {}

	local function lireBooleen(cle)
		local v = src[cle]
		if type(v) ~= "boolean" then
			table.insert(douteux, cle)
			return nil
		end
		return v
	end

	local restreintBrut = lireBooleen(M.CHAMPS.aleatoiresRestreints)
	local echangeBrut = lireBooleen(M.CHAMPS.echangePaye)
	local pubsBrut = lireBooleen(M.CHAMPS.publicites)

	-- Restreint sauf si le service dit explicitement « non restreint »
	local restreint = not (restreintBrut == false)
	-- Échange d'objets payants : seulement si explicitement autorisé ET non restreint
	-- (pas d'échange du résultat d'un objet aléatoire payant pour un joueur restreint)
	local echange = (echangeBrut == true) and not restreint
	local pubs = pubsBrut == true

	-- Liens externes : copie des seules chaînes ; tout le reste est ignoré
	local liens = {}
	local brutsLiens = src[M.CHAMPS.liens]
	if type(brutsLiens) == "table" then
		for _, l in ipairs(brutsLiens) do
			if type(l) == "string" then
				table.insert(liens, l)
			end
		end
	else
		table.insert(douteux, M.CHAMPS.liens)
	end

	return {
		fiable = fiable,
		objetsAleatoiresPayantsRestreints = restreint,
		echangeAutorise = echange,
		publicitesAutorisees = pubs,
		liensExternes = liens,
		champsDouteux = douteux,
	}
end

-- Toute valeur qui n'est pas un résultat de M.pour est traitée comme « inconnue » (restreinte)
local function normaliser(pol)
	if type(pol) == "table" and type(pol.objetsAleatoiresPayantsRestreints) == "boolean"
		and type(pol.echangeAutorise) == "boolean" then
		return pol
	end
	return M.pour(nil)
end

-- Boutons d'interface visibles pour ce joueur (Axe 06 §7.1)
function M.boutons(pol)
	local p = normaliser(pol)
	local ok = not p.objetsAleatoiresPayantsRestreints
	return {
		noyauPayant = ok,
		bundleAvecNoyau = ok,
		boostChance = ok,
		passChance = ok,
		chanceServeur = ok,
		ouvertureImmediatePayante = ok,
		detailsProbabilites = true, -- l'affichage des taux reste toujours conseillé
	}
end

-- Peut-il voir / acheter un Noyau payant ?
function M.peutVoirNoyauPayant(pol)
	return not normaliser(pol).objetsAleatoiresPayantsRestreints
end

function M.peutAcheterNoyauPayant(pol)
	if normaliser(pol).objetsAleatoiresPayantsRestreints then
		return false, "politique_restreinte"
	end
	return true, nil
end

-- Un objet est-il « payant » ? Doute => payant.
-- objet = { paye = bool?, origine = string? }
function M.estPaye(objet)
	if type(objet) ~= "table" then
		return true
	end
	-- paye = true, ou valeur de mauvais type : payant
	if objet.paye ~= nil and objet.paye ~= false then
		return true
	end
	local parOrigine = nil
	if objet.origine ~= nil then
		parOrigine = M.ORIGINES[objet.origine]
		if parOrigine == nil then
			return true -- origine inconnue
		end
	end
	if parOrigine == true then
		return true -- l'origine contredit paye=false : on garde le plus prudent
	end
	if objet.paye == false or parOrigine == false then
		return false
	end
	return true -- ni paye ni origine
end

-- Échange entre deux joueurs : un objet payant exige l'autorisation des DEUX côtés
function M.peutEchanger(polA, polB, objet)
	if type(objet) ~= "table" then
		return false, "objet_invalide"
	end
	if not M.estPaye(objet) then
		return true, nil
	end
	local a, b = normaliser(polA), normaliser(polB)
	if a.echangeAutorise and b.echangeAutorise then
		return true, nil
	end
	return false, "echange_paye_interdit"
end

-- Filtre une liste de produits de boutique : { id, aleatoirePaye = bool }
-- aleatoirePaye couvre aussi les modificateurs de chance (boosts, pass, pitié).
-- Champ absent ou mal typé => considéré comme aléatoire payant (prudence).
function M.filtrerBoutique(pol, produits)
	local p = normaliser(pol)
	local res = {}
	if type(produits) ~= "table" then
		return res
	end
	for _, prod in ipairs(produits) do
		if type(prod) == "table" then
			local aleatoire = prod.aleatoirePaye ~= false
			if not (aleatoire and p.objetsAleatoiresPayantsRestreints) then
				table.insert(res, prod)
			end
		end
	end
	return res
end

-- Lien externe autorisé (ex. "Discord") ?
function M.lienAutorise(pol, nom)
	local p = normaliser(pol)
	for _, l in ipairs(p.liensExternes or {}) do
		if l == nom then
			return true
		end
	end
	return false
end

return M
