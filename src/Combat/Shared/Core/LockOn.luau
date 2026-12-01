--!nonstrict
-- Verrouillage de cible : choix de la cible, validation serveur, rotation limitée. Pur : prend et rend des nombres/tables.
local Rules = require(script.Parent.Rules)
local LockOn = {}

local function angleBetween(ax, az, bx, bz)
	local la, lb = math.sqrt(ax * ax + az * az), math.sqrt(bx * bx + bz * bz)
	if la < 1e-6 or lb < 1e-6 then return math.pi end
	local d = math.clamp((ax * bx + az * bz) / (la * lb), -1, 1)
	return math.acos(d)
end
LockOn.angleBetween = angleBetween

local function dist(a, b) local dx, dz = a.x - b.x, a.z - b.z return math.sqrt(dx * dx + dz * dz) end

-- Ennemis éligibles triés par angle à la direction de visée (camAngle en radians, 0 = +x).
function LockOn.candidates(me, others, areEnemies, camAngle, range)
	range = range or Rules.LOCK_RANGE
	local cx, cz = math.cos(camAngle), math.sin(camAngle)
	local list = {}
	for _, o in ipairs(others) do
		if o ~= me and o.alive and not o.inFilm and areEnemies(me, o) and dist(me, o) <= range then
			table.insert(list, { f = o, ang = angleBetween(cx, cz, o.x - me.x, o.z - me.z), d = dist(me, o) })
		end
	end
	table.sort(list, function(a, b) if a.ang ~= b.ang then return a.ang < b.ang end return a.d < b.d end)
	return list
end

function LockOn.pick(me, others, areEnemies, camAngle, range)
	local list = LockOn.candidates(me, others, areEnemies, camAngle, range)
	return list[1] and list[1].f or nil
end

-- Cible suivante (cyclique) dans l'ordre des angles ; dir = 1 ou -1.
function LockOn.nextTarget(me, current, others, areEnemies, camAngle, dir)
	local list = LockOn.candidates(me, others, areEnemies, camAngle, Rules.LOCK_RANGE)
	if #list == 0 then return nil end
	local idx = 0
	for i, e in ipairs(list) do if e.f == current then idx = i end end
	if idx == 0 then return list[1].f end
	local n = ((idx - 1 + (dir or 1)) % #list) + 1
	return list[n].f
end

-- Le serveur confirme (ou relâche) un verrou : ennemi vivant, à portée, pas en film d'un autre.
function LockOn.valid(me, target, areEnemies, breakRange)
	if not target or not target.alive or not me.alive then return false, "dead" end
	if not areEnemies(me, target) then return false, "ally" end
	if dist(me, target) > (breakRange or Rules.LOCK_RANGE) then return false, "range" end
	if target.inFilm and target.filmWith ~= me then return false, "film" end
	return true
end

-- Tourne `face` vers `desired` d'au plus rate*dt (pas de demi-tour instantané gratuit).
function LockOn.turn(face, desired, ratePerSec, dt)
	local diff = (desired - face + math.pi) % (2 * math.pi) - math.pi
	local maxStep = math.rad(ratePerSec or Rules.TURN_RATE_DEG) * dt
	if math.abs(diff) <= maxStep then return desired end
	return face + (diff > 0 and maxStep or -maxStep)
end

function LockOn.angleTo(from, to) return math.atan2(to.z - from.z, to.x - from.x) end
return LockOn
