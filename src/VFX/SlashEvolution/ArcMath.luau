--!strict
-- V11 Slash Evolution : géométrie des arcs pour Beams Roblox (Luau pur, testable hors Studio).
--
-- Un Beam = courbe de Bézier cubique entre 2 Attachments :
--   P1 = P0 + CurveSize0 * Attachment0.Axis ; P2 = P3 - CurveSize1 * Attachment1.Axis.
-- Un arc de cercle de Δ radians est approché par une Bézier si CurveSize = 4/3 * tan(Δ/4) * r.
-- On découpe donc l'arc (souvent > 180°) en N tronçons de Beams chaînés.
-- Les tailles suivent EXACTEMENT le profil de vfx/slashforge/geometry.py (faux : attaque, ventre, pointe fine).

local ArcMath = {}

export type ArcParams = {
	radius: number, width: number, angle_start: number, angle_end: number,
	spiral: number, lift: number, cup: number, tail: number, head_power: number,
}
export type Point = { x: number, y: number, z: number }
export type Segment = {
	p0: Point, p1: Point,           -- positions (repère local de la VFX, Y vers le haut)
	t0: Point, t1: Point,           -- tangentes unitaires (direction du coup)
	curve0: number, curve1: number, -- CurveSize0 / CurveSize1
	w0: number, w1: number,         -- Width0 / Width1
	s0: number, s1: number,         -- fraction de l'arc couverte (0..1)
}

local function smoothstep(e0: number, e1: number, x: number): number
	local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
	return t * t * (3 - 2 * t)
end

function ArcMath.widthAt(p: ArcParams, s: number): number
	return p.width * smoothstep(0, math.max(p.tail, 1e-4), s) * (1 - s) ^ p.head_power
end

-- Point au milieu de la largeur du ruban (là où passe le Beam), repère Roblox (Y haut).
-- Blender (x, y, z) -> Roblox (x, z, -y) : même conversion que l'export OBJ (forward -Z, up Y).
function ArcMath.pointAt(p: ArcParams, s: number, across: number?): Point
	local a = math.rad(p.angle_start + (p.angle_end - p.angle_start) * s)
	local w = ArcMath.widthAt(p, s)
	local tt = across or 0.5
	local r = p.radius * (1 + p.spiral * s) + w * tt
	local z = p.lift * s - p.cup * w * tt * tt
	local bx, by = r * math.cos(a), r * math.sin(a)
	return { x = bx, y = z, z = -by }
end

local function sub(a: Point, b: Point): Point
	return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }
end
local function len(a: Point): number
	return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
end
local function unit(a: Point): Point
	local l = len(a)
	if l < 1e-9 then
		return { x = 1, y = 0, z = 0 }
	end
	return { x = a.x / l, y = a.y / l, z = a.z / l }
end

function ArcMath.tangentAt(p: ArcParams, s: number): Point
	local h = 1e-3
	local a = ArcMath.pointAt(p, math.clamp(s - h, 0, 1))
	local b = ArcMath.pointAt(p, math.clamp(s + h, 0, 1))
	return unit(sub(b, a))
end

-- Découpe l'arc en `n` Beams. Chaque tronçon couvre au plus ~90° pour rester fidèle au cercle.
function ArcMath.segments(p: ArcParams, n: number): { Segment }
	local out = {}
	local totalAngle = math.rad(math.abs(p.angle_end - p.angle_start))
	for i = 0, n - 1 do
		local s0, s1 = i / n, (i + 1) / n
		local p0, p1 = ArcMath.pointAt(p, s0), ArcMath.pointAt(p, s1)
		local delta = totalAngle / n
		local rMid = p.radius * (1 + p.spiral * (s0 + s1) / 2) + ArcMath.widthAt(p, (s0 + s1) / 2) * 0.5
		local k = 4 / 3 * math.tan(delta / 4) * rMid
		table.insert(out, {
			p0 = p0, p1 = p1,
			t0 = ArcMath.tangentAt(p, s0), t1 = ArcMath.tangentAt(p, s1),
			curve0 = k, curve1 = k, -- P2 = P3 - CurveSize1 * Axis1 : positif car Axis1 = tangente (sens du coup)
			w0 = ArcMath.widthAt(p, s0), w1 = ArcMath.widthAt(p, s1),
			s0 = s0, s1 = s1,
		})
	end
	return out
end

-- Séquence de transparence d'un tronçon [s0, s1] : visible entre la QUEUE (tail) et la TÊTE (reveal),
-- tête et queue adoucies, `erode` = transparence de fond (dissolution). Paires {temps, valeur} triées,
-- 0 et 1 inclus, ≤ 8 points (prêt pour NumberSequence). Miroir du matériau Blender (blender_scene.py).
function ArcMath.revealKeys(s0: number, s1: number, reveal: number, erode: number, soft: number?, tail: number?): { { number } }
	local base = math.clamp(erode, 0, 1)
	local span = s1 - s0
	local sh = math.max((soft or 0.10) / span, 0.002)          -- douceur de la tête (en fraction du tronçon)
	local st = 0.12 / span                                      -- douceur de la queue
	local head = (reveal - s0) / span                           -- position de la tête dans le tronçon
	local tl = ((tail or 0) - s0) / span                        -- position de la queue dans le tronçon
	-- visibilité en x (0..1 dans le tronçon) : min(rampe tête, rampe queue)
	local function vis(x: number): number
		local h = math.clamp((head - x) / sh, 0, 1)
		local q = math.clamp((x - tl) / st, 0, 1)
		return math.min(h, q)
	end
	local xs = { 0, 1, head - sh, head, tl, tl + st }
	table.sort(xs)
	local keys = {}
	local last = -1
	for _, x in xs do
		local xc = math.clamp(x, 0, 1)
		if xc > last + 0.0005 or (#keys == 0) then
			local v = vis(xc)
			table.insert(keys, { xc, 1 - (1 - base) * v })
			last = xc
		end
	end
	keys[1][1] = 0
	if keys[#keys][1] < 1 then
		table.insert(keys, { 1, 1 - (1 - base) * vis(1) })
	end
	keys[#keys][1] = 1
	return keys
end

-- Facteur de largeur à la position s : le ruban POUSSE derrière la tête (cœur seul -> plein sur 30 % de l'arc)
-- et s'amincit vers le cœur pendant la mort (thin).
function ArcMath.widthFactor(s: number, reveal: number, thin: number): number
	local grow = math.clamp((reveal - s) / 0.30, 0, 1) ^ 0.6
	return math.max(0.12, grow) * (1 - 0.85 * math.clamp(thin, 0, 1))
end

return ArcMath
