local Events, Contribution = LOADED.Events, LOADED.Contribution
local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

---------------------------------------------------------------- Événements
do
	local tw = 0
	for _, m in ipairs(Events.MONSTRES) do tw += m.weight end
	check("poids : somme 100", math.abs(tw - 100) < 1e-9, tw)
	check("8 monstres, rangs 1 à 8", #Events.MONSTRES == 8 and Events.MONSTRES[8].rank == 8)
	check("créneau de 10 min", Events.slotAt(0) == 0 and Events.slotAt(599) == 0 and Events.slotAt(600) == 1 and Events.slotAt(1799) == 2)
	check("minuteur", Events.secondsToNext(0) == 600 and Events.secondsToNext(570) == 30 and Events.secondsToNext(599) == 1)

	-- déterminisme : deux serveurs avec la même graine voient la même suite
	local a, b = Events.new(42), Events.new(42)
	local same = true
	for s = 1, 500 do if a:advance(s).rank ~= b:advance(s).rank then same = false end end
	check("déterministe", same)
	local c = Events.new(43)
	local diff = false
	for s = 1, 200 do if c:advance(s).rank ~= Events.new(42):advance(s).rank then diff = true break end end
	check("graines différentes -> suites différentes", diff)

	-- idempotence et rattrapage de créneaux manqués
	local d = Events.new(7)
	local r5 = d:advance(5)
	check("idempotent", d:advance(5) == r5 and d:advance(3) == d.history[3])
	local e1, e2 = Events.new(7), Events.new(7)
	for s = 1, 40 do e1:advance(s) end
	e2:advance(1)
	e2:advance(40)
	check("trou de créneaux : même résultat que pas à pas", e1.history[40].rank == e2.history[40].rank)

	-- pitié : jamais plus de PITIE_CRENEAUX créneaux de suite sans rang rare, sur de très longues suites
	local worst, byPity, rare, N = 0, 0, {}, 200000
	for r = 1, 8 do rare[r] = 0 end
	local st, run = Events.new(2024), 0
	for s = 1, N do
		local x = st:advance(s)
		rare[x.rank] += 1
		if x.byPity then byPity += 1 end
		if x.rank >= Events.RANG_RARE then run = 0 else run += 1; if run > worst then worst = run end end
	end
	check("pitié : au plus 12 créneaux sans rare", worst <= Events.PITIE_CRENEAUX, worst)
	check("pitié : se déclenche parfois", byPity > 0, byPity)
	local rareShare = (rare[5] + rare[6] + rare[7] + rare[8]) / N
	check("part de rares ≈ 11 % + pitié (entre 11 et 15 %, simulation Python : 14,1 %)", rareShare > 0.11 and rareShare < 0.15, rareShare)
	check("le rang 1 reste le plus fréquent", rare[1] > rare[2] and rare[2] > rare[3])
	check("le rang 8 apparaît encore (≥ 0,5 %)", rare[8] / N > 0.005, rare[8] / N)
	-- les sessions d'1 h (6 créneaux) qui voient au moins un rare : ≥ 60 % (simulation Python : 65 %)
	local st2, ok, W = Events.new(99), 0, 20000
	local seq = {}
	for s = 1, W * 6 do seq[s] = st2:advance(s).rank end
	for k = 0, W - 1 do
		for j = 1, 6 do if seq[k * 6 + j] >= 5 then ok += 1 break end end
	end
	check("sessions d'1 h avec un rare ≥ 60 %", ok / W >= 0.60, ok / W)
end

---------------------------------------------------------------- Contribution
local function S(z) return 1.8 ^ z end
local function joueur(id, dmg, zone, hits, presence, actions) return { id = id, damage = dmg, zone = zone, validHits = hits or 10, presence = presence or 1, actions = actions } end
do
	-- 4 joueurs de même zone
	local hp = Contribution.monsterHp(20, S(10), 4)
	local r = Contribution.compute({ joueur("a", 400, 10), joueur("b", 300, 10), joueur("c", 200, 10), joueur("d", 100, 10) }, 10, S, hp)
	check("rangs triés", r[1].id == "a" and r[2].id == "b" and r[4].id == "d")
	check("MVP", r[1].tier == "MVP" and r[1].draws == 4 and r[1].minQuality == "Legendaire")
	check("Top3", r[2].tier == "Top3" and r[3].tier == "Top3" and r[2].draws == 3)
	check("part de d = 10 % -> Actif", r[4].tier == "Actif" and r[4].draws == 1, r[4].tier)
	local sum = 0
	for _, x in ipairs(r) do sum += x.share end
	check("parts somment à 1", math.abs(sum - 1) < 1e-9, sum)
end
do
	-- sous le seuil de 5 % -> Passager (0 tirage, 25 % de monnaie)
	local hp = Contribution.monsterHp(20, S(10), 8)
	local ps = {}
	for i = 1, 7 do ps[i] = joueur("p" .. i, 1000, 10) end
	ps[8] = joueur("tiny", 40, 10)      -- ≈ 0,6 %
	local r = Contribution.compute(ps, 10, S, hp)
	local last = r[#r]
	check("parasite : Passager", last.id == "tiny" and last.tier == "Passager" and last.draws == 0 and last.coinsFactor == 0.25, last.tier)
	-- pile à 5 % : actif ; juste en dessous : passager
	local ps2 = { joueur("big", 9500, 10), joueur("s5", 500, 10) }           -- 5 % exact
	local r2 = Contribution.compute(ps2, 10, S, hp)
	local s5 = r2[2]
	check("seuil 5 % inclus", s5.tier ~= "Passager", s5.cappedShare)
	local r3 = Contribution.compute({ joueur("big", 9501, 10), joueur("s5", 499, 10) }, 10, S, hp)
	check("juste sous 5 % : Passager", r3[2].tier == "Passager", r3[2].cappedShare)
end
do
	-- coups valides et présence exigés même avec une grosse part (anti-« un seul gros coup puis AFK »)
	local hp = Contribution.monsterHp(20, S(10), 3)
	local r = Contribution.compute({ joueur("a", 500, 10, 10, 1), joueur("snipe", 500, 10, 2, 1), joueur("afk", 500, 10, 10, 0.1) }, 10, S, hp)
	local byId = {}
	for _, x in ipairs(r) do byId[x.id] = x end
	check("peu de coups valides -> Passager", byId.snipe.tier == "Passager", byId.snipe.tier)
	check("présence < 40 % -> Passager", byId.afk.tier == "Passager", byId.afk.tier)
	check("un seul actif -> MVP", byId.a.tier == "MVP")
end
do
	-- normalisation par zone : un débutant (zone 3) pèse autant qu'un vétéran (zone 10) à effort équivalent (dégâts ∝ S(zone))
	local hp = Contribution.monsterHp(20, S(10), 2)
	local r = Contribution.compute({ joueur("vet", 1000 * S(10), 10), joueur("deb", 1000 * S(3), 3) }, 10, S, hp)
	check("normalisation : parts ≈ égales", math.abs(r[1].share - 0.5) < 1e-9, r[1].share)
	-- plafond : un joueur ne peut pas dépasser max(35 %, 2/N)
	local r2 = Contribution.compute({ joueur("roi", 1e9, 10), joueur("a", 1, 10), joueur("b", 1, 10), joueur("c", 1, 10), joueur("d", 1, 10), joueur("e", 1, 10), joueur("f", 1, 10), joueur("g", 1, 10) }, 10, S, hp)
	check("plafond 35 %", math.abs(r2[1].cappedShare - 0.35) < 1e-9, r2[1].cappedShare)
	-- rattrapage ×1,25 si zone < zRef - 3
	local function S1(z) return 1 end
	local function part(rs, id) for _, v in ipairs(rs) do if v.id == id then return v end end end
	local sans = Contribution.compute({ joueur("a", 600, 10), joueur("nov", 400, 7) }, 10, S1, hp)      -- zone 7 = zRef-3 : pas de rattrapage
	local avec = Contribution.compute({ joueur("a", 600, 10), joueur("nov", 400, 6) }, 10, S1, hp)      -- zone 6 < zRef-3 : ×1,25
	check("sans rattrapage : part 40 %", math.abs(part(sans, "nov").cappedShare - 0.4) < 1e-9, part(sans, "nov").cappedShare)
	check("rattrapage ×1,25 : 500/1100", math.abs(part(avec, "nov").cappedShare - 500 / 1100) < 1e-9, part(avec, "nov").cappedShare)
	-- actions utiles comptent comme des dégâts
	local hp3 = Contribution.monsterHp(20, S(10), 2)
	local r5 = Contribution.compute({ joueur("frappeur", 100, 10), joueur("soutien", 0, 10, 10, 1, { posture = 1 }) }, 10, S, hp3)
	local sou
	for _, x in ipairs(r5) do if x.id == "soutien" then sou = x end end
	check("une posture brisée donne une part", sou.share > 0.5, sou.share)
	check("PV = k × S × N^0,9", math.abs(Contribution.monsterHp(10, 2, 8) - 10 * 2 * 8 ^ 0.9) < 1e-9)
end
do
	-- pitié de monstre : 25 victoires -> exclusif garanti, compteur remis à 0
	local c, got = 0, false
	for i = 1, 24 do got, c = Contribution.exclusiveRoll(c, 0.02, 0.99) check("pas de drop " .. i, not got and c == i) end
	local g, c2 = Contribution.exclusiveRoll(24, 0.02, 0.99)
	check("25e victoire : garanti", g and c2 == 0)
	local g2, c3 = Contribution.exclusiveRoll(3, 0.02, 0.01)
	check("drop normal remet à 0", g2 and c3 == 0)
end
do
	-- Cas trouvé par l'axe tutoriel : un nouveau (zone 1) dans un serveur de 7 vétérans (zone 12), seuil de 5 %.
	local hp = Contribution.monsterHp(30, S(12), 8)
	local function serveur(qw)
		local ps = { { id = "nouveau", damage = 0.049 / 0.951 * 7 * S(12) * 1.0 / 7 * 7, zone = 12, validHits = 9, presence = 1, quality = 0.5 } }
		-- plancher de Force : le nouveau compte comme un joueur de zone 12 ; ses dégâts valent 4,9 % du total (calcul de l'axe tutoriel)
		for i = 1, 7 do ps[#ps + 1] = { id = "vet" .. i, damage = S(12), zone = 12, validHits = 12, presence = 1, quality = 0.8 } end
		ps[1].damage = S(12) * 7 * 0.049 / 0.951
		for _, r in ipairs(Contribution.compute(ps, 12, S, hp, { qualityWeight = qw })) do if r.id == "nouveau" then return r end end
	end
	local a, b = serveur(0), serveur(0.5)
	check("sans qualité : nouveau à ≈ 4,9 % -> Passager", math.abs(a.share - 0.049) < 0.002 and a.tier == "Passager", a.share)
	check("qualité 50 % : nouveau ≈ 6,6 % -> Actif", math.abs(b.share - 0.0654) < 0.004 and b.tier == "Actif", tostring(b.share) .. " " .. b.tier .. " " .. tostring(b.cappedShare))
end
do
	-- C15 (axe QA) : un joueur qui fait 93 % des dégâts bruts ne doit PAS faire tomber les 7 autres sous le seuil de 5 %
	local hp = Contribution.monsterHp(30, S(10), 8)
	local ps = { joueur("roi", 93, 10) }
	for i = 1, 7 do ps[#ps + 1] = joueur("p" .. i, 1, 10) end
	local r = Contribution.compute(ps, 10, S, hp)
	local roi, autres = nil, 0
	for _, x in ipairs(r) do
		if x.id == "roi" then roi = x elseif x.tier ~= "Passager" then autres += 1 end
	end
	check("C15 : le roi est plafonné à 35 %", math.abs(roi.cappedShare - 0.35) < 1e-9, roi.cappedShare)
	check("C15 : les 7 autres restent Actifs (≈ 9,3 %)", autres == 7, autres)
	check("C15 : le roi garde le rang 1 et MVP", r[1].id == "roi" and r[1].tier == "MVP")
	local sum = 0
	for _, x in ipairs(r) do sum += x.cappedShare end
	check("C15 : parts plafonnées somment à 1", math.abs(sum - 1) < 1e-9, sum)
	-- deux géants : plafond k=2 (35 % chacun), le reste se partage 30 %
	local ps2 = { joueur("g1", 100, 10), joueur("g2", 100, 10) }
	for i = 1, 6 do ps2[#ps2 + 1] = joueur("m" .. i, 1, 10) end
	local r2 = Contribution.compute(ps2, 10, S, hp)
	check("deux géants plafonnés à 35 % chacun", math.abs(r2[1].cappedShare - 0.35) < 1e-9 and math.abs(r2[2].cappedShare - 0.35) < 1e-9, r2[1].cappedShare)
	check("les petits reçoivent 5 % chacun : Actifs", r2[3].cappedShare >= 0.049 and r2[3].tier ~= "Passager", r2[3].cappedShare)
end
print(("BigHit Events/Contribution : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
