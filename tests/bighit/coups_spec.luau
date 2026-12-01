local CT, Coups, Hatch = LOADED.CoupTimeline, LOADED.Coups, LOADED.Hatch
local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end
check("240 coups", #Coups == 240, #Coups)
local perZone, ids, names = {}, {}, {}
local fails = 0
for _, c in ipairs(Coups) do
	perZone[c.zone] = perZone[c.zone] or {}
	perZone[c.zone][c.rang] = (perZone[c.zone][c.rang] or 0) + 1
	check("id unique " .. c.id, not ids[c.id]) ids[c.id] = true
	check("nom unique " .. c.nom, not names[string.lower(c.nom)]) names[string.lower(c.nom)] = true
	local errs = CT.validate(c)
	if #errs > 0 then fails += 1 print("  " .. errs[1]) end
	check("rang 1 à 8 : " .. c.id, c.rang >= 1 and c.rang <= 8)
end
for z = 1, 30 do
	for r = 1, 8 do check("zone " .. z .. " rang " .. r .. " : un seul coup", perZone[z] and perZone[z][r] == 1, perZone[z] and perZone[z][r]) end
end
check("tous les coups passent la chronologie (pic de particules compris)", fails == 0, fails .. " en échec")
print(("BigHit Coups : %d réussis, %d échecs (%d coups hors budget de pic)"):format(passed, failed, fails))
if failed > 0 then error("tests en échec") end
