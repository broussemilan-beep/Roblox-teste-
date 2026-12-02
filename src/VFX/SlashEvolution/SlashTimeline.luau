--!strict
-- V11 Slash Evolution : timeline en 5 phases (Luau pur, aucun service Roblox -> testable hors Studio).
-- MIROIR EXACT de vfx/slashforge/timeline.py (Blender) : ce que montrent les rendus = ce qui joue en jeu.
-- Les données (phases, couches) viennent de Config.luau, généré par `python3 vfx/build.py`.

local SlashTimeline = {}

export type LayerDef = { draw: { number }, erode: { number }, glow: number, scale: { number }, tail: { number }?, thin: { number }? }
export type LayerState = { reveal: number, erode: number, glow: number, scale: number, tail: number, thin: number }
export type Timing = { flash: { at: number, width: number }, hitstop: { start: number, stop: number } }

local DEFAULT_TIMING: Timing = { flash = { at = 0.34, width = 0.06 }, hitstop = { start = 0.32, stop = 0.40 } }

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

local function norm(t: number, a: number, b: number): number
	if b <= a then
		return if t >= b then 1 else 0
	end
	return clamp01((t - a) / (b - a))
end

function SlashTimeline.easeOutExpo(x: number): number
	return if x >= 1 then 1 else 1 - 2 ^ (-10 * x)
end

function SlashTimeline.easeOutCubic(x: number): number
	return 1 - (1 - x) ^ 3
end

function SlashTimeline.easeInOut(x: number): number
	return x * x * (3 - 2 * x)
end

function SlashTimeline.easeInQuad(x: number): number
	return x * x
end

-- Nom de la phase en cours (Anticipation, Départ, Expansion, Pic / Impact, Dissipation).
function SlashTimeline.phaseAt(phases: { { name: string, start: number, stop: number } }, t: number): string
	for _, p in phases do
		if t >= p.start and t < p.stop then
			return p.name
		end
	end
	return phases[#phases].name
end

-- Dépassement anime : le slash ENFLE juste après le tracé puis se tasse (miroir de timeline.swell)
function SlashTimeline.swell(t: number): number
	return 1 + 0.28 * math.exp(-((t - 0.26) / 0.07) ^ 2) - 0.06 * math.exp(-((t - 0.40) / 0.06) ^ 2)
end

-- Émission : suit l'AVANCÉE RÉELLE du tracé (à recalculer quand le tracé est piloté par le sabre)
function SlashTimeline.glowOf(L: LayerDef, t: number, reveal: number, erode: number, timing: Timing?): number
	local tm = timing or DEFAULT_TIMING
	local flash = math.exp(-((t - tm.flash.at) / tm.flash.width) ^ 2) * 0.35
	return L.glow * (math.min(1, reveal * 1.5) + flash) * (1 - erode * 0.7)
end

-- État d'une couche à l'instant t (secondes depuis le début du coup).
-- timing (optionnel) = Config : { flash = {at, width}, hitstop = {start, stop} }.
function SlashTimeline.layerState(L: LayerDef, t: number, timing: Timing?): LayerState
	local tm = timing or DEFAULT_TIMING
	local reveal = SlashTimeline.easeOutCubic(norm(t, L.draw[1], L.draw[2])) -- tracé lisible (pas de « pop »)
	local erode = SlashTimeline.easeInQuad(norm(t, L.erode[1], L.erode[2]))
	-- mort en 3 temps : la queue se rétracte, les flammes se consument vers le cœur, puis dissolution
	local tail = if L.tail then SlashTimeline.easeInOut(norm(t, L.tail[1], L.tail[2])) else 0
	local thin = if L.thin then SlashTimeline.easeInOut(norm(t, L.thin[1], L.thin[2])) else 0
	local s0, s1 = L.scale[1], L.scale[2]
	-- hitstop : l'échelle se fige pendant l'impact (sensation de « poids » des jeux battlegrounds)
	local hs = tm.hitstop
	local ts = if t < hs.start then t elseif t < hs.stop then hs.start else t - (hs.stop - hs.start)
	local scale = s0 + (s1 - s0) * SlashTimeline.easeOutCubic(norm(ts, L.draw[1], L.erode[2]))
	local glow = SlashTimeline.glowOf(L, t, reveal, erode, tm)
	return { reveal = reveal, erode = erode, glow = glow, scale = scale, tail = tail, thin = thin }
end

return SlashTimeline
