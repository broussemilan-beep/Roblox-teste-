--!nonstrict
-- BIG HIT : butin des monstres de serveur (CONCEPTION_V5 §5.2 à §5.4, AXE 05 §4.13). Pur, déterministe, testable.
-- Entrée : une ligne de Contribution.compute (tier, draws, minQuality, coinsFactor, cappedShare), le monstre (table de ButinMonstres),
-- un contexte (N, chance, Alpha, dernier coup, pitié, victoires, stock de couronne, heure) et rng() -> [0,1).
-- Sortie : une NOUVELLE liste de gains + le nouvel état (pitié, victoires, stock consommé). Rien n'est modifié en place.
-- Ordre de consommation du rng (contrat de déterminisme) : tirages de Noyau (4 appels chacun, via Hatch.roll), puis 1 appel pour
-- l'exclusif, puis 1 appel pour la couronne. Un Passager ne consomme AUCUN appel.
-- Les exclusifs doivent pointer vers des coups RÉELS du catalogue Coups : appeler Butin.resoudreContenu(ButinMonstres, Coups) au
-- chargement et passer le contenu résolu à Butin.tirer.
local Contribution = require(script.Parent.Contribution)
local Hatch = require(script.Parent.Hatch)

local M = {}

M.TIRAGES = { MVP = 4, Top3 = 3, Fort = 2, Actif = 1, Passager = 0 }
-- Les noms de Contribution (MVP, Top3...) et ceux de l'AXE 05 (mvp, top3...) sont acceptés.
M.ALIAS = {
	MVP = "MVP", Top3 = "Top3", Fort = "Fort", Actif = "Actif", Passager = "Passager",
	mvp = "MVP", top3 = "Top3", fort = "Fort", actif = "Actif", passager = "Passager",
}
M.GARANTIE = { MVP = "Legendaire", Top3 = "Epique", Fort = "Rare" } -- qualité garantie par défaut (1 tirage)
M.ALPHA_GARANTIE = { Legendaire = "Mythique" }                      -- Monstre Alpha : le MVP passe en Mythique+
M.BONUS_PALIER = { MVP = 60, Top3 = 30 }                            -- « 100 % + 60 », « 100 % + 30 »
M.BONUS_DERNIER_COUP = 50
M.CHANCE_DERNIER_COUP = 2                                           -- chance ×2 sur 1 tirage (le premier)
M.FACTEUR_MIN, M.FACTEUR_MAX = 0.5, 2
M.LIEN_S = 24 * 3600                                                -- drops de boss liés 24 h
M.PALIERS_MAITRISE = { 3, 5, 10, 15, 20, 30 }

-- Correspondance EXPLICITE noms de Contribution (sans accents) -> rangs de Hatch.RANGS (vérifiée au chargement).
M.QUALITE_RANG = {
	Rare = { rang = 3, nom = "Rare" },
	Epique = { rang = 4, nom = "Épique" },
	Legendaire = { rang = 5, nom = "Légendaire" },
	Mythique = { rang = 6, nom = "Mythique" },
	Celeste = { rang = 7, nom = "Céleste" },
	Divin = { rang = 8, nom = "Divin" },
}
for cle, q in pairs(M.QUALITE_RANG) do
	local r = Hatch.RANGS[q.rang]
	if not r or r.name ~= q.nom then error("Butin : correspondance de qualité incohérente pour " .. cle) end
end

local function copie(t)
	if type(t) ~= "table" then return t end
	local o = {}
	for k, v in pairs(t) do o[k] = copie(v) end
	return o
end

local function borne(x, lo, hi)
	if x < lo then return lo end
	if x > hi then return hi end
	return x
end

-- Palier normalisé (« MVP », « Top3 »...) ; erreur si inconnu.
function M.palier(nom)
	local p = M.ALIAS[nom]
	if not p then error("Butin : palier inconnu " .. tostring(nom)) end
	return p
end

function M.tirages(palier)
	return M.TIRAGES[M.palier(palier)]
end

-- Rang minimal Hatch (3 à 8) d'une qualité de Contribution ; nil si pas de garantie. alpha : Légendaire+ devient Mythique+.
function M.rangMin(qualite, alpha)
	if qualite == nil then return nil end
	if alpha and M.ALPHA_GARANTIE[qualite] then qualite = M.ALPHA_GARANTIE[qualite] end
	local q = M.QUALITE_RANG[qualite]
	if not q then error("Butin : qualité inconnue " .. tostring(qualite)) end
	return q.rang
