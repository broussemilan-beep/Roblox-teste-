local CT, Techniques = LOADED.CoupTimeline, LOADED.Techniques
local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end
check("16 techniques chargées", #Techniques == 16, #Techniques)
for _, c in ipairs(Techniques) do
	local errs = CT.validate(c)
	check("valide : " .. c.id, #errs == 0, errs[1])
	local ev = CT.build(c, "local")
	local sorted, hasEnd, contacts = true, false, 0
	for i = 2, #ev do if ev[i].t < ev[i - 1].t then sorted = false end end
	for _, e in ipairs(ev) do if e.kind == "end" then hasEnd = true end if e.kind == "contact" then contacts += 1 end end
	check("événements triés : " .. c.id, sorted) check("un seul contact et une fin : " .. c.id, contacts == 1 and hasEnd)
	local obs = CT.build(c, "observer")
	for _, e in ipairs(obs) do
		if e.kind == "shake" or e.kind == "freeze" or e.kind == "light" then check("l'observateur ne reçoit pas " .. e.kind .. " : " .. c.id, false) end
	end
	local pl, po = CT.peakParticles(c, "local"), CT.peakParticles(c, "observer")
	check("pic observateur <= 40 % + arrondis : " .. c.id, po <= math.max(pl * 0.4 + 8, 6), po .. " contre " .. pl)
end
-- coup fabriqué : les fautes sont détectées
local bad = { id = "bad", duree_s = 2, budget_particules_local = 200, budget_particules_autres = 150, arret_image_s = 0.3,
	phases = { { nom = "anticipation", t0 = 0, t1 = 0.5, fx = { { id = "fx999", emit = 5 } } }, { nom = "charge", t0 = 0.6, t1 = 1, fx = {} }, { nom = "liberation", t0 = 1, t1 = 1.5, fx = {} }, { nom = "impact_consequence", t0 = 1.5, t1 = 2, fx = {} } } }
local errs = CT.validate(bad)
check("un mauvais coup produit des erreurs", #errs >= 5, #errs)
print(("BigHit CoupTimeline : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
