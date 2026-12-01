--!nonstrict
-- Cœur du combat INK FIGHTERS : simulation déterministe à pas fixe 60 Hz, 2D (x, z), sans service Roblox.
-- Le serveur Roblox n'est qu'un habillage : il traduit les intentions des joueurs en appels à ce module et les événements
-- en effets (PV, animations, Bridge). Aucun hasard ici : mêmes entrées = mêmes sorties (traces de parité).
local Rules = require(script.Parent.Rules)
local Roster = require(script.Parent.Roster)
local LockOn = require(script.Parent.LockOn)
local DefaultBalance = require(script.Parent.Balance)
local Modes = require(script.Parent.Modes)
local Duos = require(script.Parent.Duos)

local World = {}
World.__index = World

local EPS = 1e-9
local function hyp(x, z) return math.sqrt(x * x + z * z) end
local function dist(a, b) return hyp(a.x - b.x, a.z - b.z) end
local function key3(n) return math.floor(n * 1000 + 0.5) / 1000 end

----------------------------------------------------------------------------- création
function World.new(opts)
	opts = opts or {}
	local self = setmetatable({}, World)
	self.mode = opts.mode or "1v1"
	self.cfg = opts.cfg or Modes[self.mode] or Modes["1v1"]   -- la configuration du mode (Modes.luau) : tout ce qui change d'un mode à l'autre
	self.balance = opts.balance or DefaultBalance
	-- graine des tirages au sort (QTE des chocs). Le serveur Roblox passe une graine imprévisible ; les tests gardent la valeur par défaut.
	self.rngState = opts.seed or 12345
	self.frame = 0
	self.t = 0
	self.fighters = {}
	self.byId = {}
	self.events = {}
	self.nextAttackId = 1
	self.halfX = opts.halfX or (opts.mode and self.cfg.arena) or Rules.ARENA_HALF_X
	self.halfZ = opts.halfZ or (opts.mode and self.cfg.arena) or Rules.ARENA_HALF_Z
	self.match = { won = {}, ultsUsed = {} }
	self.roundT0 = 0
	self.sessions = {}
	self.projectiles = {}
	self.obstacles = {}
	self.duos = opts.duos or Duos.List
	self.duoReq = {}
	return self
end

-- Obstacle de la map (pilier, mur) : boîte centrée en (x, z), demi-tailles hx et hz. Le serveur Roblox les déduit de Bridge.IsWall.
function World:addObstacle(x, z, hx, hz) table.insert(self.obstacles, { x = x, z = z, hx = hx, hz = hz }) end

function World:emit(ev) ev.t = key3(self.t) table.insert(self.events, ev) return ev end
function World:drainEvents() local e = self.events self.events = {} return e end

function World:addFighter(id, team, charId, opts)
	local def = Roster[charId]
	assert(def, "perso inconnu : " .. tostring(charId))
	local f = {
		id = id, team = team, charId = charId, char = def, x = 0, z = 0, y = 0, vy = 0, face = 0,
		hp = def.maxHealth, maxHp = def.maxHealth, alive = true, status = {}, act = nil, cdReady = {},
		buffer = nil, guardOn = false, guardSince = -10, guardBlocks = 0,
		dashCharges = Rules.DASH_CHARGES, dashRech = {}, dashT = -10, dashUntil = -1, dashDx = 0, dashDz = 0, lastBack = -10,
		dodgeCharges = Rules.DODGE_CHARGES, riposteCharges = 0, riposteUntil = -1, riposteFrom = -10,
		gauge = 0, lock = nil, inFilm = false, filmWith = nil, session = nil,
		downedUntil = 0, comboHits = 0, comboOwner = nil, comboUntil = -1, moveX = 0, moveZ = 0, armorHits = 0,
		dmgDealt = 0, dmgTaken = 0, lockCam = nil, grabImmuneUntil = 0, pendingKO = nil, markUntil = 0, launchedUntil = 0, dodgeProg = 0,
	}
	if opts then for k, v in pairs(opts) do f[k] = v end end
	table.insert(self.fighters, f)
	self.byId[id] = f
	return f
end

-- Latence mesurée par le serveur pour ce joueur (secondes) : sert à élargir un peu les fenêtres de lecture, jamais au-delà du plafond.
function World:setLatency(id, seconds) local f = self.byId[id] if f then f.latency = math.max(0, seconds or 0) end end
function World:slack(f) return math.min(f.latency or 0, Rules.LATENCY_SLACK_CAP) end

function World:areEnemies(a, b) return a ~= b and a.team ~= b.team end
function World:enemiesOf(f)
	local r = {}
	for _, o in ipairs(self.fighters) do if self:areEnemies(f, o) then table.insert(r, o) end end
	return r
end

-- Remet un combattant à neuf (début de manche ou retour après un K.O. en mode arène) ; la jauge d'ultime est multipliée par `carry`.
local function resetFighter(f, carry)
	f.hp = f.maxHp; f.alive = true; f.status = {}; f.act = nil; f.cdReady = {}; f.buffer = nil
	f.guardOn = false; f.guardBlocks = 0; f.dashCharges = Rules.DASH_CHARGES; f.dashRech = {}; f.dashT = -10; f.dashUntil = -1
	f.dodgeCharges = Rules.DODGE_CHARGES; f.riposteCharges = 0; f.riposteUntil = -1
	f.gauge = f.gauge * carry; f.lock = nil; f.inFilm = false; f.filmWith = nil; f.session = nil; f.inDuo = nil
	f.downedUntil = 0; f.comboHits = 0; f.comboOwner = nil; f.y = 0; f.vy = 0; f.armorHits = 0; f.grabImmuneUntil = 0; f.pendingKO = nil; f.markUntil = 0; f.launchedUntil = 0; f.dodgeProg = 0
	f.moveX, f.moveZ = 0, 0
	f.respawnAt = nil; f.moveSince = nil; f.sprinting = false; f.combatT = nil
end

-- Replace les combattants pour une manche. Report de jauge d'ultime : 50 % (v24). Recharges remises à zéro.
function World:newRound(positions)
	local carry = Rules.ULT_CARRY
	self.duoReq = {}
	-- équipes dans l'ordre d'apparition : 2 équipes = face à face ; 3 et plus (chacun pour soi) = sur un cercle, tournés vers le centre
	local order, idx = {}, {}
	for _, f in ipairs(self.fighters) do if not idx[f.team] then table.insert(order, f.team) idx[f.team] = #order end end
	local K = #order
	local seen = {}
	for _, f in ipairs(self.fighters) do
		resetFighter(f, carry)
		seen[f.team] = (seen[f.team] or 0) + 1
		local i = seen[f.team]
		local R = self.cfg.spawnRadius * self.halfX
		if K <= 2 then
			local sign = (idx[f.team] == 1) and -1 or 1
			f.x = sign * R
			f.z = (i - 1) * 6 - (self.mode == "2v2" and 3 or 0)
			f.face = (idx[f.team] == 1) and 0 or math.pi
		else
			local ang = (idx[f.team] - 1) / K * 2 * math.pi
			f.x, f.z = math.cos(ang) * R, math.sin(ang) * R + (i - 1) * 6
			f.face = math.atan2(-f.z, -f.x)
		end
		if positions and positions[f.id] then f.x, f.z = positions[f.id][1], positions[f.id][2] end
	end
	self.sessions = {}
	self.projectiles = {}
	self.roundT0 = self.t
end

-- Rayon de la zone qui rétrécit (battle royale), en studs ; nil si le mode n'a pas de zone.
function World:zoneRadius()
	local z = self.cfg.zone
	if not z then return nil end
	local el = self.t - self.roundT0
	local k = math.max(0, math.min(1, (el - z.startT) / z.shrinkT))
	return self.halfX * (1 - k * (1 - z.rMin))
end

-- K.O. : compteurs, retour programmé (mode arène) et transfert de la couronne (événement du Roi).
function World:onKO(vic, killer)
	vic.deaths = (vic.deaths or 0) + 1
	vic.streak = 0
	if killer and killer ~= vic then
		killer.kills = (killer.kills or 0) + 1
		killer.streak = (killer.streak or 0) + 1
		local c = self.cfg.coins and self.cfg.coins.kill
		if c then   -- pièces de la victoire : 1 de base, plus selon la série (victoires sans mourir), avec un plafond
			local amount = math.min(c.cap, math.floor(c.base + c.perStreak * (killer.streak - 1)))
			self:emit({ type = "coins", id = killer.id, amount = amount, reason = "kill", streak = killer.streak })
		end
	end
	if self.cfg.respawn then vic.respawnAt = self.t + self.cfg.respawn end
	local k = self.king
	if k and k.holder == vic.id then
		k.held[vic.id] = (k.held[vic.id] or 0) + (self.t - k.since)
		local to = killer and killer ~= vic and killer.alive and killer.id or nil
		if not to then   -- tué par personne (chute, zone...) : la couronne va à un autre joueur vivant tiré au hasard
			local others = {}
			for _, o in ipairs(self.fighters) do if o ~= vic and o.alive then table.insert(others, o) end end
			if #others > 0 then to = others[self:rand() % #others + 1].id end
		end
		if to then
			k.holder = to; k.since = self.t
			self:emit({ type = "crown_transfer", from = vic.id, to = to })
		end
	end
end

-- Choisit le point de retour le plus éloigné des combattants vivants (déterministe), remet le combattant à neuf, protection de départ.
function World:respawn(f)
	local pts = self.spawns
	local x, z = 0, 0
	if pts and #pts > 0 then
		-- point SÛR (aucun ennemi vivant à moins de RESPAWN_SAFE) le plus proche de l'action ; s'il n'y en a pas, le plus éloigné de tous
		local bestSafe, bs, bestFar, bf = 1e9, nil, -1, 1
		for i, sp in ipairs(pts) do
			local dmin = 1e9
			for _, o in ipairs(self.fighters) do if o ~= f and o.alive then local d = hyp(o.x - sp[1], o.z - sp[2]) if d < dmin then dmin = d end end end
			if dmin >= Rules.RESPAWN_SAFE and dmin < bestSafe then bestSafe, bs = dmin, i end
			if dmin > bestFar then bestFar, bf = dmin, i end
		end
		local bi = bs or bf
		x, z = pts[bi][1], pts[bi][2]
	end
	resetFighter(f, Rules.ULT_CARRY)
	f.x, f.z = x, z; f.face = math.atan2(-z, -x)
	self:addStatus(f, "invuln", self.cfg.spawnProtect or 2.5)
	self:emit({ type = "respawn", id = f.id, x = key3(x), z = key3(z) })
