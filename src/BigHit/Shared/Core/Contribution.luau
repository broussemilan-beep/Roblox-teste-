--!nonstrict
-- BIG HIT : contribution aux monstres et palier de butin. Pur et testable. Voir CONCEPTION_V5 §5 et ETUDE_BOSS_APPARITION_ET_DROPS.
-- Seuil « Actif » = 5 % de la part (décision de Milan, 30/11). Part = dégâts normalisés par la zone + actions utiles.
local Contribution = {}

Contribution.QUALITY_WEIGHT_DEFAULT = 0.5   -- décidé le 30/11 par la session (Milan : « juge tout par toi-même ») : 50 % dégâts + 50 % qualité
Contribution.SEUIL_ACTIF = 0.05
Contribution.COUPS_VALIDES_MIN = 6
Contribution.PRESENCE_MIN = 0.40
Contribution.PLAFOND_FIXE = 0.35
Contribution.RATTRAPAGE = 1.25
Contribution.RATTRAPAGE_ECART_ZONES = 3
Contribution.PASSAGER_MONNAIE = 0.25
-- Actions utiles, en % des PV du monstre (équivalent de dégâts) : posture brisée 2 %, tentacule coupé 1 %, Frappe Unie 1 %.
Contribution.ACTION_PCT = { posture = 0.02, tentacule = 0.01, frappeUnie = 0.01 }

-- PV du monstre : k × S(zone de référence) × N^0,9 (hypothèse [D] de la V5).
function Contribution.monsterHp(k, szRef, n) return k * szRef * (n ^ 0.9) end

-- zRef : zone de référence du serveur (médiane basse). S : fonction zone -> échelle de dégâts.
-- players : { { id, damage, zone, validHits, presence, actions = { posture = n, tentacule = n, frappeUnie = n } }, ... }
-- Renvoie une liste triée par part décroissante : { id, share, cappedShare, tier, draws, minQuality, coinsFactor, rank }
-- opts.qualityWeight (0 à 1, défaut 0) : part de la « qualité » (Perfect, points faibles, actions utiles : joueur.quality) dans la part finale.
-- 0 = règle V5 d'origine (dégâts seuls) ; 0,5 = parade proposée par l'axe tutoriel (§8.3) pour qu'un nouveau dans un serveur de vétérans
-- ne reste pas sous le seuil de 5 %. Défaut 0,5 depuis le 30/11 (voir DECISIONS_PRISES.md).
function Contribution.compute(players, zRef, S, monsterMaxHp, opts)
	local w = (opts and opts.qualityWeight) or Contribution.QUALITY_WEIGHT_DEFAULT
	local n = #players
	local rows = {}
	local total = 0
	for _, p in ipairs(players) do
		local norm = p.damage * S(zRef) / S(p.zone)
		local bonus = 0
		for kind, count in pairs(p.actions or {}) do
			bonus += (Contribution.ACTION_PCT[kind] or 0) * monsterMaxHp * count
		end
		local d = norm + bonus
		rows[#rows + 1] = { id = p.id, d = d, p = p }
		total += d
	end
	if total <= 0 then
		for _, r in ipairs(rows) do r.share = 0 end
	else
		for _, r in ipairs(rows) do r.share = r.d / total end
	end
	if w > 0 then
		local qt = 0
		for _, r in ipairs(rows) do qt += math.max(0, r.p.quality or 0) end
		if qt > 0 then
			for _, r in ipairs(rows) do r.share = (1 - w) * r.share + w * math.max(0, r.p.quality or 0) / qt end
		end
	end
	for _, r in ipairs(rows) do r.d = r.share end      -- la part (éventuellement mélangée à la qualité) devient le poids à plafonner
	-- Plafond par « water-filling » (cas C15 de l'axe QA) : une part est p = d / Σd, donc plafonner la part d'un seul joueur après coup ne
	-- redistribue rien. On plafonne les DÉGÂTS avant le calcul des parts : les k plus gros sont ramenés à T, avec T = c × (Σ reste + k×T),
	-- c = max(35 %, 2/N). Ainsi un joueur qui écrase le monstre ne fait pas tomber tous les autres sous le seuil de 5 %.
	local c = math.max(Contribution.PLAFOND_FIXE, 2 / math.max(n, 1))
	for _, r in ipairs(rows) do
		r.dc = r.d
		if r.p.zone < zRef - Contribution.RATTRAPAGE_ECART_ZONES then r.dc = r.d * Contribution.RATTRAPAGE end
	end
	local byD = {}
	for i, r in ipairs(rows) do byD[i] = r end
	table.sort(byD, function(x, y) return x.dc > y.dc end)
	-- sommes de queue calculées directement (pas par soustraction : un géant à 1e9 contre des petits à 1 perdrait toute précision)
	local tail = {}
	tail[n + 1] = 0
	for i = n, 1, -1 do tail[i] = tail[i + 1] + byD[i].dc end
	for k = 0, n - 1 do
		if k * c >= 1 then break end
		local T = c * tail[k + 1] / (1 - k * c)
		local nextD = byD[k + 1].dc
		if nextD <= T + 1e-12 then
			for i = 1, k do byD[i].dc = T end
			break
		end
	end
	local totalF = 0
	for _, r in ipairs(rows) do totalF += r.dc end
	for _, r in ipairs(rows) do r.cappedShare = totalF > 0 and (r.dc / totalF) or 0 end
	table.sort(rows, function(a, b)
		if a.cappedShare ~= b.cappedShare then return a.cappedShare > b.cappedShare end
		return tostring(a.id) < tostring(b.id)       -- égalité : ordre stable
	end)
	local out = {}
	for i, r in ipairs(rows) do
		local p = r.p
		local actif = r.cappedShare >= Contribution.SEUIL_ACTIF
			and (p.validHits or 0) >= Contribution.COUPS_VALIDES_MIN
			and (p.presence or 0) >= Contribution.PRESENCE_MIN
		local tier, draws, quality, coins = "Passager", 0, nil, Contribution.PASSAGER_MONNAIE
		if actif then
			tier, draws, quality, coins = "Actif", 1, nil, 1
			if r.cappedShare >= 1.5 / math.max(n, 1) then tier, draws, quality = "Fort", 2, "Rare" end
			if i <= 3 and n >= 3 then tier, draws, quality = "Top3", 3, "Epique" end
			if i == 1 then tier, draws, quality = "MVP", 4, "Legendaire" end
		end
		out[i] = { id = r.id, rank = i, share = r.share, cappedShare = r.cappedShare, tier = tier, draws = draws, minQuality = quality, coinsFactor = coins }
	end
	return out
end

-- Pitié de monstre : à chaque victoire ACTIVE le compteur monte ; à PITIE_VICTOIRES, l'objet exclusif est garanti (compteur remis à 0, jamais par rotation).
Contribution.PITIE_VICTOIRES = 25
function Contribution.exclusiveRoll(counter, dropChance, rand)
	local c = counter + 1
	if c >= Contribution.PITIE_VICTOIRES then return true, 0 end
	if rand < dropChance then return true, 0 end
	return false, c
end

return Contribution
