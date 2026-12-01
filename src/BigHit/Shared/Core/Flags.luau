--!nonstrict
-- Flags : interrupteurs à distance (Audit ligne 37).
-- La table de config est INJECTÉE (lue côté serveur dans DataStore/MemoryStore [?]).
-- Valeurs par défaut SÛRES : tout ce qui touche à l'argent ou à l'économie est coupé
-- tant que la config ne dit pas explicitement le contraire.
-- Valeur absente => défaut ; valeur de mauvais type => ignorée (défaut) et signalée.

local M = {}

M.PERIODE_RELECTURE = 60 -- secondes

M.NOMS = {
	"noyauxPayants",
	"echange",
	"boostsChance",
	"monstresServeur",
	"evenements",
	"ouvertureImmediate",
}

M.DEFAUTS = {
	noyauxPayants = false, -- monétisation aléatoire : coupée par défaut
	echange = false, -- risque de duplication : coupé par défaut
	boostsChance = false, -- modificateur de probabilité payant : coupé
	monstresServeur = true, -- gameplay de base, sans paiement
	evenements = false, -- peuvent porter des boosts : coupés
	ouvertureImmediate = false, -- payante : coupée
}

local function copieDefauts()
	local v = {}
	for _, nom in ipairs(M.NOMS) do
		v[nom] = M.DEFAUTS[nom]
	end
	return v
end

-- Lit la config injectée. Renvoie { valeurs, ignores, inconnus, source }.
function M.lire(config)
	local valeurs = copieDefauts()
	local ignores, inconnus = {}, {}
	if type(config) ~= "table" then
		return { valeurs = valeurs, ignores = ignores, inconnus = inconnus, source = "defauts" }
	end
	for _, nom in ipairs(M.NOMS) do
		local v = config[nom]
		if v ~= nil then
			if type(v) == "boolean" then
				valeurs[nom] = v
			else
				table.insert(ignores, nom)
			end
		end
	end
	for cle in pairs(config) do
		if M.DEFAUTS[cle] == nil then
			table.insert(inconnus, tostring(cle))
		end
	end
	table.sort(inconnus)
	return { valeurs = valeurs, ignores = ignores, inconnus = inconnus, source = "config" }
end

-- Valeur d'un interrupteur. Nom inconnu => false. Résultat invalide => défaut.
function M.actif(flags, nom)
	if M.DEFAUTS[nom] == nil then
		return false
	end
	if type(flags) == "table" and type(flags.valeurs) == "table" then
		local v = flags.valeurs[nom]
		if type(v) == "boolean" then
			return v
		end
	end
	return M.DEFAUTS[nom]
end

-- Faut-il relire la config ? (jamais lue, horloge qui recule, ou période écoulée)
function M.doitRelire(derniereLecture, maintenant, periode)
	periode = (type(periode) == "number" and periode > 0) and periode or M.PERIODE_RELECTURE
	if type(derniereLecture) ~= "number" or type(maintenant) ~= "number" then
		return true
	end
	if maintenant < derniereLecture then
		return true
	end
	return maintenant - derniereLecture >= periode
end

-- Différences entre deux lectures (pour le journal d'audit), dans l'ordre de M.NOMS
function M.diff(ancien, nouveau)
	local d = {}
	for _, nom in ipairs(M.NOMS) do
		local a, b = M.actif(ancien, nom), M.actif(nouveau, nom)
		if a ~= b then
			table.insert(d, { nom = nom, avant = a, apres = b })
		end
	end
	return d
end

return M
