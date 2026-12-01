local Simu, Force, Zones, Events = LOADED.Simu, LOADED.Force, LOADED.Zones, LOADED.Events

local passed, failed = 0, 0
local function check(name, cond, info)
	if cond then
		passed += 1
	else
		failed += 1
		print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or ""))
	end
end

local function proche(a, b, eps)
	return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-9)
end

-- Invariants communs à toute simulation
local function invariants(nom, res)
	check(nom .. " : zone 1 à 0 h", res.heures[1] == 0)
	local n, ordre, croissant, renOk, renMonotone = 1, true, true, true, true
	for z = 2, res.nz do
		local h = res.heures[z]
		if h ~= nil then
			if res.heures[z - 1] == nil then
				ordre = false
			end
			n += 1
			if res.heures[z - 1] ~= nil and h < res.heures[z - 1] then
				croissant = false
			end
			local rz = res.renaissancesParZone[z]
			if rz == nil or rz < Zones.renaissanceRequise(z) then
				renOk = false
			end
			if rz ~= nil and rz < (res.renaissancesParZone[z - 1] or 0) then
				renMonotone = false
			end
		end
	end
	check(nom .. " : zones atteintes dans l'ordre", ordre)
	check(nom .. " : nombre de zones = zoneAtteinte", n == res.zoneAtteinte, n)
	check(nom .. " : temps croissants", croissant)
	check(nom .. " : Renaissances requises respectées", renOk)
	check(nom .. " : Renaissances croissantes", renMonotone)
	check(nom .. " : fin avant le plafond", res.tFinal <= res.plafondH * 3600, res.tFinal)
	check(nom .. " : Renaissances dans [0,12]", res.renaissances >= 0 and res.renaissances <= 12, res.renaissances)
	check(nom .. " : forces cohérentes", res.forceFinale >= 0 and res.forceMax >= res.forceFinale)
	check(nom .. " : termine <=> zone 30", res.termine == (res.zoneAtteinte == res.nz))
	check(nom .. " : noyaux cohérents", res.noyauxOuverts <= res.noyauxGagnes and res.noyauxGagnes <= res.lancers)
	check(nom .. " : simulation agrégée (peu de pas)", res.pasSimules < 500000, res.pasSimules)
end

local function memeProgression(a, b)
	if a.zoneAtteinte ~= b.zoneAtteinte or a.renaissances ~= b.renaissances then
		return false
	end
	if a.forceFinale ~= b.forceFinale or a.tFinal ~= b.tFinal or a.piecesTotales ~= b.piecesTotales then
		return false
	end
	for z = 1, a.nz do
		if a.temps[z] ~= b.temps[z] or a.renaissancesParZone[z] ~= b.renaissancesParZone[z] then
			return false
		end
	end
	return true
end

