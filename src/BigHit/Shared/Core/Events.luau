--!nonstrict
-- BIG HIT : planificateur des monstres d'événement. Pur (aucun service Roblox), déterministe, testable hors Studio.
-- Décisions de Milan (30/11) : un monstre de serveur toutes les 10 min ; pitié de serveur à 2 h (12 créneaux).
-- Tirage pondéré sur 8 rangs ; après PITIE_CRENEAUX créneaux sans rang >= RANG_RARE, le suivant est tiré parmi les rangs rares.
-- Le serveur appelle Events.new(graine) puis state:advance(créneau) pour chaque créneau ; créneau = floor(os.time() / SLOT_SECONDS),
-- ce qui synchronise l'horloge entre serveurs (le rendez-vous « :10, :20, :30 » existe pour tous).
local Events = {}

Events.SLOT_SECONDS = 600
Events.PITIE_CRENEAUX = 12
Events.RANG_RARE = 5
-- Noms de travail (la liste finale des 8 monstres est dans CONCEPTION_V5 §4.2 ; seul l'ordre des rangs compte ici).
Events.MONSTRES = {
	{ rank = 1, name = "Gros-Sable", weight = 40 },
	{ rank = 2, name = "Médusac", weight = 25 },
	{ rank = 3, name = "Punchiball", weight = 15 },
	{ rank = 4, name = "Oni-Tatami", weight = 9 },
	{ rank = 5, name = "Sacraken", weight = 5.5 },
	{ rank = 6, name = "Titan-Tonnerre", weight = 3 },
	{ rank = 7, name = "Nébulosac", weight = 1.9 },
	{ rank = 8, name = "Reine Sélénite", weight = 0.6 },
}

function Events.slotAt(unixTime) return math.floor(unixTime / Events.SLOT_SECONDS) end
function Events.slotStart(slot) return slot * Events.SLOT_SECONDS end

-- Générateur pseudo-aléatoire (mulberry32), déterministe : la même graine donne la même suite sur tout serveur.
local function newRng(seed)
	local s = seed % 4294967296
	return function()
		s = (s + 0x6D2B79F5) % 4294967296
		local t = bit32.bxor(s, bit32.rshift(s, 15))
		t = (t * (bit32.bor(s, 1))) % 4294967296
		t = bit32.bxor(t, (t + (bit32.bxor(t, bit32.rshift(t, 7))) * (bit32.bor(t, 61)) % 4294967296) % 4294967296)
		return bit32.bxor(t, bit32.rshift(t, 14)) / 4294967296
	end
end
Events.newRng = newRng

local function pick(list, rng)
	local total = 0
	for _, m in ipairs(list) do total += m.weight end
	local r = rng() * total
	for _, m in ipairs(list) do
		r -= m.weight
		if r < 0 then return m end
	end
	return list[#list]
end

local State = {}
State.__index = State

function Events.new(seed)
	return setmetatable({ rng = newRng(seed or 1), without = 0, lastSlot = nil, history = {} }, State)
end

-- Tire le monstre d'un créneau. Un créneau déjà tiré renvoie le même résultat (idempotent), un trou de créneaux est comblé dans l'ordre.
function State:advance(slot)
	if self.lastSlot ~= nil and slot <= self.lastSlot then return self.history[slot] end
	local from = (self.lastSlot or (slot - 1)) + 1
	local last
	for s = from, slot do
		local list = Events.MONSTRES
		local forced = self.without >= Events.PITIE_CRENEAUX
		if forced then
			list = {}
			for _, m in ipairs(Events.MONSTRES) do if m.rank >= Events.RANG_RARE then table.insert(list, m) end end
		end
		local m = pick(list, self.rng)
		self.without = (m.rank >= Events.RANG_RARE) and 0 or (self.without + 1)
		last = { slot = s, rank = m.rank, name = m.name, byPity = forced }
		self.history[s] = last
		self.lastSlot = s
	end
	return last
end

-- Secondes avant le prochain créneau (pour le minuteur et l'annonce « arrive dans 30 s » : annoncer si <= 30).
function Events.secondsToNext(unixTime)
	return Events.SLOT_SECONDS - (unixTime % Events.SLOT_SECONDS)
end

return Events
