--!nonstrict
-- BIG HIT : chronologie d'un coup spécial à partir de ses DONNÉES (donnees/coups.json -> Data/Coups.luau). Pur et testable hors Studio.
-- Un coup = 4 phases (anticipation, charge, liberation, impact_consequence). Le client joue les événements dans l'ordre ; le script de la PC de Milan
-- n'a donc qu'à fournir les assets (animation, émetteurs), jamais la logique de temps. Voir coups/MODE_D_EMPLOI_PC.md.
local CoupTimeline = {}

CoupTimeline.PHASES = { "anticipation", "charge", "liberation", "impact_consequence" }
CoupTimeline.BUDGET_MAX = 150                -- particules actives par coup, local (consigne de Milan)
CoupTimeline.OBSERVER_MAX_RATIO = 0.4        -- les autres joueurs voient au plus 40 % du budget local
CoupTimeline.FREEZE_MAX = 0.12               -- arrêt sur image maximal (s)

local function fxCount(f)
	if type(f.emit) == "number" then return f.emit end
	return f.actives_max or 0
end

-- Rôle : "local" (le lanceur) ou "observer" (les 7 autres joueurs : budget réduit, sans secousse, sans lumière, sans arrêt sur image).
-- Renvoie la liste triée d'événements { t, kind, ... }. kinds : phase, fx_burst, fx_start, fx_stop, shake, freeze, light, contact, end.
function CoupTimeline.build(coup, role)
	role = role or "local"
	local ratio = 1
	if role == "observer" then
		ratio = coup.budget_particules_local > 0 and (coup.budget_particules_autres / coup.budget_particules_local) or 0.4
	end
	local ev = {}
	local function add(e) ev[#ev + 1] = e end
	for i, ph in ipairs(coup.phases) do
		add({ t = ph.t0, kind = "phase", name = ph.nom, index = i })
		for _, f in ipairs(ph.fx) do
			local n = fxCount(f)
			if f.emit == "boucle" then
				add({ t = ph.t0, kind = "fx_start", fx = f.id, color = f.couleur_hex, scale = f.echelle, anchor = f.ancre, active = math.max(1, math.floor(n * ratio + 0.5)) })
				add({ t = ph.t1, kind = "fx_stop", fx = f.id, anchor = f.ancre })
			else
				add({ t = ph.t0, kind = "fx_burst", fx = f.id, color = f.couleur_hex, scale = f.echelle, anchor = f.ancre, count = math.max(1, math.floor(n * ratio + 0.5)) })
			end
		end
	end
	local contactT = coup.phases[4].t0
	add({ t = contactT, kind = "contact", marker = "Impact" })
	if role == "local" then
		if coup.secousse then add({ t = contactT, kind = "shake", amplitude = coup.secousse.amplitude, duration = coup.secousse.duree }) end
		if (coup.arret_image_s or 0) > 0 then add({ t = contactT, kind = "freeze", duration = math.min(coup.arret_image_s, CoupTimeline.FREEZE_MAX) }) end
		if coup.lumiere then add({ t = contactT, kind = "light", color = coup.lumiere.couleur_hex, flash = coup.lumiere.flash_s }) end
	end
	add({ t = coup.duree_s, kind = "end" })
	local order = { phase = 1, fx_stop = 2, fx_start = 3, fx_burst = 4, contact = 5, shake = 6, freeze = 7, light = 8, ["end"] = 9 }
	table.sort(ev, function(a, b)
		if a.t ~= b.t then return a.t < b.t end
		return (order[a.kind] or 99) < (order[b.kind] or 99)
	end)
	return ev
end

-- Particules simultanées : les boucles actives + les rafales comptées pendant WINDOW secondes après leur départ (durée de vie moyenne d'une particule).
CoupTimeline.WINDOW = 0.6
function CoupTimeline.peakParticles(coup, role)
	local ev = CoupTimeline.build(coup, role)
	local peak = 0
	for _, probe in ipairs(ev) do
		local t, total = probe.t, 0
		for _, e in ipairs(ev) do
			if e.kind == "fx_burst" and e.t <= t and t < e.t + CoupTimeline.WINDOW then total += e.count end
		end
		local loops = {}
		for _, e in ipairs(ev) do
			if e.t <= t then
				if e.kind == "fx_start" then loops[e.fx .. "@" .. tostring(e.anchor)] = e.active
				elseif e.kind == "fx_stop" and e.t < t then loops[e.fx .. "@" .. tostring(e.anchor)] = nil end
			end
		end
		for _, a in pairs(loops) do total += a end
		if total > peak then peak = total end
	end
	return peak
end

-- Contrôles d'un coup. Renvoie la liste des erreurs (vide = bon).
function CoupTimeline.validate(coup)
	local errs = {}
	local function e(m) errs[#errs + 1] = (coup.id or "?") .. " : " .. m end
	if #coup.phases ~= 4 then e("il faut 4 phases") return errs end
	local prev = 0
	for i, ph in ipairs(coup.phases) do
		if ph.nom ~= CoupTimeline.PHASES[i] then e("phase " .. i .. " doit s'appeler " .. CoupTimeline.PHASES[i]) end
		if math.abs(ph.t0 - prev) > 0.051 then e("phase " .. i .. " ne commence pas là où la précédente finit") end
		if ph.t1 <= ph.t0 then e("phase " .. i .. " de durée nulle") end
		prev = ph.t1
		for _, f in ipairs(ph.fx) do
			local n = tonumber(string.match(f.id, "^fx(%d%d%d)$"))
			if not n or n < 1 or n > 101 then e("effet inconnu " .. tostring(f.id)) end
		end
	end
	if math.abs(prev - coup.duree_s) > 0.11 then e("durée " .. coup.duree_s .. " différente de la fin des phases " .. prev) end
	if coup.budget_particules_local > CoupTimeline.BUDGET_MAX then e("budget local > 150") end
	if coup.budget_particules_autres > coup.budget_particules_local * CoupTimeline.OBSERVER_MAX_RATIO + 1e-9 then e("budget des autres > 40 % du local") end
	if (coup.arret_image_s or 0) > CoupTimeline.FREEZE_MAX + 1e-9 then e("arrêt sur image > 0,12 s") end
	local peak = CoupTimeline.peakParticles(coup, "local")
	if peak > coup.budget_particules_local then e("pic de particules " .. peak .. " > budget " .. coup.budget_particules_local) end
	return errs
end

return CoupTimeline