-- 1. Vecteurs TARGET_H (simulateur Python)
check("TARGET_H 30 zones", #Simu.TARGET_H == 30)
check("TARGET_H z1 = 0", Simu.TARGET_H[1] == 0)
check("TARGET_H z2 = 4 min", proche(Simu.TARGET_H[2], 4 / 60))
check("TARGET_H z6 = 2 h", Simu.TARGET_H[6] == 2)
check("TARGET_H z12 = 79 h", Simu.TARGET_H[12] == 79)
check("TARGET_H z30 = 517 h", Simu.TARGET_H[30] == 517)
local cibleCroissante = true
for z = 2, 30 do
	if Simu.TARGET_H[z] <= Simu.TARGET_H[z - 1] then
		cibleCroissante = false
	end
end
check("TARGET_H strictement croissant", cibleCroissante)

-- 2. Étirement (stretch Python)
check("étirement t=0", Simu.etirement(0) == 1)
check("étirement t=1799.9", Simu.etirement(1799.9) == 1)
check("étirement t=1800", Simu.etirement(1800) == 6)
check("étirement t=19999", Simu.etirement(19999) == 6)
check("étirement t=20000", Simu.etirement(20000) == 30)
check("étirement t=200000", Simu.etirement(200000) == 90)
check("étirement t négatif", Simu.etirement(-5) == 1)
check("étirement NaN", Simu.etirement(0 / 0) == 1)

-- 3. Vecteur chiffré d'un cycle : Force/s 2, 10 s d'entraînement => Force 20
local ctx = Simu.contexte({ graine = 3 })
check("qualité de référence non ratée", ctx.qualite ~= "rate", ctx.qualite)
check("Force/s palier 1 = 2", Force.forceParSeconde({ palierEntrainement = 1, renaissances = 0 }, 1, nil, false) == 2)
local e0 = Simu.nouvelEtat()
local e1, nouv = Simu.pas(e0, ctx)
check("pas : état initial inchangé", e0.F == 0 and e0.t == 0 and e0.C == 0)
check("pas : Force 20", e1.F == 20, e1.F)
check("pas : t = 12 s", e1.t == 12, e1.t)
check("pas : pièces = Force.piecesParLancer", e1.C == Force.piecesParLancer(20, 1, ctx.qualite, false), e1.C)
if ctx.qualite == "perfect" then
	check("pas : 3 pièces (Perfect ×1,5)", e1.C == 3, e1.C)
end
check("pas : aucun achat (150 et 375 hors de portée)", e1.k == 1 and e1.g == 1)
check("pas : pas de nouvelle zone", nouv == false and e1.hz == 1)
check("coût palier 2 = 150", Force.coutPalier(2) == 150)
local e2 = Simu.pas(e1, ctx)
check("pas : idempotent sur la même entrée", (Simu.pas(e1, ctx)).F == e2.F and e2.F == 40)

-- 4. Simulation de référence : tableau imprimé + invariants
local opts = { graine = 7, plafondH = 600 }
local res = Simu.simuler(opts)
for _, l in ipairs(Simu.tableau(res)) do
	print(l)
end
print(("Qualité de référence : %s, charge %d, noyaux ouverts : %d, pas simulés : %d"):format(
	tostring(res.qualiteRef), res.niveauChargeRef or 0, res.noyauxOuverts, res.pasSimules))
invariants("référence", res)
check("référence : au moins la zone 2", res.zoneAtteinte >= 2, res.zoneAtteinte)
check("référence : noyaux ouverts", res.noyauxOuverts > 0, res.noyauxOuverts)

-- 5. Déterminisme
local res2 = Simu.simuler({ graine = 7, plafondH = 600 })
check("déterministe : même graine", memeProgression(res, res2))
local memeEclo = true
for k, v in pairs(res.eclosions) do
	if res2.eclosions[k] ~= v then
		memeEclo = false
	end
end
check("déterministe : mêmes éclosions", memeEclo)
local res3 = Simu.simuler({ graine = 8, plafondH = 600 })
check("progression indépendante de la graine (noyaux sans effet)", memeProgression(res, res3))
local res4 = Simu.simuler({ rng = Events.newRng(7), plafondH = 600 })
check("rng fourni = graine équivalente", memeProgression(res, res4))

-- 6. Idempotence / absence d'effet de bord
local nCles = 0
for _ in pairs(opts) do
	nCles += 1
end
check("options non modifiées", nCles == 2 and opts.graine == 7 and opts.plafondH == 600)
local t1, t2 = Simu.tableau(res), Simu.tableau(res)
local memeTab = #t1 == #t2 and #t1 == res.nz + 2
for i = 1, #t1 do
	if t1[i] ~= t2[i] then
		memeTab = false
	end
end
check("tableau idempotent (en-tête + 30 zones + bilan)", memeTab, #t1)
check("tableau : résultat non modifié", res.zoneAtteinte == res2.zoneAtteinte)

-- 7. Cas limites
local court = Simu.simuler({ plafondH = 0.001 })
check("plafond plus court qu'un cycle : rien de simulé", court.zoneAtteinte == 1 and court.tFinal == 0)
check("plafond court : aucune Renaissance", court.renaissances == 0)
invariants("plafond court", court)

local demi = Simu.simuler({ plafondH = 0.5 })
invariants("plafond 30 min", demi)
check("plafond 30 min : pas plus loin que la référence", demi.zoneAtteinte <= res.zoneAtteinte)

local seuils = { [1] = 0 }
for z = 2, 30 do
	seuils[z] = 10 * (z - 1)
end
local facile = Simu.simuler({ zones = { SEUILS = seuils }, plafondH = 600, graine = 2 })
invariants("seuils faibles", facile)
check("seuils faibles : zone 30 atteinte", facile.termine, facile.zoneAtteinte)
check("seuils faibles : 12 Renaissances (R12 exigée en z29)", facile.renaissances == 12, facile.renaissances)

-- 8. Erreurs
check("erreur plafond négatif", not pcall(Simu.simuler, { plafondH = -1 }))
check("erreur plafond nul", not pcall(Simu.simuler, { plafondH = 0 }))
check("erreur plafond NaN", not pcall(Simu.simuler, { plafondH = 0 / 0 }))
check("erreur plafond texte", not pcall(Simu.simuler, { plafondH = "x" }))
check("erreur rng non fonction", not pcall(Simu.simuler, { rng = 5 }))
check("erreur options non table", not pcall(Simu.contexte, 42))
check("erreur tableau(nil)", not pcall(Simu.tableau, nil))
check("erreur pas(nil)", not pcall(Simu.pas, nil, ctx))

-- TABLE CALIBRÉE des seuils (Zones.Config.SEUILS) : strictement croissante, et le joueur de référence atteint chaque zone à ±20 % de la cible (zones 3 à 30)
do
	local T = Zones.Config.SEUILS
	local croissant = true
	for z = 2, 30 do if not (T[z] > T[z - 1]) then croissant = false end end
	check("TABLE CALIBRÉE : seuils strictement croissants", croissant)
	local res = Simu.simuler({})
	local ecartMax, pire = 0, 0
	for z = 3, 30 do
		local h, c = res.heures[z], Simu.TARGET_H[z]
		if h == nil then ecartMax = math.huge pire = z break end
		local e = math.abs(h / c - 1)
		if e > ecartMax then ecartMax = e pire = z end
	end
	check("TABLE CALIBRÉE : 30 zones atteintes à ±20 % de la cible", ecartMax <= 0.20, ("pire zone %d, écart %.0f %%"):format(pire, ecartMax * 100))
	check("TABLE CALIBRÉE : zone 30 atteinte en moins de 600 h", res.termine and res.heuresFinales < 600)
end
print(("Simu : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then
	error("tests en échec")
end