end

-- Jetons du combat AVANT palier : base × clamp(p̂ × N, 0,5, 2). Non arrondi.
function M.jetonsCombat(monstre, pChapeau, n)
	if type(monstre) ~= "table" or type(monstre.jetons) ~= "number" then error("Butin : monstre invalide") end
	if type(pChapeau) ~= "number" or pChapeau < 0 or pChapeau > 1 then error("Butin : part plafonnée invalide") end
	if type(n) ~= "number" or n < 1 then error("Butin : nombre de participants invalide") end
	return monstre.jetons * borne(pChapeau * n, M.FACTEUR_MIN, M.FACTEUR_MAX)
end

-- Poids Hatch.weights(L) restreints aux rangs >= rangMin (les autres à 0) ; renvoie aussi la somme avant et la somme retenue.
function M.poidsGarantis(L, rangMin)
	local w = Hatch.weights(L)
	local out, avant, reste = {}, 0, 0
	for i, x in ipairs(w) do
		if i < rangMin then
			out[i] = 0
			avant += x
		else
			out[i] = x
			reste += x
		end
	end
	return out, avant, reste
end

-- Répartition (fractions) du tirage garanti, rang -> probabilité. Sert à la divulgation et aux vecteurs du §5.2.
function M.distributionGarantie(L, rangMin)
	local w, _, reste = M.poidsGarantis(L, rangMin)
	local out = {}
	for i, x in ipairs(w) do out[i] = reste > 0 and x / reste or 0 end
	return out
end

-- Tirage garanti : tirage CONDITIONNEL de Hatch.roll (rang >= rangMin). Le 1er nombre du rng est projeté dans l'intervalle cumulé
-- des rangs autorisés ; variante et Puissance sont tirées par Hatch.roll à l'identique. 4 appels au rng, comme Hatch.roll.
function M.tirageGaranti(rng, L, rangMin)
	if rangMin == nil or rangMin <= 1 then return Hatch.roll(rng, L) end
	local _, avant, reste = M.poidsGarantis(L, rangMin)
	if reste <= 0 then error("Butin : aucun poids au-dessus de la garantie") end
	local total = avant + reste
	local premier = true
	local function enveloppe()
		local u = rng()
		if premier then
			premier = false
			local t = avant + u * reste
			local eps = reste * 1e-6                  -- marge d'arrondi pour ne jamais retomber sous la garantie
			if t < avant + eps then t = avant + eps end
			return t / total
		end
		return u
	end
	local res = Hatch.roll(enveloppe, L)
	if res.rank < rangMin then error("Butin : garantie violée") end
	return res
end

-- Chance d'exclusif sur un combat : taux PAR TIRAGE, d tirages indépendants -> 1 - (1 - taux)^d (≈ ×4 pour un MVP).
function M.chanceExclusif(taux, d)
	if d <= 0 then return 0 end
	return 1 - (1 - taux) ^ d
end

-- Recherche d'un monstre par id dans le contenu (ButinMonstres).
function M.monstre(contenu, id)
	if type(contenu) ~= "table" or type(contenu.MONSTRES) ~= "table" then error("Butin : contenu invalide") end
	for _, m in ipairs(contenu.MONSTRES) do
		if m.id == id then return m end
	end
	return nil
end

-- Normalisation de nom (minuscules, sans accents ni ponctuation) pour retrouver un coup par son nom ou son id (snake/camelCase).
local ACCENTS = {
	["é"] = "e", ["è"] = "e", ["ê"] = "e", ["ë"] = "e", ["É"] = "e", ["È"] = "e", ["Ê"] = "e",
	["à"] = "a", ["â"] = "a", ["ä"] = "a", ["À"] = "a", ["Â"] = "a",
	["î"] = "i", ["ï"] = "i", ["Î"] = "i", ["ô"] = "o", ["ö"] = "o", ["Ô"] = "o",
	["û"] = "u", ["ù"] = "u", ["ü"] = "u", ["ç"] = "c", ["Ç"] = "c",
}
function M.normaliserNom(s)
	if type(s) ~= "string" then return nil end
	for k, v in pairs(ACCENTS) do s = string.gsub(s, k, v) end
	s = string.lower(s)
	return (string.gsub(s, "[^%a%d]", ""))
