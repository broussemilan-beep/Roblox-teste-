--!nonstrict
-- Tests purs (sans Roblox) de SlashTimeline + ArcMath.
-- Lancer : python3 tests/vfx/run_luau.py   (nécessite le binaire luau, comme tests/bighit/run.py)
local TL = SlashTimeline -- injectés par tests/vfx/run_luau.py
local AM = ArcMath

local ok, ko = 0, 0
local function check(name, cond)
	if cond then ok += 1 else ko += 1; print("ÉCHEC " .. name) end
end
local function near(a, b, e) return math.abs(a - b) <= (e or 1e-6) end

local L1 = { draw = { 0.08, 0.30 }, tail = { 0.46, 0.80 }, thin = { 0.42, 0.78 }, erode = { 0.62, 0.90 }, glow = 1.0, scale = { 0.90, 1.04 } }
check("t=0 invisible", TL.layerState(L1, 0).reveal == 0)
check("t=0.30 tracé complet", near(TL.layerState(L1, 0.30).reveal, 1))
check("queue rétractée à 0.80", near(TL.layerState(L1, 0.80).tail, 1))
local hs1, hs2 = TL.layerState(L1, 0.33).scale, TL.layerState(L1, 0.39).scale
check("hitstop : échelle figée", near(hs1, hs2))
check("érodé à 0.90", near(TL.layerState(L1, 0.90).erode, 1))
local prev = -1
for i = 0, 50 do
	local r = TL.layerState(L1, i / 40).reveal
	check("reveal monotone", r >= prev - 1e-9); prev = r
end
local phases = { { name = "A", start = 0, stop = 0.15 }, { name = "B", start = 0.15, stop = 0.3 } }
check("phaseAt", TL.phaseAt(phases, 0.2) == "B" and TL.phaseAt(phases, 9) == "B")

local P = { radius = 5, width = 2, angle_start = 125, angle_end = 350, spiral = 0.3, lift = 1,
	cup = 0.2, tail = 0.12, head_power = 1, u_tiles = 2 }
check("largeur nulle aux bouts", near(AM.widthAt(P, 0), 0) and near(AM.widthAt(P, 1), 0))
local segs = AM.segments(P, 4)
check("4 tronçons", #segs == 4)
check("tronçons chaînés", near(segs[1].p1.x, segs[2].p0.x) and near(segs[1].p1.z, segs[2].p0.z))
check("CurveSize > 0", segs[1].curve0 > 0 and segs[1].curve1 > 0)
local t = AM.tangentAt(P, 0.5)
check("tangente unitaire", near(math.sqrt(t.x * t.x + t.y * t.y + t.z * t.z), 1, 1e-4))
-- conversion d'axes : angle 90° (Blender +Y) -> Roblox -Z
local Q = { radius = 1, width = 0, angle_start = 90, angle_end = 90, spiral = 0, lift = 0, cup = 0, tail = 0.1, head_power = 1 }
local q = AM.pointAt(Q, 0, 0)
check("Blender +Y -> Roblox -Z", near(q.x, 0, 1e-9) and near(q.z, -1, 1e-9))
local k = AM.revealKeys(0.25, 0.5, 0.4, 0)
check("revealKeys bornes 0..1", k[1][1] == 0 and k[#k][1] == 1)
check("revealKeys tête visible / reste caché", k[1][2] == 0 and k[#k][2] == 1)
check("revealKeys tronçon non atteint", AM.revealKeys(0.5, 0.75, 0.2, 0)[1][2] == 1)
check("revealKeys tronçon fini + érosion", near(AM.revealKeys(0.25, 0.5, 1, 0.3)[1][2], 0.3))
check("revealKeys queue rétractée = invisible", AM.revealKeys(0.25, 0.5, 1, 0, 0.1, 1)[1][2] == 1)
for i = 1, #k - 1 do
	check("revealKeys triées", k[i][1] < k[i + 1][1])
end
for _, h in { 1e-6, 0.0004, 0.001, 0.003, 0.5, 0.9995 } do
	local kk = AM.revealKeys(0, 1, h, 0)
	for i = 1, #kk - 1 do
		check("revealKeys triées (tête " .. h .. ")", kk[i][1] < kk[i + 1][1])
	end
end
print(ok .. " réussis, " .. ko .. " échecs")
if ko > 0 then error("échecs") end