end

-- Charge une carte (Maps.luau) : taille de l'arène, obstacles, points de départ.
function World:loadMap(map)
	self.halfX, self.halfZ = map.halfX, map.halfZ
	self.obstacles = {}
	for _, o in ipairs(map.obstacles) do table.insert(self.obstacles, { x = o.x, z = o.z, hx = o.hx, hz = o.hz }) end
	self.spawns = map.spawns
	self.mapId = map.id
end

-- Placement de départ sur les points de la carte (un point par combattant, dans l'ordre).
function World:placeOnSpawns()
	for i, f in ipairs(self.fighters) do
		local sp = self.spawns[(i - 1) % #self.spawns + 1]
		f.x, f.z = sp[1], sp[2]; f.face = math.atan2(-sp[2], -sp[1])
	end
end

-- ÉVÉNEMENT « LE ROI » : un joueur tiré au hasard porte la couronne ; il fait plus de dégâts ; s'il est tué, la couronne passe à son tueur ;
-- à la fin, celui qui la porte l'emporte (le jeu lui donne les pièces). Tout est déterministe (graine du monde).
function World:startKing(opts)
	if self.king then return false end
	opts = opts or {}
	local alive = {}
	for _, f in ipairs(self.fighters) do if f.alive then table.insert(alive, f) end end
	if #alive < 2 then return false end
	local pick = alive[self:rand() % #alive + 1]
	self.king = { holder = pick.id, since = self.t, endT = self.t + (opts.duration or 120), damageMul = opts.damageMul or 1.5, coins = opts.coins or 100, held = {} }
	self:emit({ type = "king_start", holder = pick.id, duration = opts.duration or 120, damageMul = self.king.damageMul })
	return true
end

function World:endKing()
	local k = self.king
	if not k then return end
	k.held[k.holder] = (k.held[k.holder] or 0) + (self.t - k.since)
	self:emit({ type = "king_end", winner = k.holder, coins = k.coins })
	self.king = nil
end

-- Équipe qui a gagné la manche (une seule équipe vivante), "draw" si plus personne, nil si le combat continue.
-- Fin de manche : le jeu appelle awardRound(équipe) ; matchWinner() dit si le match est joué (majorité des manches).
function World:awardRound(team) self.match.won[team] = (self.match.won[team] or 0) + 1 end
function World:matchWinner()
	local need = math.floor(self.cfg.rounds / 2) + 1
	for team, n in pairs(self.match.won) do if n >= need then return team end end
	return nil
end

----------------------------------------------------------------------------- statuts
function World:addStatus(f, kind, dur, value)
	table.insert(f.status, { kind = kind, untilT = self.t + dur, value = value })
end
function World:hasStatus(f, kind)
	for _, s in ipairs(f.status) do if s.kind == kind and s.untilT > self.t then return true, s end end
	return false
end
function World:isStunned(f) return (self:hasStatus(f, "stun")) end
local function cleanStatus(self, f)
	local i = 1
	while i <= #f.status do
		if f.status[i].untilT <= self.t then table.remove(f.status, i) else i += 1 end
	end
end
function World:speedMul(f)
	local m = 1
	for _, s in ipairs(f.status) do if s.kind == "slow" and s.untilT > self.t then m = math.min(m, s.value or 1) end end
	return m
end

----------------------------------------------------------------------------- géométrie
local function clampArena(self, f)
	local lx, lz = self.halfX - Rules.BODY_RADIUS, self.halfZ - Rules.BODY_RADIUS
	local cx, cz = math.clamp(f.x, -lx, lx), math.clamp(f.z, -lz, lz)
	local hit = (cx ~= f.x) or (cz ~= f.z)
	f.x, f.z = cx, cz
	-- obstacles (piliers, murs de la map) : le corps est repoussé hors de la boîte
	local R = Rules.BODY_RADIUS
	for _, o in ipairs(self.obstacles) do
		local dx, dz = f.x - o.x, f.z - o.z
		local px, pz = o.hx + R - math.abs(dx), o.hz + R - math.abs(dz)
		if px > 0 and pz > 0 then
			if px < pz then f.x += (dx >= 0 and px or -px) else f.z += (dz >= 0 and pz or -pz) end
			hit = true
		end
	end
	return hit
end

-- La cible est-elle dans la boîte devant l'attaquant ?
local function inBox(att, tgt, reach, halfW, face)
	local fx, fz = math.cos(face), math.sin(face)
	local rx, rz = tgt.x - att.x, tgt.z - att.z
	local fwd = rx * fx + rz * fz
	local lat = math.abs(rx * fz - rz * fx)
	local R = Rules.BODY_RADIUS
	return fwd >= -0.5 and fwd <= reach + R and lat <= halfW + R
end

local function facingOK(vic, att, arcDeg)
	local ang = LockOn.angleBetween(math.cos(vic.face), math.sin(vic.face), att.x - vic.x, att.z - vic.z)
	return ang <= math.rad(arcDeg) / 2
end

function World:bestTarget(att, reach, halfW, face, forGrab)
	local best, bd = nil, 1e9
	for _, o in ipairs(self.fighters) do
		if self:areEnemies(att, o) and o.alive and not o.inFilm and not (forGrab and (o.grabImmuneUntil or 0) > self.t) and inBox(att, o, reach, halfW, face) then
			local d = dist(att, o)
			if d < bd then best, bd = o, d end
		end
	end
	return best
end


-- Esquive réussie : un dash lancé dans les 0,12 s avant l'impact, depuis une position qui aurait été touchée.
-- (Le dash fait sortir la cible de la boîte : on regarde où elle était au départ du dash.)
function World:dodgeCandidate(att, reach, halfW, face)
	for _, o in ipairs(self.fighters) do
		if self:areEnemies(att, o) and o.alive and not o.inFilm and o.dodgeCharges > 0 and o.dashFromX
			and (self.t - o.dashT) <= Rules.DODGE_WINDOW + self:slack(o) + EPS and (self.t - o.dashT) >= -EPS then
			if inBox(att, { x = o.dashFromX, z = o.dashFromZ }, reach, halfW, face) then return o end
		end
	end
	return nil
end

-- Variante jouée quand la pièce est esquivée (ex. Ricochet_Esquive) : le nom EXACT de l'animation est annoncé, l'attaquant reste exposé.
function World:variantOnDodge(att, act)
	local v = act and act.move.variants and act.move.variants.dodge
	if not v or act.variantDone then return end
	act.variantDone = true
	self:emit({ type = "act_variant", id = att.id, key = act.key, name = v.name, outcome = "dodged", animDuration = v.animDuration })
	act.endAt = self.t + (v.exposed or 0.85)
end

function World:doDodge(vic, att)
	vic.dodgeCharges -= 1
	vic.riposteCharges = Rules.RIPOSTE_AFTER_DODGE; vic.riposteUntil = self.t + Rules.RIPOSTE_WINDOW; vic.riposteFrom = self.t
	vic.gauge = math.min(Rules.ULT_NEED, vic.gauge + Rules.ULT_GAIN_READ)
	self:emit({ type = "dodge", id = vic.id, att = att.id })
end

-- Variante de L'Étau (contrat §8) : mur si le bord de l'arène est à < 11,5 studs derrière la cible.
function World:etauVariant(att, tgt)
	if not tgt then return "S4B" end
	local dx, dz = tgt.x - att.x, tgt.z - att.z
	local L = hyp(dx, dz)
	if L < 1e-6 then return "S4B" end
	dx, dz = dx / L, dz / L
	-- distance depuis la cible jusqu'au mur le long de (dx,dz)
	local best = 1e9
	if dx > 1e-6 then best = math.min(best, (self.halfX - tgt.x) / dx) elseif dx < -1e-6 then best = math.min(best, (-self.halfX - tgt.x) / dx) end
	if dz > 1e-6 then best = math.min(best, (self.halfZ - tgt.z) / dz) elseif dz < -1e-6 then best = math.min(best, (-self.halfZ - tgt.z) / dz) end
	return best <= Rules.ETAU_WALL_DIST and "S4" or "S4B"
end

----------------------------------------------------------------------------- actions : départ
function World:canUlt(f)
	if f.gauge < Rules.ULT_NEED - EPS then return false end
	if self.cfg.ult == "gauge" then return true end            -- battle royale : à chaque jauge pleine
	if not self.match.ultsUsed[f.id] then return true end
	-- le 2e ultime seulement si on est mené : une équipe a gagné strictement plus de manches que la nôtre
	local mine, best = self.match.won[f.team] or 0, 0
	for team, n in pairs(self.match.won) do if team ~= f.team and n > best then best = n end end
	return best > mine
end

function World:pickM1(f)
	if f.y > 0.5 then return "M1A" end
	for _, o in ipairs(self.fighters) do
		if self:areEnemies(f, o) and o.alive and o.downedUntil > self.t and dist(f, o) < 8 then return "M1S" end
	end
	return "M1N"
end

local function lastContactT(move) local n = #move.contacts return n > 0 and move.contacts[n].t or 0 end

function World:canCancelInto(f, key)
	local act = f.act
	if not act then return true end
	if act.move.kind == "counter" and not act.triggered then return false end
	if f.inFilm then return false end
	local el = self.t - act.startT
	local isM1 = act.key == "M1N" or act.key == "M1S" or act.key == "M1A"
	local newM1 = key == "M1N" or key == "M1S" or key == "M1A"
	local defensive = key == "GUARD" or key == "DASH"
	if isM1 and act.hitsLanded >= Rules.COMBO_EXIT_FROM and not newM1 then return true end
	if el >= lastContactT(act.move) - EPS and (defensive or (not newM1 and act.hitsLanded > 0 and act.key ~= "ULT")) then return true end
	if el >= lastContactT(act.move) - EPS and defensive then return true end
	return false
end

-- Lance une action. Renvoie "Started" | "Buffered" | "Dead" | "Film" | "Stunned" | "Cooldown" | "Busy" | "Unbound" | "NoCharge".
function World:press(id, key, opts, isRetry)
	opts = opts or {}
	local f = self.byId[id]
	if not f or not f.alive then return "Dead" end
	if f.inFilm then return "Film" end
	if key == "DUO" then return self:pressDuo(f) end
	if (key == "H1" or key == "H2") and not opts.hidden then return "Unbound" end -- les coups cachés ne se lancent jamais par une touche
	local rawM1 = key == "M1" or key == "M1N" or key == "M1S" or key == "M1A"
	if rawM1 and not isRetry and f.act and not self:isStunned(f) and (f.act.key == "M1N" or f.act.key == "M1S" or f.act.key == "M1A") then
		if self:rhythmPress(f, f.act) then return "Perfect" end -- appui pile sur un contact : coup parfait (l'appui est consommé)
	end
	if key == "M1" then
		local h = (not f.act) and self:situationSecret(f) or nil
		if h then key = h; opts = { hidden = true } else key = self:pickM1(f) end
	end
	local resKey = key
	if key == "S4" and f.charId == "Barbare" then
		local tgt = f.lock and self.byId[f.lock] or self:bestTarget(f, 20, 6, f.face)
		resKey = self:etauVariant(f, tgt)
	end
	local move = f.char.moves[resKey]
	if not move then return "Unbound" end
	if self:isStunned(f) then
		if not isRetry then self:bufferPress(f, key, opts) end
		return "Stunned"
	end
	local cdKey = (resKey == "S4B") and "S4" or resKey
	if (f.cdReady[cdKey] or 0) > self.t + EPS then return "Cooldown" end
	if key == "ULT" and not self:canUlt(f) then return "NoCharge" end
	if key == "RIPO" then
		if f.riposteCharges <= 0 or self.t > f.riposteUntil then return "NoCharge" end
	end
	if f.act and not self:canCancelInto(f, key) then
		if not isRetry then self:bufferPress(f, key, opts) end
		return "Buffered"
	end
	self:startAct(f, key, resKey, move, cdKey, opts)
	return "Started"
end

----------------------------------------------------------------------------- ULTIME À DEUX (2v2, duos prévus seulement)
-- L'un appuie (DUO) : demande au partenaire ; le partenaire appuie (DUO) dans les 2 s : le film part. Les DEUX ultimes doivent être prêts.
-- Coût : les deux ultimes. Le lanceur porte le film (saisie comme un ultime : esquivable pendant la mise en place) ; le partenaire
-- joue avec lui (bloqué, intouchable) jusqu'à la fin. Raté = les deux ultimes sont perdus.
function World:partnerOf(f)
	for _, o in ipairs(self.fighters) do if o ~= f and o.team == f.team then return o end end
	return nil
end

function World:duoBlocked(a, b)
	if not a.alive or not b.alive then return "Dead" end
	if a.inFilm or b.inFilm then return "Film" end
	if self:isStunned(a) or self:isStunned(b) then return "Stunned" end
	if not self:canUlt(a) or not self:canUlt(b) then return "NoCharge" end
	if dist(a, b) > Rules.DUO_RANGE + EPS then return "TooFar" end
	return nil
end

function World:pressDuo(f)
	if not (self.cfg.teams == 2 and self.cfg.perTeam == 2) then return "Unavailable" end
	local p = self:partnerOf(f)
	if not p then return "NoPartner" end
	local d = Duos.find(self.duos, f.charId, p.charId)
	if not d then return "NoDuo" end
	local req = self.duoReq[f.team]
	if req and req.to == f.id and self.t <= req.expires + EPS then          -- le partenaire confirme
		self.duoReq[f.team] = nil
		local starter = self.byId[req.from]
		local why = self:duoBlocked(starter, f)
		if why then self:emit({ type = "duo_cancel", from = starter.id, to = f.id, reason = why }) return why end
		self:startDuo(starter, f, d)
		return "Started"
	end
	local why = self:duoBlocked(f, p)
	if why then return why end
	self.duoReq[f.team] = { from = f.id, to = p.id, expires = self.t + Rules.DUO_CONFIRM }
	self:emit({ type = "duo_request", from = f.id, to = p.id, name = d.name, expires = key3(self.t + Rules.DUO_CONFIRM) })
	return "Requested"
end

function World:startDuo(a, b, d)
	local function total(m) local s = 0 for _, c in ipairs(m.contacts or {}) do s += c.dmg end return s end
	local ua, ub = a.char.moves.ULT, b.char.moves.ULT
	local dur = d.duration or Rules.DUO_DURATION
	local move = { key = "DUO", name = d.name, kind = "ult", duration = dur, cooldown = 0, grabAt = Rules.DUO_GRAB_AT, film = true,
		reach = Rules.DUO_REACH, contacts = { { t = dur * 0.85, dmg = Rules.DUO_DMG_MUL * (total(ua) + total(ub)) / 2 } }, duo = true }
	if b.act then self:endAct(b, b.act, "duo") end
	b.buffer = nil; b.guardOn = false
	b.gauge = 0; self.match.ultsUsed[b.id] = true
	b.inFilm = true; b.inDuo = a.id
	self:startAct(a, "ULT", "DUO", move, "DUO", {})
	a.act.duoPartner = b
	self:emit({ type = "duo_start", a = a.id, b = b.id, name = d.name, duration = dur, token = a.act.token })
end

function World:releaseDuo(act)
	local b = act.duoPartner
	if not b then return end
	act.duoPartner = nil
	if b.inDuo then
		b.inDuo = nil
		if not b.session then b.inFilm = false end
		self:emit({ type = "duo_end", b = b.id })
	end
end

----------------------------------------------------------------------------- V2 : coup parfait et coups cachés
-- Appui M1 pendant un M1 : pile sur un contact (+-0,06 s, plus la latence) = coup parfait ; « presque » = faux rythme (le prochain contact perd son bonus).
function World:rhythmPress(f, act)
	local move = act.move
	local el = self.t - act.startT
	local win = Rules.PERFECT_WINDOW + self:slack(f)
	local best, bd = nil, 1e9
	for j, c in ipairs(move.contacts) do
		local d = el - c.t
		if math.abs(d) < math.abs(bd) then best, bd = j, d end
	end
	if not best then return false end
	act.perfect = act.perfect or {}; act.noPerfect = act.noPerfect or {}; act.pfx = act.pfx or {}; act.hitInfo = act.hitInfo or {}
	if math.abs(bd) <= win + EPS then
		if act.perfect[best] or act.noPerfect[best] then return false end
		act.perfect[best] = true
		if best < act.nextIdx then
			-- le contact est déjà passé (appui un peu tardif, latence) : le bonus est rétroactif s'il a touché
			local vic = act.hitInfo[best]
			if vic then
				self:grantPerfect(f, act, best, true)
				if vic.alive and not vic.inFilm then
					self:applyDamage(f, vic, move.contacts[best].dmg * (Rules.PERFECT_MUL - 1), move.contacts[best], move, act, false, { key = "PERFECT" })
				end
			end
		end
		return true
	end
	if (bd < 0 and -bd <= Rules.FAKE_BEFORE) or (bd > 0 and bd <= Rules.FAKE_AFTER) then
		local target = (bd < 0) and best or (best + 1)
		act.noPerfect[target] = true
		self:emit({ type = "rhythm", id = f.id, key = act.key, idx = target, result = "fake" })
	end
	return false
end

function World:grantPerfect(f, act, idx, retro)
	act.pfx = act.pfx or {}
	act.pfx[idx] = true
	f.gauge = math.min(Rules.ULT_NEED, f.gauge + Rules.PERFECT_GAUGE)
	self:emit({ type = "rhythm", id = f.id, key = act.key, idx = idx, result = "perfect", retro = retro or false })
end

-- Le coup caché de ce perso qui se débloque par un combo parfait de la chaîne `key` (M1N ou M1S), ou nil.
function World:rhythmSecret(f, key)
	local H = f.char.hidden
	if not H then return nil end
	for hk, h in pairs(H) do
		if h.trigger == "rhythm" and h.from == key and (f.cdReady[hk] or 0) <= self.t + EPS then return hk end
	end
	return nil
end

-- Coup caché « à la situation » : sort quand on appuie M1 (sans action en cours) dans la bonne situation.
function World:situationSecret(f)
	local H = f.char.hidden
	if not H or self:isStunned(f) then return nil end
	local t = self.t
	for hk, h in pairs(H) do
		if (f.cdReady[hk] or 0) <= t + EPS then
			local ok = false
			if h.trigger == "air" then
				for _, o in ipairs(self.fighters) do
					if self:areEnemies(f, o) and o.alive and not o.inFilm and dist(f, o) <= 7 and (o.y > 0.5 or o.launchedUntil > t) then ok = true end
				end
			elseif h.trigger == "startup" then
				for _, o in ipairs(self.fighters) do
					local oa = o.act
					-- il faut lire l'attaque tôt : la gifle doit TOUCHER avant la fenêtre de choc de son premier contact
					local mv = f.char.moves[hk]
					local need = ((mv.contacts[1] and mv.contacts[1].t) or 0) + Rules.CLASH_WINDOW
					if self:areEnemies(f, o) and o.alive and oa and oa.move.kind == "attack" and oa.key ~= "RIPO"
						and ((oa.move.contacts[1] and oa.move.contacts[1].t or 0) - (t - oa.startT)) > need and inBox(f, o, 5.5, 2.5, f.face) then ok = true end
				end
			elseif h.trigger == "dash" then
				local fwd = f.dashDx * math.cos(f.face) + f.dashDz * math.sin(f.face)
				ok = (t - f.dashT) <= Rules.HIDDEN_DASH_WINDOW and fwd > 0.5 and self:bestTarget(f, 9, 2.5, f.face) ~= nil
			elseif h.trigger == "mark" then
				ok = f.markUntil > t and self:bestTarget(f, 7, 2.5, f.face) ~= nil
			end
			if ok then return hk end
		end
	end
	return nil
end

function World:whiffSecret(f)
	local H = f.char.hidden
	if not H then return nil end
	for hk, h in pairs(H) do
		if h.trigger == "whiff" and (f.cdReady[hk] or 0) <= self.t + EPS then return hk end
	end
	return nil
end

-- Coup caché déclenché pendant un M1 (combo parfait, premier coup raté) : le M1 en cours est remplacé.
function World:startHidden(f, hk, fromAct)
	local move = f.char.moves[hk]
	if not move or (f.cdReady[hk] or 0) > self.t + EPS then return false end
	local carry = fromAct.hitsLanded
	local from = fromAct.key
	self:endAct(f, fromAct, "hidden")
	self:startAct(f, hk, hk, move, hk, { hidden = true, from = from })
	if f.act then f.act.hitsLanded = carry; f.act.landedAny = carry > 0 end
	return true
end

function World:bufferPress(f, key, opts)
	f.buffer = { key = key, opts = opts, expires = self.t + Rules.BUFFER }
end

function World:startAct(f, key, resKey, move, cdKey, opts)
	f.combatT = self.t
	if f.act then self:endAct(f, f.act, "cancelled") end
	f.buffer = nil
	local act = { key = resKey, move = move, startT = self.t, nextIdx = 1, hitsLanded = 0, token = self.nextAttackId,
		reachBonus = (self.t < f.dashUntil + Rules.DASH_RECOVERY) and Rules.DASH_STRIKE_BONUS or 0, grabDone = false }
	self.nextAttackId += 1
	f.act = act
	if move.cooldown and move.cooldown > 0 then f.cdReady[cdKey] = self.t + move.cooldown end
	if key == "ULT" then
		f.gauge = 0; self.match.ultsUsed[f.id] = true
	end
	if key == "RIPO" then
		f.riposteCharges -= 1
		act.isRiposte = true; act.fastRiposte = (self.t - f.riposteFrom) <= Rules.RIPOSTE_FAST + EPS
	end
	local armor = Rules.ARMOR_HITS[f.char.letter]
	f.armorHits = (armor and armor[cdKey]) or 0
	-- orientation initiale : verrou, sinon petite aide à la visée (jamais de portée ou de dégâts en plus)
	local tgt = f.lock and self.byId[f.lock]
	if tgt and tgt.alive then
		f.face = LockOn.turn(f.face, LockOn.angleTo(f, tgt), Rules.TURN_RATE_DEG, 1 / 4)
	else
		local near = self:bestTarget(f, (move.reach or 5.5) * 1.8, 6, f.face)
		if near then
			local want = LockOn.angleTo(f, near)
			if LockOn.angleBetween(math.cos(f.face), math.sin(f.face), near.x - f.x, near.z - f.z) <= math.rad(Rules.AIM_ASSIST_DEG) then f.face = want end
		end
	end
	self:emit({ type = "act_start", id = f.id, key = resKey, name = move.name, token = act.token, duration = move.duration })
	if move.hidden then
		if move.hidden.trigger == "mark" then f.markUntil = 0 end
		self:emit({ type = "hidden", id = f.id, key = resKey, name = move.name, trigger = move.hidden.trigger, from = opts and opts.from or nil, token = act.token })
	end
end

function World:endAct(f, act, reason)
	if f.act ~= act then return end
	if act.session and not act.session.ended and act.session.kind ~= "clash" then self:endFilm(act.session, reason == "completed" and "completed" or reason) end
	f.act = nil
	f.armorHits = 0
	act.token = -1
	if act.duoPartner then self:releaseDuo(act) end
	self:emit({ type = "act_end", id = f.id, key = act.key, reason = reason })
end

-- Coupe l'action en cours (étourdi, mort...). Un film de prise est fermé proprement, une seule fois.
function World:interrupt(f, reason)
	f.buffer = nil
	f.guardOn = false
	local sess = f.session
	if sess and not sess.ended then
		-- règle n°8 : le film d'un ULTIME ne se coupe jamais (ni mort, ni fin de manche, ni étourdissement). Seul reason = "force" (départ du joueur, arrêt du serveur) le coupe.
		if sess.kind ~= "clash" and sess.move and sess.move.kind == "ult" and reason ~= "force" then return end
		-- règle n°8 élargie (Milan, 23/11) : le film d'une compétence (prise, contre) va aussi jusqu'au bout si quelqu'un meurt : la compétence se finit, ensuite le KO.
		if sess.kind ~= "clash" and sess.move and (sess.move.kind == "grab" or sess.move.kind == "counter") and reason == "death" then return end
		self:closeSession(sess, reason)
	end
	if f.act then self:endAct(f, f.act, reason) end
end

-- Vrai tant qu'un film d'ultime est en cours : le jeu ne doit pas terminer la manche (KO ou temps écoulé) avant.
function World:ultFilmActive()
	for sess in pairs(self.sessions) do
		if sess.kind ~= "clash" and sess.move and sess.move.kind == "ult" and not sess.ended then return true end
	end
	return false
end

-- Vrai tant qu'un film (ultime, prise, contre) est en cours : le jeu ne termine pas la manche avant la fin du film.
function World:filmActive()
	for sess in pairs(self.sessions) do
		if sess.kind ~= "clash" and not sess.ended then return true end
	end
	return false
end

function World:guard(id, on)
	local f = self.byId[id]
	if not f or not f.alive then return end
	if on then
		if f.act or f.inFilm or self:isStunned(f) or self:hasStatus(f, "noguard") then return end
		if not f.guardOn then
			f.guardOn = true; f.guardSince = self.t; f.combatT = self.t
			-- anti-spam : relever la garde juste après l'avoir baissée réduit la fenêtre de parade (sinon un appui rapide en boucle parerait tout)
			f.guardSpam = (self.t - (f.guardReleasedAt or -10)) < Rules.PARRY_SPAM_WITHIN
		end
	else
		if f.guardOn then f.guardReleasedAt = self.t end
		f.guardOn = false
	end
end

function World:setMove(id, dx, dz)
	local f = self.byId[id]
	if not f then return end
	local L = hyp(dx, dz)
	if L > 1 then dx, dz = dx / L, dz / L end
	f.moveX, f.moveZ = dx, dz
end

function World:jump(id)
	local f = self.byId[id]
	if f and f.alive and f.y <= 0.01 and not f.inFilm and not self:isStunned(f) and not f.act then f.vy = Rules.JUMP_V0 end
end

-- Dash : direction relative au regard (ou à la cible verrouillée). Renvoie "Started" ou la raison du refus.
function World:dash(id, dx, dz)
	local f = self.byId[id]
	if not f or not f.alive then return "Dead" end
	if f.inFilm or self:isStunned(f) then return "Stunned" end
	if f.dashCharges <= 0 then return "NoCharge" end
	if f.act and not self:canCancelInto(f, "DASH") then return "Busy" end
	local L = hyp(dx, dz)
	if L < 1e-6 then dx, dz = math.cos(f.face), math.sin(f.face) else dx, dz = dx / L, dz / L end
	local back = dx * math.cos(f.face) + dz * math.sin(f.face) < -0.5
	if back and self.t < f.lastBack + Rules.BACKSTEP_BAN then return "BackBan" end
	if back then f.lastBack = self.t end
	if f.act then self:endAct(f, f.act, "cancelled") end
	f.dashCharges -= 1
	table.insert(f.dashRech, self.t + Rules.DASH_RECHARGE)
	f.dashT = self.t; f.dashUntil = self.t + Rules.DASH_TIME; f.dashDx, f.dashDz = dx, dz
	f.dashDist = (dx * math.cos(f.face) + dz * math.sin(f.face) > 0.5) and Rules.DASH_DIST_FORWARD or Rules.DASH_DIST
	f.dashFromX, f.dashFromZ = f.x, f.z
	f.guardOn = false
	self:emit({ type = "dash", id = f.id })
	return "Started"
end

function World:lock(id, targetId)
	local f = self.byId[id]
	if not f then return false end
	if targetId == nil then f.lock = nil return true end
	local tgt = self.byId[targetId]
	local ok = LockOn.valid(f, tgt, function(a, b) return self:areEnemies(a, b) end, Rules.LOCK_RANGE)
	if ok then f.lock = targetId end
	return ok
end

function World:lockNearest(id, camAngle)
	local f = self.byId[id]
	local tgt = LockOn.pick(f, self.fighters, function(a, b) return self:areEnemies(a, b) end, camAngle or f.face)
	if tgt then f.lock = tgt.id return tgt.id end
	f.lock = nil
end

function World:lockNext(id, camAngle, dir)
	local f = self.byId[id]
	local cur = f.lock and self.byId[f.lock]
	local tgt = LockOn.nextTarget(f, cur, self.fighters, function(a, b) return self:areEnemies(a, b) end, camAngle or f.face, dir or 1)
	f.lock = tgt and tgt.id or nil
	return f.lock
end

----------------------------------------------------------------------------- touche, défense, dégâts
function World:applyDamage(att, vic, dmg, c, move, act, isLast, opts)
	opts = opts or {}
	local mul = (self.balance.dm1 and self.balance.dm1[att.char.letter]) or 1
	local dk = self.cfg.dmKey
	if dk then mul *= (self.balance[dk] and self.balance[dk][att.char.letter]) or (dk == "dm2" and att.char.dmg2v2) or 1 end
	if vic.comboOwner and vic.comboOwner ~= att.id and vic.comboUntil > self.t then mul *= (self.cfg.secondAttackerMul or Rules.SECOND_ATTACKER_MUL) end
	if act and act.isRiposte and act.fastRiposte then mul *= Rules.RIPOSTE_FAST_MUL end
	if act and act.dmgMul then mul *= act.dmgMul end
	if act and act.perfMul then mul *= act.perfMul end
	if self.king and self.king.holder == att.id then mul *= self.king.damageMul end
	dmg = dmg * mul
	-- Règle n°8 : dans le film d'un ULTIME, PV à 0 mais le combattant reste en film ; la mort (ko) est annoncée après film_end.
	local sess = vic.session
	local inUltFilm = sess and sess.kind ~= "clash" and sess.move and (sess.move.kind == "ult" or sess.move.kind == "grab" or sess.move.kind == "counter")
	local already = vic.pendingKO ~= nil
	if already then
		-- déjà à 0 PV en attendant la fin du film : les coups suivants s'affichent (VFX) mais ne retirent plus rien
		self:emit({ type = "hit", att = att.id, vic = vic.id, dmg = key3(dmg), key = act and act.key or opts.key, last = isLast, film = opts.film or false, hp = 0, overkill = true })
		return "hit"
	end
	vic.hp -= dmg
	local lethal = vic.hp <= 0
	if lethal then vic.hp = 0 end
	vic.dmgTaken += dmg; att.dmgDealt += dmg
	vic.combatT = self.t; att.combatT = self.t
	vic.gauge = math.min(Rules.ULT_NEED, vic.gauge + dmg * Rules.ULT_GAIN_TAKEN)
	att.gauge = math.min(Rules.ULT_NEED, att.gauge + dmg * Rules.ULT_GAIN_DEALT)
	if Rules.DODGE_REGEN_DMG > 0 then
		for _, who in ipairs({ att, vic }) do
			who.dodgeProg = (who.dodgeProg or 0) + dmg
			if who.dodgeProg >= Rules.DODGE_REGEN_DMG then
				who.dodgeProg -= Rules.DODGE_REGEN_DMG
				if who.dodgeCharges < Rules.DODGE_CHARGES then who.dodgeCharges += 1; self:emit({ type = "dodge_charge", id = who.id, charges = who.dodgeCharges }) end
			end
		end
	end
	vic.comboOwner = att.id; vic.comboUntil = self.t + Rules.COMBO_RESET
	vic.comboHits += 1
	local deferred = lethal and inUltFilm
	self:emit({ type = "hit", att = att.id, vic = vic.id, dmg = key3(dmg), key = act and act.key or opts.key, last = isLast, film = opts.film or false,
		hp = key3(vic.hp), lethal = lethal or nil, deferred = deferred or nil })
	if lethal then
		if deferred then
			vic.pendingKO = att.id
			return "hit"
		end
		local rank = 0 for _, o in ipairs(self.fighters) do if o.alive then rank += 1 end end   -- place au classement (battle royale) : nombre de vivants, victime comprise
		vic.alive = false
		self:onKO(vic, att)
		self:emit({ type = "ko", id = vic.id, by = att.id, rank = rank })
		self:interrupt(vic, "death")
		return "ko"
	end
	return "hit"
end

-- Recul : avance par petits pas pour ne rien traverser (piliers, murs). Renvoie vrai si un obstacle a stoppé la cible.
local function knock(self, att, vic, dist0, dirX, dirZ)
	local moved = 0
	while moved < dist0 - 1e-6 do
		local step = math.min(0.5, dist0 - moved)
		local ox, oz = vic.x, vic.z
		vic.x += dirX * step; vic.z += dirZ * step
		if clampArena(self, vic) then
			moved += hyp(vic.x - ox, vic.z - oz)
			return moved < dist0 - 0.5
		end
		moved += step
	end
	return false
end

function World:tryHit(att, vic, move, c, idx, act, faceOverride)
	local t = self.t
	if vic.inFilm or not vic.alive then return "miss" end
	if self:hasStatus(vic, "invuln") then return "miss" end
	local isLast = idx == #move.contacts
	-- contre en cours : la touche est annulée, le contre se déclenche
	local va = vic.act
	if va and va.move.kind == "counter" and not va.triggered then
		local el, cc = t - va.startT, va.move.counter
		if el >= cc.w0 - EPS and el <= cc.w1 + EPS then
			self:triggerCounter(vic, va, att, act, c)
			return "countered"
		end
	end
	-- choc : deux coups à ±0,10 s se repoussent
	if va and va.move.kind == "attack" and va ~= act and dist(att, vic) <= (va.move.reach or 5.5) + Rules.BODY_RADIUS then
		local el = t - va.startT
		for j = math.max(1, va.nextIdx - 1), #va.move.contacts do
			if math.abs(el - va.move.contacts[j].t) <= Rules.CLASH_WINDOW + EPS then
				va.nextIdx = math.max(va.nextIdx, j + 1)
				for _, p in ipairs({ { att, vic }, { vic, att } }) do
					local a, b = p[1], p[2]
					local dx, dz = a.x - b.x, a.z - b.z
					local L = hyp(dx, dz)
					if L < 1e-6 then dx, dz, L = 1, 0, 1 end
					knock(self, b, a, Rules.CLASH_PUSH, dx / L, dz / L)
					self:addStatus(a, "stun", Rules.CLASH_STUN)
					self:interrupt(a, "clash")
				end
				self:emit({ type = "clash", a = att.id, b = vic.id, scene = self:clashScene(att, vic), styleA = att.char.style, styleB = vic.char.style })
				return "clash"
			end
		end
	end
	-- esquive parfaite : dash lancé dans les 0,12 s avant l'impact
	if vic.dodgeCharges > 0 and (t - vic.dashT) <= Rules.DODGE_WINDOW + self:slack(vic) + EPS and (t - vic.dashT) >= -EPS then
		self:doDodge(vic, att)
		self:variantOnDodge(att, act)
		return "dodged"
	end
	-- garde (de face)
	local dmg = c.dmg
	local blocked = false
	if vic.guardOn and not c.unblockable and facingOK(vic, att, Rules.GUARD_ARC_DEG) then
		if t - vic.guardSince <= (vic.guardSpam and Rules.PARRY_WINDOW_SPAM or Rules.PARRY_WINDOW) + self:slack(vic) + EPS then
			self:addStatus(att, "stun", Rules.PARRY_STUN)
			self:interrupt(att, "parried")
			vic.riposteCharges = Rules.RIPOSTE_AFTER_PARRY; vic.riposteUntil = t + Rules.RIPOSTE_WINDOW; vic.riposteFrom = t
			vic.gauge = math.min(Rules.ULT_NEED, vic.gauge + Rules.ULT_GAIN_READ)
			self:emit({ type = "parry", id = vic.id, att = att.id })
			return "parried"
		end
		dmg = dmg * (1 - Rules.GUARD_REDUCTION)
		blocked = true
		if Rules.BLOCK_SLOW > 0 and act and att.act == act and (act.slowed or 0) < Rules.BLOCK_SLOW_CAP - EPS then
			local d = math.min(Rules.BLOCK_SLOW, Rules.BLOCK_SLOW_CAP - (act.slowed or 0))
			act.slowed = (act.slowed or 0) + d
			act.startT += d   -- tous les contacts restants (et la fin) reculent de d : l'animation côté client doit ralentir d'autant (événement act_slow)
			if act.endAt then act.endAt += d end
			self:emit({ type = "act_slow", id = att.id, key = act.key, delay = d })
		end
		vic.guardBlocks += 1
		self:emit({ type = "block", id = vic.id, att = att.id })
		if vic.guardBlocks >= Rules.GUARD_BREAK_HITS then
			vic.guardOn = false; vic.guardBlocks = 0
			self:addStatus(vic, "stun", Rules.GUARD_BREAK_STUN)
			self:interrupt(vic, "guardbreak")
			self:emit({ type = "guardbreak", id = vic.id })
		end
	end
	-- armure d'un coup : pas d'étourdissement ni de recul, l'action continue
	local armored = vic.armorHits > 0 and dmg > 0
	if armored then vic.armorHits -= 1 end
	local res = self:applyDamage(att, vic, dmg, c, move, act, isLast)
	if res == "ko" then return "hit" end
	if armored or (blocked and vic.guardOn) then return "hit" end
	if dmg > 0 then
		-- un coup d'une chaîne garde la victime étourdie jusqu'au coup suivant (combo vrai), dans la limite de CHAIN_STUN_CAP
		local stun = Rules.HITSTUN
		local nxtC = move.contacts[idx + 1]
		if nxtC and move.kind == "attack" then stun = math.max(stun, math.min(nxtC.t - c.t + Rules.CHAIN_STUN_PAD, Rules.CHAIN_STUN_CAP)) end
		if c.stun then stun = c.stun end
		stun += c.stunAdd or 0
		self:addStatus(vic, "stun", stun)
		if vic.act then self:interrupt(vic, "hit") end
		vic.guardOn = false
	end
	local kf = faceOverride or att.face
	local fx, fz = math.cos(kf), math.sin(kf)
	if c.guardOpen and dmg > 0 then
		vic.guardOn = false
		self:addStatus(vic, "noguard", c.guardOpen)
	end
	if c.launch then vic.launchedUntil = t + Rules.HIDDEN_AIR_WINDOW end
	if isLast then
		local wall = knock(self, att, vic, Rules.KNOCKBACK * (c.knockMul or 1), fx, fz)
		vic.downedUntil = t + Rules.DOWN_TIME
		vic.launchedUntil = t + Rules.HIDDEN_AIR_WINDOW
		self:emit({ type = "knockback", id = vic.id })
		if wall then
			self:addStatus(vic, "stun", Rules.WALL_STUN)
			self:applyDamage(att, vic, Rules.WALL_DMG * (c.wallMul or 1), c, move, act, false, { key = "WALL" })
			self:emit({ type = "wallslam", id = vic.id, att = att.id })
		end
	end
	return "hit"
end

----------------------------------------------------------------------------- films (prises, ultimes, contres)
function World:startFilm(atk, vic, act, move, startT, role)
	local s = { atk = atk, vic = vic, token = act.token, endT = startT + move.duration, ended = false, key = act.key, move = move }
	atk.inFilm, vic.inFilm = true, true
	atk.filmWith, vic.filmWith = vic, atk
	atk.session, vic.session = s, s
	if vic.act then self:endAct(vic, vic.act, "grabbed") end
	vic.guardOn = false; atk.guardOn = false
	vic.dashUntil = -1; atk.dashUntil = -1
	local fx, fz = math.cos(atk.face), math.sin(atk.face)
	vic.x, vic.z = atk.x + fx * Rules.FILM_DIST, atk.z + fz * Rules.FILM_DIST
	clampArena(self, vic)
	vic.face = atk.face + math.pi
	act.session = s; act.victim = vic
	self.sessions[s] = true
	self:emit({ type = "film_start", atk = atk.id, vic = vic.id, key = act.key, name = move.name, duration = move.duration, pauseTimer = move.duration - (self.t - startT), token = act.token })
	return s
end

-- Fin de film : idempotente (mort, chrono, annulation peuvent arriver plusieurs fois, une seule restauration).
function World:endFilm(s, reason)
	if not s or s.ended then return end
	s.ended = true
	self.sessions[s] = nil
	local atk, vic = s.atk, s.vic
	atk.inFilm, vic.inFilm = false, false
	atk.filmWith, vic.filmWith = nil, nil
	atk.session, vic.session = nil, nil
	local fx, fz = math.cos(atk.face), math.sin(atk.face)
	vic.x, vic.z = atk.x + fx * Rules.FILM_END_OFFSET, atk.z + fz * Rules.FILM_END_OFFSET
	clampArena(self, vic); clampArena(self, atk)
	if s.move and s.move.marks and vic.alive then atk.markUntil = self.t + s.move.marks end
	if s.move and s.move.kind == "grab" then vic.grabImmuneUntil = self.t + Rules.GRAB_IMMUNITY end -- ni l'ultime ni le contre ne la donnent
	if vic.alive then
		self:addStatus(vic, "stun", Rules.FILM_END_STUN)
		vic.downedUntil = self.t + Rules.DOWN_TIME
	end
	self:emit({ type = "film_end", atk = atk.id, vic = vic.id, key = s.key, reason = reason })
	if reason ~= "completed" and atk.act and atk.act.session == s then self:endAct(atk, atk.act, reason) end
	if vic.pendingKO then
		local by = vic.pendingKO
		vic.pendingKO = nil
		vic.hp = 0
		local rank = 0 for _, o in ipairs(self.fighters) do if o.alive then rank += 1 end end
		vic.alive = false
		self:onKO(vic, self.byId[by])
		self:emit({ type = "ko", id = vic.id, by = by, rank = rank })
		self:interrupt(vic, "death")
	end
end

function World:resolveGrab(f, act)
	local move = act.move
	-- choc : deux prises de compétence (ou deux ultimes) censées se toucher à leur moment de DÉCLENCHEMENT (saisie), chacune à portée de l'autre.
	-- Prises : saisies à +-0,10 s. Ultimes : à +-ULT_CLASH_WINDOW (le bon timing est une compétence : on contre un ultime en lançant le sien
	-- pour que son déclenchement tombe dans cette fenêtre). Sans ce choc, la 1re saisie attraperait l'autre sans défense (pas un bug).
	if (move.kind == "grab" or move.kind == "ult") and not act.clashDone then
		local isUlt = move.kind == "ult"
		local window = isUlt and Rules.ULT_CLASH_WINDOW or Rules.GRAB_CLASH_WINDOW
		for _, o in ipairs(self.fighters) do
			local oa = o.act
			if self:areEnemies(f, o) and o.alive and not o.inFilm and oa and oa.move.kind == move.kind and not oa.paused and not oa.clashDone
				and oa.move.grabAt and math.abs((self.t - oa.startT) - oa.move.grabAt) <= window + EPS and not oa.grabbed
				and (not isUlt or not oa.grabDone) then
				local reach
				if isUlt then
					local d = dist(f, o)
					reach = d <= (move.reach or 14) + Rules.BODY_RADIUS and d <= (oa.move.reach or 14) + Rules.BODY_RADIUS
				else
					reach = inBox(f, o, (move.reach or 6), Rules.BODY_WIDTH.grab, f.face) and inBox(o, f, (oa.move.reach or 6), Rules.BODY_WIDTH.grab, o.face)
				end
				if reach then
					self:startClash(isUlt and "ult" or "grab", f, o, act, oa)
					return
				end
			end
		end
	end
	-- la protection ne vaut que contre les prises de compétence (kind "grab") : jamais contre l'ultime
	local tgt = self:bestTarget(f, (move.reach or 6) + act.reachBonus, Rules.BODY_WIDTH.grab, f.face, move.kind == "grab")
	if act.forceTarget then
		-- ultime renvoyé après un choc : la cible est la cible du choc, où qu'elle soit (ni esquive ni protection)
		local ft = act.forceTarget
		if ft.alive and not ft.inFilm then
			f.face = LockOn.angleTo(f, ft)
			act.grabbed = true
			self:startFilm(f, ft, act, move, act.startT, "attacker")
			self:emit({ type = "grab", att = f.id, vic = ft.id, key = act.key, returned = true })
			return
		end
	end
	if tgt and tgt.dodgeCharges > 0 and (self.t - tgt.dashT) <= Rules.DODGE_WINDOW + self:slack(tgt) + EPS and (self.t - tgt.dashT) >= -EPS then
		self:doDodge(tgt, f)
		tgt = nil
	elseif not tgt then
		local d = self:dodgeCandidate(f, (move.reach or 6) + act.reachBonus, Rules.BODY_WIDTH.grab, f.face)
		if d then self:doDodge(d, f) end
	end
	if tgt then
		act.grabbed = true
		self:startFilm(f, tgt, act, move, act.startT, "attacker")
		self:emit({ type = "grab", att = f.id, vic = tgt.id, key = act.key })
	else
		act.endAt = self.t + 0.5
		self:emit({ type = "grab_whiff", id = f.id, key = act.key })
	end
end

function World:triggerCounter(def, dact, att, aact, c)
	local cc = dact.move.counter
	self:interrupt(att, "countered")
	dact.triggered = true
	if cc.echo then
		-- Écho de pierre : l'issue dépend de l'instant du coup par rapport à la pose de la garde (cc.w0)
		local el = self.t - dact.startT
		local perfect = el <= cc.w0 + (cc.perfect or 0.20) + EPS
		local v = cc.variants and (perfect and cc.variants.perfect or cc.variants.late)
		dact.variantDone = true
		self:emit({ type = "act_variant", id = def.id, key = dact.key, name = v and v.name or dact.move.name, outcome = perfect and "perfect" or "late",
			animDuration = v and v.animDuration })
		local dx, dz = att.x - def.x, att.z - def.z
		local L = hyp(dx, dz)
		if L < 1e-6 then dx, dz, L = 1, 0, 1 end
		dx, dz = dx / L, dz / L
		if perfect then
			-- Strate ne prend rien ; le vrai est lancé (~9 studs), sonné ~0,5 s ; Strate intouchable 0,5 s ; recharge réduite à 8 s
			self:addStatus(att, "stun", 0.5)
			knock(self, def, att, 9.0, dx, dz)
			self:addStatus(def, "invuln", 0.5)
			def.cdReady["S4"] = self.t + 8
			def.riposteCharges = 1; def.riposteUntil = self.t + Rules.RIPOSTE_WINDOW; def.riposteFrom = self.t
			def.gauge = math.min(Rules.ULT_NEED, def.gauge + Rules.ULT_GAIN_READ)
			dact.endAt = self.t + 0.5
		else
			-- tardif : Strate prend la moitié des dégâts et glisse ; une dalle repousse le vrai (~4 studs) sans le lancer
			if c and c.dmg and c.dmg > 0 then self:applyDamage(att, def, c.dmg * 0.5, c, aact.move, aact, false) end
			knock(self, att, def, 2.0, -dx, -dz)
			knock(self, def, att, 4.0, dx, dz)
			dact.endAt = self.t + 0.5
		end
		self:emit({ type = "echo", id = def.id, att = att.id, outcome = perfect and "perfect" or "late" })
		return
	end
	def.face = LockOn.angleTo(def, att)
	dact.startT = self.t - cc.triggerAt
	dact.grabbed = true
	dact.nextIdx = 1
	for i, c in ipairs(dact.move.contacts) do if c.t >= cc.triggerAt - EPS then dact.nextIdx = i break end end
	self:startFilm(def, att, dact, dact.move, dact.startT, "attacker")
	self:emit({ type = "counter", id = def.id, att = att.id })
end

function World:filmHit(f, act, c, idx)
	local vic = act.victim
	if not vic or not vic.alive or not act.session or act.session.ended then return end
	local isLast = idx == #act.move.contacts
	if c.dmg > 0 then self:applyDamage(f, vic, c.dmg, c, act.move, act, isLast, { film = true }) end
end

----------------------------------------------------------------------------- mise à jour d'un combattant
function World:updateAct(f)
	local act = f.act
	if not act or act.paused then return end
	local move = act.move
	local el = self.t - act.startT
	if move.kind == "counter" and not act.triggered and not act.endAt and el > move.counter.w1 + EPS then
		act.endAt = act.startT + move.counter.w1 + move.counter.miss
		local v = move.counter.variants and move.counter.variants.miss
		if v and not act.variantDone then
			act.variantDone = true
			self:emit({ type = "act_variant", id = f.id, key = act.key, name = v.name, outcome = "miss", animDuration = v.animDuration })
		end
	end
	-- saisie des prises et ultimes
	if move.film and not act.grabDone and not move.counter and el >= (move.grabAt or 0) - EPS then
		act.grabDone = true
		self:resolveGrab(f, act)
		if f.act ~= act then return end
	end
	-- coup caché au rythme : jugé SECRET_DELAY après l'avant-dernier contact, si tous les contacts précédents sont parfaits
	if not act.secretDone and (act.key == "M1N" or act.key == "M1S") and f.char.hidden then
		local n = #move.contacts
		if n >= 3 and act.nextIdx == n and el >= move.contacts[n - 1].t + Rules.SECRET_DELAY - EPS and el < move.contacts[n].t - EPS then
			act.secretDone = true
			local ok = move.contacts[n].t - move.contacts[n - 1].t >= Rules.SECRET_DELAY + 0.08
			for j = 1, n - 1 do if not (act.pfx and act.pfx[j]) then ok = false end end
			local hk = ok and self:rhythmSecret(f, act.key) or nil
			if hk and self:startHidden(f, hk, act) then return end
		end
	end
	while act.nextIdx <= #move.contacts and el >= move.contacts[act.nextIdx].t - EPS do
		local idx = act.nextIdx
		local c = move.contacts[idx]
		act.nextIdx += 1
		if act.grabbed then
			self:filmHit(f, act, c, idx)
		elseif move.film and not move.counter then
			-- prise ratée : rien ne se lance
		elseif move.kind == "counter" then
			-- contacts du contre : seulement après déclenchement
		elseif move.projSpeed then
			-- projectile qui voyage : il part à l'instant du contact, même sans cible devant (on peut le rater en se décalant)
			table.insert(self.projectiles, { att = f, move = move, c = c, idx = idx, act = act, x = f.x, z = f.z, face = f.face,
				speed = move.projSpeed, range = move.reach or 30, travelled = 0 })
			self:emit({ type = "proj", id = f.id, key = act.key, face = f.face, speed = move.projSpeed, range = move.reach or 30 })
		else
			local halfW = (move.kind == "proj") and Rules.BODY_WIDTH.proj or Rules.BODY_WIDTH.melee
			local reach = (c.reach or move.reach or 5.5) + act.reachBonus
			local tgt = self:bestTarget(f, reach, halfW, f.face)
			if tgt then
				local pf = act.perfect and act.perfect[idx] and not (act.noPerfect and act.noPerfect[idx])
				act.perfMul = pf and Rules.PERFECT_MUL or nil
				local r = self:tryHit(f, tgt, move, c, idx, act)
				act.perfMul = nil
				if r == "hit" then
					act.hitsLanded += 1; act.landedAny = true
					act.hitInfo = act.hitInfo or {}; act.hitInfo[idx] = tgt
					if pf then self:grantPerfect(f, act, idx, false) end
				end
				if f.act ~= act then return end
			elseif self:dodgeCandidate(f, reach, halfW, f.face) then
				self:doDodge(self:dodgeCandidate(f, reach, halfW, f.face), f)
				self:variantOnDodge(f, act)
				local hkw = (idx == 1 and act.key == "M1N") and self:whiffSecret(f) or nil
				if hkw and self:startHidden(f, hkw, act) then return end
				if idx == 1 and #move.contacts >= 2 and Rules.WHIFF_CUTS_CHAIN and not act.landedAny then
					act.endAt = math.min(act.endAt or (act.startT + move.duration), self.t + Rules.WHIFF_RECOVERY)
				end
			elseif idx == 1 and #move.contacts >= 2 and Rules.WHIFF_CUTS_CHAIN and not act.landedAny then
				local hkw = (act.key == "M1N") and self:whiffSecret(f) or nil
				if hkw and self:startHidden(f, hkw, act) then return end
				act.endAt = math.min(act.endAt or (act.startT + move.duration), self.t + Rules.WHIFF_RECOVERY)
				self:emit({ type = "whiff", id = f.id, key = act.key })
			end
		end
		if f.act ~= act then return end
	end
	local endAt = act.endAt or (act.startT + move.duration)
	if self.t >= endAt - EPS then self:endAct(f, act, "completed") end
end


----------------------------------------------------------------------------- chocs (ultimes : matraquage ; prises : QTE en chaîne)
function World:clashScene(a, b)
	local x, y = a.char.style, b.char.style
	if x and y then
		local k = (x <= y) and (x .. "|" .. y) or (y .. "|" .. x)
		return Rules.CLASH_SCENES[k] or Rules.CLASH_SCENE_DEFAULT
	end
	return Rules.CLASH_SCENE_DEFAULT
end

function World:closeSession(s, reason)
	if s.kind == "clash" then
		if reason == "death" then
			-- l'un est mort : l'autre est déclaré vainqueur (son acte reprend)
			local w = s.a.alive and s.a or (s.b.alive and s.b or nil)
			self:endClash(s, (s.a.alive ~= s.b.alive) and w or nil, reason)
		else
			self:endClash(s, nil, reason)
		end
	else
		self:endFilm(s, reason)
	end
end

local function lcg(state) return (state * 48271) % 2147483647 end

function World:startClash(kind, a, b, actA, actB)
	local s = { kind = "clash", clashKind = kind, a = a, b = b, actA = actA, actB = actB, startT = self.t, ended = false,
		token = self.nextAttackId, endT = math.huge, resp = {}, count = { [a.id] = 0, [b.id] = 0 }, lastPress = {}, sum = { [a.id] = 0, [b.id] = 0 } }
	self.nextAttackId += 1
	for _, p in ipairs({ { a, actA }, { b, actB } }) do
		local f, act = p[1], p[2]
		act.paused = true; act.pauseStart = self.t; act.clashDone = true
		f.inFilm = true; f.filmWith = (f == a) and b or a; f.session = s
		f.guardOn = false; f.dashUntil = -1; f.buffer = nil
	end
	self.sessions[s] = true
	if kind == "ult" then
		s.mode = "mash"
		s.endT = self.t + Rules.ULT_CLASH_DURATION
		self:emit({ type = "clash_start", clashKind = "ult", a = a.id, b = b.id, mode = "mash", duration = Rules.ULT_CLASH_DURATION, token = s.token,
			pauseTimer = Rules.ULT_CLASH_DURATION })
	else
		s.mode = "chain"
		s.round = 0
		self:emit({ type = "clash_start", clashKind = "grab", a = a.id, b = b.id, mode = "chain", token = s.token, pauseTimer = nil })
		self:chainNextRound(s)
	end
	return s
end

-- matraquage (choc d'ultimes) : un appui par intervalle minimal et par joueur
function World:clashPress(id)
	local f = self.byId[id]
	local s = f and f.session
	if not s or s.kind ~= "clash" or s.mode ~= "mash" or s.ended then return false end
	local last = s.lastPress[id]
	if last and self.t - last < 1 / Rules.CLASH_MASH_MAX_RATE - EPS then return false end
	s.lastPress[id] = self.t
	s.count[id] += 1
	self:emit({ type = "clash_press", id = id, count = s.count[id], other = s.count[(id == s.a.id) and s.b.id or s.a.id] })
	return true
end

function World:mashWinner(s)
	local ca, cb = s.count[s.a.id], s.count[s.b.id]
	if ca > cb then return s.a elseif cb > ca then return s.b end
	return nil
end

-- QTE variable (choc de prises) : chaque tour est un « battement » tiré au hasard (type, touches), jamais le même enchaînement.
function World:rand()
	self.rngState = lcg(self.rngState)
	return self.rngState
end

function World:chainDeadline(s, kind)
	local d = Rules.CLASH_BEATS[kind]
	return math.max(d.min, d.dl * Rules.CLASH_CHAIN_DECAY ^ (s.round - 1))
end

function World:chainPickBeat(s)
	-- types disponibles à ce tour, sans répéter deux fois le même
	local pool, total = {}, 0
	for kind, d in pairs(Rules.CLASH_BEATS) do
		if d.from <= s.round and kind ~= s.lastKind then table.insert(pool, kind) end
	end
	table.sort(pool) -- ordre stable : le tirage ne dépend pas de l'ordre de pairs
	for _, kind in ipairs(pool) do total += Rules.CLASH_BEATS[kind].w end
	local r = self:rand() % total
	local kind = pool[#pool]
	for _, k in ipairs(pool) do
		r -= Rules.CLASH_BEATS[k].w
		if r < 0 then kind = k break end
	end
	-- touches distinctes tirées au hasard
	local symbols = {}
	for _, k in ipairs(Rules.CLASH_KEYS) do table.insert(symbols, k) end
	local function take()
		local i = (self:rand() % #symbols) + 1
		return table.remove(symbols, i)
	end
	local beat = { type = kind, keys = {} }
	local nKeys = ({ TAP = 1, DOUBLE = 2, SEQ2 = 2, ALT = 2, RING = 1, SEQ3 = 3 })[kind]
	for _ = 1, nKeys do table.insert(beat.keys, take()) end
	beat.dl = self:chainDeadline(s, kind)
	if kind == "ALT" then beat.n = Rules.CLASH_BEATS.ALT.n end
	if kind == "RING" then beat.target = beat.dl * (0.35 + 0.45 * ((self:rand() % 1000) / 1000)) end -- instant à viser, entre 35 % et 80 % du délai
	return beat
end

function World:chainNextRound(s)
	s.round += 1
	local beat = self:chainPickBeat(s)
	s.lastKind = beat.type
	s.beat = beat
	s.roundStart = self.t
	s.prog = {}
	for _, f in ipairs({ s.a, s.b }) do s.prog[f.id] = { idx = 1, done = false, failed = false, pressed = {} } end
	self:emit({ type = "clash_round", round = s.round, beatType = beat.type, keys = beat.keys, deadline = key3(beat.dl), target = beat.target and key3(beat.target) or nil,
		n = beat.n, a = s.a.id, b = s.b.id })
end

function World:clashKey(id, key)
	local f = self.byId[id]
	local s = f and f.session
	if not s or s.kind ~= "clash" or s.mode ~= "chain" or s.ended then return false end
	local p = s.prog[id]
	if not p or p.done or p.failed then return false end
	local beat, t = s.beat, self.t
	local rel = t - s.roundStart
	local function inKeys() for _, k in ipairs(beat.keys) do if k == key then return true end end return false end
	if beat.type == "TAP" then
		if key == beat.keys[1] then p.done, p.tDone = true, rel else p.failed = true end
	elseif beat.type == "DOUBLE" then
		if not inKeys() then p.failed = true
		else
			p.pressed[key] = true
			if p.pressed[beat.keys[1]] and p.pressed[beat.keys[2]] then p.done, p.tDone = true, rel end
		end
	elseif beat.type == "SEQ2" or beat.type == "SEQ3" then
		if key == beat.keys[p.idx] then
			p.idx += 1
			if p.idx > #beat.keys then p.done, p.tDone = true, rel end
		else p.failed = true end
	elseif beat.type == "ALT" then
		if key == beat.keys[((p.idx - 1) % 2) + 1] then
			p.idx += 1
			if p.idx > beat.n then p.done, p.tDone = true, rel end
		else p.failed = true end
	elseif beat.type == "RING" then
		if key ~= beat.keys[1] then p.failed = true
		else
			p.err = math.abs(rel - beat.target)
			if p.err <= Rules.CLASH_RING_TOL + self:slack(f) + EPS then p.done, p.tDone = true, rel else p.failed = true end
		end
	end
	self:chainTick(s)
	return true
end

function World:chainTick(s)
	if s.ended then return end
	local a, b = s.a, s.b
	local pa, pb = s.prog[a.id], s.prog[b.id]
	-- un joueur qui n'a pas fini à la fin du délai a raté
	for _, f in ipairs({ a, b }) do
		local p = s.prog[f.id]
		if not p.done and not p.failed and self.t > s.roundStart + s.beat.dl + self:slack(f) + EPS then p.failed = true end
	end
	if not ((pa.done or pa.failed) and (pb.done or pb.failed)) then return end
	local winner, done = nil, false
	if pa.done and pb.done then
		s.sum[a.id] += pa.tDone; s.sum[b.id] += pb.tDone
		local slack = math.max(self:slack(a), self:slack(b))
		if s.beat.type == "RING" then
			if math.abs(pa.err - pb.err) > Rules.CLASH_RING_DIFF + slack + EPS then winner, done = (pa.err < pb.err) and a or b, true end
		elseif math.abs(pa.tDone - pb.tDone) > Rules.CLASH_CHAIN_TOL + slack + EPS then
			winner, done = (pa.tDone < pb.tDone) and a or b, true
		end
	elseif pa.done then winner, done = a, true
	elseif pb.done then winner, done = b, true
	else done = true end                                  -- les deux ont échoué : égalité
	if not done and s.round >= Rules.CLASH_CHAIN_MAXROUNDS then
		done = true
		if s.sum[a.id] < s.sum[b.id] then winner = a elseif s.sum[b.id] < s.sum[a.id] then winner = b end
	end
	if done then self:endClash(s, winner, "completed") else self:chainNextRound(s) end
end

-- Fin d'un choc : le gagnant reprend son acte ; le perdant perd le sien (et l'ultime est consommé, sans remboursement).
function World:endClash(s, winner, reason)
	if s.ended then return end
	s.ended = true
	self.sessions[s] = nil
	local a, b = s.a, s.b
	for _, p in ipairs({ { a, s.actA }, { b, s.actB } }) do
		local f, act = p[1], p[2]
		f.inFilm = false; f.filmWith = nil; f.session = nil
		if f.act == act and act.paused then
			local shift = self.t - act.pauseStart
			act.startT += shift
			if act.endAt then act.endAt += shift end
			act.paused = false
		end
	end
	local loser = nil
	if winner then loser = (winner == a) and b or a end
	if winner and loser then
		local wact = (winner == a) and s.actA or s.actB
		local lact = (loser == a) and s.actA or s.actB
		if s.clashKind == "ult" and winner.act == wact then wact.dmgMul = Rules.ULT_CLASH_WIN_MUL wact.forceTarget = loser end -- il renvoie la puissance : touche à coup sûr
		if loser.act == lact then self:endAct(loser, lact, "clashLost") end
		if loser.alive then
			self:addStatus(loser, "stun", Rules.CLASH_LOSER_STUN)
			local dx, dz = loser.x - winner.x, loser.z - winner.z
			local L = hyp(dx, dz)
			if L < 1e-6 then dx, dz, L = 1, 0, 1 end
			knock(self, winner, loser, 3.0, dx / L, dz / L)
		end
		-- une prise gagnante se joue : sa saisie a eu lieu pendant le choc
		if winner.act == wact and wact.grabDone and not wact.grabbed then self:resolveGrab(winner, wact) end
	else
		-- égalité ou interruption : les deux actes sont annulés
		for _, p in ipairs({ { a, s.actA }, { b, s.actB } }) do
			local f, act = p[1], p[2]
			if f.act == act then self:endAct(f, act, "clashTie") end
			if f.alive then self:addStatus(f, "stun", Rules.CLASH_LOSER_STUN) end
			if s.clashKind == "grab" and f.alive and f.hp > Rules.GRAB_CLASH_TIE_DMG then f.hp -= Rules.GRAB_CLASH_TIE_DMG end
		end
	end
	self:emit({ type = "clash_end", clashKind = s.clashKind, winner = winner and winner.id or nil, loser = loser and loser.id or nil, reason = reason })
end

function World:step()
	self.frame += 1
	local dt = Rules.DT
	self.t = self.frame * dt
	for team, r in pairs(self.duoReq) do                                   -- demande d'ultime à deux non confirmée
		if self.t > r.expires + EPS then self.duoReq[team] = nil; self:emit({ type = "duo_expired", from = r.from, to = r.to }) end
	end
	-- mode arène : retours après un K.O., événements programmés
	if self.cfg.respawn then
		for _, f in ipairs(self.fighters) do if not f.alive and f.respawnAt and self.t >= f.respawnAt - EPS then self:respawn(f) end end
	end
	if self.cfg.events and self.cfg.events.king then
		local ev = self.cfg.events.king
		if self.king then
			if self.t >= self.king.endT - EPS then self:endKing(); self.nextKingT = self.t + (ev.everyS[self:rand() % #ev.everyS + 1]) end
		else
			if not self.nextKingT then self.nextKingT = self.t + (ev.everyS[self:rand() % #ev.everyS + 1]) end
			if self.t >= self.nextKingT - EPS then self:startKing(ev) if not self.king then self.nextKingT = self.t + 30 end end
		end
	end
	-- zone qui rétrécit (battle royale) : dehors, on perd des PV par seconde (pas pendant un film : la compétence ou l'ultime va à son terme)
	local zr = self:zoneRadius()
	if zr then
		if self.frame % 60 == 0 then self:emit({ type = "zone", radius = key3(zr) }) end
		for _, f in ipairs(self.fighters) do
			if f.alive and not f.inFilm and hyp(f.x, f.z) > zr then
				f.hp -= self.cfg.zone.dps * dt
				if f.hp <= 0 then
					f.hp = 0
					local rank = 0 for _, o in ipairs(self.fighters) do if o.alive then rank += 1 end end
					f.alive = false
					self:emit({ type = "ko", id = f.id, by = nil, rank = rank, zone = true })
					self:interrupt(f, "death")
				end
			end
		end
	end
	for _, f in ipairs(self.fighters) do
		if f.alive then
			cleanStatus(self, f)
			-- recharge des dashs
			local i = 1
			while i <= #f.dashRech do
				if f.dashRech[i] <= self.t + EPS then table.remove(f.dashRech, i) f.dashCharges = math.min(Rules.DASH_CHARGES, f.dashCharges + 1) else i += 1 end
			end
			if f.comboHits > 0 and f.comboUntil <= self.t then f.comboHits = 0 f.comboOwner = nil end
			-- verrou : relâché si la cible n'est plus valide
			if f.lock then
				local tgt = self.byId[f.lock]
				local ok = LockOn.valid(f, tgt, function(a, b) return self:areEnemies(a, b) end, Rules.LOCK_BREAK_RANGE)
				if not ok and not (tgt and tgt.alive and f.filmWith == tgt) then f.lock = nil end
			end
			-- saut
			if f.y > 0 or f.vy > 0 then
				f.vy -= Rules.GRAVITY * dt
				f.y = math.max(0, f.y + f.vy * dt)
				if f.y == 0 then f.vy = 0 end
			end
			local busy = f.inFilm or self:isStunned(f)
			if not busy then
				if self.t < f.dashUntil then
					local sp = (f.dashDist or Rules.DASH_DIST) / Rules.DASH_TIME
					f.x += f.dashDx * sp * dt; f.z += f.dashDz * sp * dt
				elseif not f.act or f.act.move.kind == "rush" then
					local sp = f.char.walkSpeed * self:speedMul(f)
					-- course hors combat : même règle dans les 3 modes ; elle sert surtout sur les grandes cartes de l'arène ouverte
					local moving = (f.moveX ~= 0 or f.moveZ ~= 0) and not f.act and not f.guardOn
					if moving then f.moveSince = f.moveSince or self.t else f.moveSince = nil end
					local outOfCombat = self.t - (f.combatT or -100) >= Rules.COMBAT_TAG
					local sprint = moving and outOfCombat and (self.t - f.moveSince) >= Rules.SPRINT_AFTER - EPS
					if sprint ~= (f.sprinting or false) then f.sprinting = sprint; self:emit({ type = "sprint", id = f.id, on = sprint }) end
					if sprint then sp = math.max(sp, Rules.SPRINT_SPEED * self:speedMul(f)) end
					if f.guardOn then sp = math.min(sp, Rules.GUARD_WALK) end
					f.x += f.moveX * sp * dt; f.z += f.moveZ * sp * dt
					if f.act and f.act.move.kind == "rush" then
						local near = 1e9
						for _, o in ipairs(self.fighters) do
							if self:areEnemies(f, o) and o.alive and not o.inFilm then near = math.min(near, dist(f, o)) end
						end
						if near > 2.2 then
							local dx, dz = math.cos(f.face), math.sin(f.face)
							f.x += dx * 18 * dt; f.z += dz * 18 * dt
						end
					end
				end
			end
			clampArena(self, f)
			-- regard : cible verrouillée, sinon sens de la marche
			if not f.inFilm then
				local tgt = f.lock and self.byId[f.lock]
				if tgt and tgt.alive and not self:isStunned(f) then
					if not f.act or f.act.hitsLanded == 0 then f.face = LockOn.turn(f.face, LockOn.angleTo(f, tgt), Rules.TURN_RATE_DEG, dt) end
				elseif (f.moveX ~= 0 or f.moveZ ~= 0) and not f.act and not self:isStunned(f) then
					f.face = LockOn.turn(f.face, math.atan2(f.moveZ, f.moveX), Rules.TURN_RATE_DEG, dt)
				end
			end
			-- étourdi : l'action est coupée (sauf armure ou film)
			if self:isStunned(f) and f.act and not f.inFilm then self:interrupt(f, "stunned") end
			self:updateAct(f)
			-- entrée mémorisée
			if f.buffer then
				if self.t > f.buffer.expires + EPS then f.buffer = nil
				else
					local b = f.buffer
					local r = self:press(f.id, b.key, b.opts, true)
					if r == "Started" then f.buffer = nil end
				end
			end
		end
	end
	-- projectiles en vol
	local i = 1
	while i <= #self.projectiles do
		local p = self.projectiles[i]
		local step = p.speed * dt
		p.x += math.cos(p.face) * step; p.z += math.sin(p.face) * step; p.travelled += step
		local done = p.travelled >= p.range or math.abs(p.x) > self.halfX or math.abs(p.z) > self.halfZ
		for _, o in ipairs(self.obstacles) do
			if math.abs(p.x - o.x) <= o.hx and math.abs(p.z - o.z) <= o.hz then done = true end
		end
		if not done then
			for _, o in ipairs(self.fighters) do
				if self:areEnemies(p.att, o) and o.alive and not o.inFilm
					and hyp(o.x - p.x, o.z - p.z) <= Rules.BODY_RADIUS + Rules.BODY_WIDTH.proj then
					local r = self:tryHit(p.att, o, p.move, p.c, p.idx, p.act, p.face)
					if r ~= "miss" then done = true break end
				end
			end
		end
		if done then table.remove(self.projectiles, i) else i += 1 end
	end
	-- films terminés par le temps
	for s in pairs(self.sessions) do
		if s.kind == "clash" then
			if s.mode == "mash" and self.t >= s.endT - EPS then self:endClash(s, self:mashWinner(s), "completed") end
			if s.mode == "chain" and not s.ended then self:chainTick(s) end
		elseif self.t >= s.endT - EPS then
			self:endFilm(s, "completed")
		end
	end
end

function World:run(seconds, fn)
	local n = math.floor(seconds / Rules.DT + 0.5)
	for _ = 1, n do
		if fn then fn(self) end
		self:step()
	end
end

----------------------------------------------------------------------------- fin de manche
function World:teamAlive(team)
	local n = 0
	for _, f in ipairs(self.fighters) do if f.team == team and f.alive then n += 1 end end
	return n
end
function World:winner()
	if self.cfg.continuous then return nil end   -- mode arène : la partie ne se termine pas
	local alive, last = 0, nil
	local seenT = {}
	for _, f in ipairs(self.fighters) do
		if f.alive and not seenT[f.team] then seenT[f.team] = true alive += 1 last = f.team end
	end
	if alive == 0 then return "draw" end
	if alive == 1 then return last end
	return nil
end
function World:hpFraction(team)
	local hp, mx = 0, 0
	for _, f in ipairs(self.fighters) do if f.team == team then hp += f.hp mx += f.maxHp end end
	return mx > 0 and hp / mx or 0
end
function World:snapshot()
	local parts = { tostring(self.frame) }
	for _, f in ipairs(self.fighters) do
		table.insert(parts, string.format("%s:%.2f,%.2f,%.1f,%d", f.id, f.x, f.z, f.hp, f.act and 1 or 0))
	end
	return table.concat(parts, "|")
end

return World