end

-- Lecture tolérante du catalogue Coups (forme inconnue à l'avance : dictionnaire id -> coup, liste d'entrées, sous-tables).
M.CHAMPS_ID = { "id", "Id", "ID", "cle", "key", "slug" }
M.CHAMPS_NOM = { "nom", "name", "nomFr", "label", "displayName", "titre", "title", "nomAffiche" }
M.CHAMPS_RANG = { "rang", "rarete", "rarity", "qualite", "rank", "tier", "rarite" }
M.METHODES = { id = true, nom = true, inclusion = true, rang = true, defaut = true }

local function idDe(v)
	for _, c in ipairs(M.CHAMPS_ID) do
		local x = v[c]
		if type(x) == "string" or type(x) == "number" then return x end
	end
	return nil
end

local function aScalaire(t)
	if next(t) == nil then return true end
	for _, v in pairs(t) do
		if type(v) ~= "table" then return true end
	end
	return false
end

-- Liste triée (par id) des entrées du catalogue : { id, cle, idNorm, cleNorm, noms = {normalisés}, rang = nom de rang normalisé }.
-- Une entrée = table portant un champ id, ou table de valeurs simples rangée sous une clé texte (la clé est alors l'id).
function M.entreesCoups(coups)
	local out, vus = {}, {}
	local function marcher(t, prof)
		if vus[t] or prof > 4 then return end
		vus[t] = true
		for k, v in pairs(t) do
			if type(v) == "table" then
				local id = idDe(v)
				if id == nil and type(k) == "string" and aScalaire(v) then id = k end
				if id ~= nil then
					local noms = {}
					for _, c in ipairs(M.CHAMPS_NOM) do
						if type(v[c]) == "string" then noms[#noms + 1] = M.normaliserNom(v[c]) end
					end
					local rang = nil
					for _, c in ipairs(M.CHAMPS_RANG) do
						local x = v[c]
						if type(x) == "number" and Hatch.RANGS[x] then rang = M.normaliserNom(Hatch.RANGS[x].name) break end
						if type(x) == "string" then rang = M.normaliserNom(x) break end
					end
					out[#out + 1] = {
						id = id, cle = k, idNorm = M.normaliserNom(tostring(id)),
						cleNorm = type(k) == "string" and M.normaliserNom(k) or nil, noms = noms, rang = rang,
					}
				else
					marcher(v, prof + 1)
				end
			end
		end
	end
	if type(coups) == "table" then marcher(coups, 0) end
	table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
	return out
end

-- Vrai si l'id est exactement celui d'un coup du catalogue.
function M.estCoupReel(coups, id)
	if id == nil then return false end
	for _, e in ipairs(M.entreesCoups(coups)) do
		if e.id == id then return true end
	end
	return false
end

-- Correspondance directe : id exact, id normalisé (snake/camelCase), puis nom normalisé. Renvoie l'entrée et la méthode.
local function correspondanceDirecte(entrees, id, nom)
	if id ~= nil then
		for _, e in ipairs(entrees) do
			if e.id == id or e.cle == id then return e, "id" end
		end
		local idn = M.normaliserNom(tostring(id))
		if idn and idn ~= "" then
			for _, e in ipairs(entrees) do
				if e.idNorm == idn or e.cleNorm == idn then return e, "id" end
			end
		end
	end
	local cible = M.normaliserNom(nom)
	if cible and cible ~= "" then
		for _, e in ipairs(entrees) do
			for _, n in ipairs(e.noms) do
				if n == cible then return e, "nom" end
			end
			if e.idNorm == cible or e.cleNorm == cible then return e, "nom" end
		end
	end
	return nil, nil
end

-- Retrouve l'id réel d'un coup (id exact, id normalisé ou nom) ; nil sinon.
function M.trouverCoup(coups, id, nom)
	local e = correspondanceDirecte(M.entreesCoups(coups), id, nom)
	return e and e.id or nil
end

-- Choisit le meilleur candidat : non encore utilisé d'abord, puis score décroissant, puis ordre des ids (liste déjà triée).
local function choisir(entrees, score, utilises)
	local best, bestS, bestU = nil, -1, true
	for _, e in ipairs(entrees) do
		local s = score(e)
		if s ~= nil then
			local u = utilises[e.id] == true
			if best == nil or (bestU and not u) or (u == bestU and s > bestS) then
				best, bestS, bestU = e, s, u
			end
		end
	end
	return best
end

-- Nouveau contenu dont les exclusifs pointent vers des ids RÉELS du catalogue Coups. Ordre de résolution :
-- 1) id exact / id normalisé / nom (tous les monstres d'abord) ; 2) inclusion (coup de base contenu dans le nom, ex. « Hado-Gant » pour
-- « Hado-Gant Abyssal ») ; 3) même rang ; 4) premier coup libre (« defaut », à valider par le contenu). Erreur si le catalogue est vide.
-- La référence d'origine est gardée dans exclusif.source et la méthode dans exclusif.resolution. Idempotent.
function M.resoudreContenu(contenu, coups)
	if type(contenu) ~= "table" or type(contenu.MONSTRES) ~= "table" then error("Butin : contenu invalide") end
	local entrees = M.entreesCoups(coups)
	if #entrees == 0 then error("Butin : exclusif introuvable dans Coups (catalogue vide ou illisible)") end
	local out = copie(contenu)
	local utilises, restants = {}, {}
	for _, m in ipairs(out.MONSTRES) do
		local ex = m.exclusif
		if ex then
			ex.source = ex.source or { id = ex.id, nom = ex.nom }
			local e, meth = correspondanceDirecte(entrees, ex.source.id, ex.source.nom)
			if e then
				ex.id, ex.resolution = e.id, meth
				utilises[e.id] = true
			else
				restants[#restants + 1] = ex
			end
		end
	end
	for _, ex in ipairs(restants) do
		local cible = M.normaliserNom(ex.source.nom) or ""
		local meth = "inclusion"
		local e = choisir(entrees, function(c)
			local best = nil
			local cands = { c.idNorm, c.cleNorm }
			for _, n in ipairs(c.noms) do cands[#cands + 1] = n end
			for _, n in ipairs(cands) do
				if type(n) == "string" and #n >= 4 and #cible >= 4
					and (string.find(cible, n, 1, true) or string.find(n, cible, 1, true)) then
					if best == nil or #n > best then best = #n end
				end
			end
			return best
		end, utilises)
		if e == nil and ex.rang then
			meth = "rang"
			local r = M.normaliserNom(ex.rang)
			e = choisir(entrees, function(c) return c.rang == r and 0 or nil end, utilises)
		end
		if e == nil then
			meth = "defaut"
			e = choisir(entrees, function() return 0 end, utilises)
		end
		if e == nil then error("Butin : exclusif introuvable dans Coups : " .. tostring(ex.source.nom)) end
		ex.id, ex.resolution = e.id, meth
		utilises[e.id] = true
	end
	return out
end

-- Somme des jetons d'une liste de gains (jetons du combat + paliers de maîtrise en jetons).
function M.totalJetons(gains)
	local s = 0
	for _, g in ipairs(gains) do
		if g.type == "jetons" then s += g.montant end
		if g.type == "maitrise" and g.recompense and g.recompense.type == "jetons" then s += g.recompense.valeur end
	end
	return s
end

-- Butin d'UN joueur pour UN combat.
-- r : ligne de Contribution.compute. monstre : id ou entrée de contenu.MONSTRES. contenu : ButinMonstres (de préférence résolu).
-- ctx : { n (participants, requis), luck (défaut 1), alpha, dernierCoup (bool), pitie (compteur), victoires (actives, avant ce combat),
--         stockCouronne (stock mondial restant, couronnes limitées), maintenant (s, pour le lien 24 h) }.
-- Renvoie gains, etat = { pitie, victoires, stockConsomme }.
function M.tirer(r, monstre, ctx, contenu, rng)
	if type(r) ~= "table" then error("Butin : ligne de contribution manquante") end
	if type(contenu) ~= "table" then error("Butin : contenu manquant") end
	if type(monstre) == "string" then
		local m = M.monstre(contenu, monstre)
		if not m then error("Butin : monstre inconnu " .. monstre) end
		monstre = m
	end
	if type(monstre) ~= "table" then error("Butin : monstre invalide") end
	if type(rng) ~= "function" then error("Butin : rng manquant") end
	ctx = ctx or {}
	local tier = M.palier(r.tier)
	local d = M.TIRAGES[tier]
	if r.draws ~= nil and r.draws ~= d then error("Butin : tirages incohérents avec le palier") end
	local n = ctx.n
	if type(n) ~= "number" or n < 1 then error("Butin : ctx.n invalide") end
	local L = ctx.luck or 1
	if type(L) ~= "number" or L <= 0 then error("Butin : chance invalide") end
	local actif = d > 0
	local dc = actif and ctx.dernierCoup == true          -- il faut être Actif
	local lien = ctx.maintenant and (ctx.maintenant + M.LIEN_S) or nil
	local gains = {}

	-- 1) Jetons
	local base = M.jetonsCombat(monstre, r.cappedShare, n)
	local cf = r.coinsFactor
	if cf == nil then cf = actif and 1 or Contribution.PASSAGER_MONNAIE end
	local bonusPalier = M.BONUS_PALIER[tier] or 0
	local bonusDc = dc and M.BONUS_DERNIER_COUP or 0
	gains[#gains + 1] = {
		type = "jetons", montant = math.floor(base * cf + bonusPalier + bonusDc + 0.5),
		base = monstre.jetons, facteur = borne(r.cappedShare * n, M.FACTEUR_MIN, M.FACTEUR_MAX),
		coinsFactor = cf, bonusPalier = bonusPalier, bonusDernierCoup = bonusDc,
	}

	-- 2) Noyaux : le 1er tirage porte la garantie et, le cas échéant, la chance ×2 du dernier coup
	local rangMin = nil
	if actif then
		local q = r.minQuality
		if q == nil then q = M.GARANTIE[tier] end
		rangMin = M.rangMin(q, ctx.alpha)
	end
	for i = 1, d do
		local Li = L
		if dc and i == 1 then Li = math.min(L * M.CHANCE_DERNIER_COUP, Hatch.LUCK_CAP) end
		local garanti = i == 1 and rangMin ~= nil
		local res = garanti and M.tirageGaranti(rng, Li, rangMin) or Hatch.roll(rng, Li)
		gains[#gains + 1] = {
			type = "noyau", index = i, garanti = garanti, rangMin = garanti and rangMin or nil,
			luck = Li, dernierCoup = dc and i == 1, resultat = res, lieJusqua = lien,
		}
	end

	-- 3) Exclusif (pitié sur victoires ACTIVES uniquement ; un Passager ne fait pas avancer le compteur)
	local pitie = ctx.pitie or 0
	if actif and monstre.exclusif then
		local chance = M.chanceExclusif(monstre.exclusif.taux, d)
		local u = rng()
		local ok, nouveau = Contribution.exclusiveRoll(pitie, chance, u)
		if ok then
			gains[#gains + 1] = {
				type = "exclusif", coupId = monstre.exclusif.id, nom = monstre.exclusif.nom, rang = monstre.exclusif.rang,
				parPitie = u >= chance, lieJusqua = lien,
			}
		end
		pitie = nouveau
	end

	-- 4) Couronne (par combat ; stock mondial : sans stock connu > 0, aucun gain, mais le rng est consommé quand même)
	local stockConsomme = 0
	if actif and monstre.couronne then
		local c = monstre.couronne
		local taux = tier == "MVP" and c.tauxMVP or c.tauxActif
		if c.stockMondial ~= nil and (ctx.stockCouronne or 0) <= 0 then taux = 0 end
		local u = rng()
		if u < taux then
			stockConsomme = c.stockMondial ~= nil and 1 or 0
			gains[#gains + 1] = {
				type = "couronne", id = c.id, nom = c.nom, stockLimite = c.stockMondial ~= nil,
				stockConsomme = stockConsomme, lieJusqua = lien,
			}
		end
	end

	-- 5) Piste de maîtrise (victoires actives)
	local victoires = ctx.victoires or 0
	if actif then
		victoires += 1
		for _, palier in ipairs(contenu.MAITRISE or {}) do
			if palier.victoires == victoires then
				gains[#gains + 1] = { type = "maitrise", monstre = monstre.id, victoires = victoires, recompense = copie(palier) }
			end
		end
	end

	return gains, { pitie = pitie, victoires = victoires, stockConsomme = stockConsomme }
end

return M
