--!nonstrict
-- COSMÉTIQUES : scènes de victoire (1v1, 2v2) et émotes. Données + règles pures (le serveur Roblox sauve l'inventaire, l'UI affiche).
-- Décisions de Milan (30/11) :
--   * chaque perso a une scène de victoire 1v1 PAR DÉFAUT, assez simple pour donner envie d'acheter les plus stylées ;
--   * la boutique vend des scènes plus stylées (n'importe quel perso), en 1v1 et en 2v2, et des émotes ;
--   * au début, chaque joueur a UNE seule émote, la même pour tous.
-- Prix en PIÈCES : PROVISOIRES (à caler sur les gains : 1 à 5 pièces par K.O., 100 pour le Roi).
local Cosmetics = {}

Cosmetics.Catalog = {
	-- scènes de victoire 1v1 par défaut (gratuites, simples) : une par perso
	{ id = "v1_def_Replique", kind = "victory1v1", name = "Révérence", default = "Replique", price = 0 },
	{ id = "v1_def_Strate", kind = "victory1v1", name = "Le Socle", default = "Strate", price = 0 },
	{ id = "v1_def_MaitreArmes", kind = "victory1v1", name = "Arme plantée", default = "MaitreArmes", price = 0 },
	{ id = "v1_def_Hautain", kind = "victory1v1", name = "Dos tourné", default = "Hautain", price = 0 },
	{ id = "v1_def_Patch", kind = "victory1v1", name = "Bras qui se referme", default = "Patch", price = 0 },
	{ id = "v1_def_Barbare", kind = "victory1v1", name = "Le Cri", default = "Barbare", price = 0 },
	-- scène 2v2 par défaut (gratuite, simple, pour tous)
	{ id = "v2_def", kind = "victory2v2", name = "Côte à côte", default = "*", price = 0 },
	-- boutique : scènes stylées (tous persos)
	{ id = "v1_trone", kind = "victory1v1", name = "Le Trône", price = 1200 },
	{ id = "v1_aura", kind = "victory1v1", name = "L'Aura", price = 900 },
	{ id = "v2_panier", kind = "victory2v2", name = "Le Panier", price = 1500 },
	{ id = "v2_check", kind = "victory2v2", name = "Le Check", price = 1200 },
	-- émotes : une de départ pour tous, le reste en boutique
	{ id = "emote_salut", kind = "emote", name = "Salut", starter = true, price = 0 },
}

Cosmetics.ById = {}
for _, it in ipairs(Cosmetics.Catalog) do Cosmetics.ById[it.id] = it end

-- Inventaire d'un nouveau joueur : l'émote de départ (les scènes par défaut ne s'achètent pas : elles sont toujours là)
function Cosmetics.starterInventory()
	local inv = { owned = {}, equipped = { victory1v1 = nil, victory2v2 = nil, emotes = {} } }
	for _, it in ipairs(Cosmetics.Catalog) do
		if it.starter then inv.owned[it.id] = true; table.insert(inv.equipped.emotes, it.id) end
	end
	return inv
end

-- Peut-on équiper cet objet dans cet emplacement ?
function Cosmetics.canEquip(inv, itemId, slot)
	local it = Cosmetics.ById[itemId]
	if not it then return false, "Unknown" end
	if it.kind ~= slot then return false, "WrongSlot" end
	if it.price > 0 and not inv.owned[itemId] then return false, "NotOwned" end
	if it.default and it.default ~= "*" then return false, "Default" end     -- les scènes par défaut suivent le perso, on ne les équipe pas
	return true
end

-- Achat : vérifie le prix et le solde (le serveur débite et sauvegarde si ok)
function Cosmetics.buy(inv, coins, itemId)
	local it = Cosmetics.ById[itemId]
	if not it or it.price <= 0 then return false, "NotForSale" end
	if inv.owned[itemId] then return false, "Owned" end
	if coins < it.price then return false, "TooPoor" end
	inv.owned[itemId] = true
	return true, coins - it.price
end

local function defaultFor(kind, charId)
	for _, it in ipairs(Cosmetics.Catalog) do
		if it.kind == kind and (it.default == charId or it.default == "*") then return it.id end
	end
	return nil
end

-- La scène qui passe à la fin du match.
-- winners : liste des gagnants { id, charId, inv, score } (1 en 1v1, 2 en 2v2). duos : liste Duos (facultatif).
-- 1v1 : la scène équipée du gagnant, sinon celle par défaut de son perso.
-- 2v2 : la scène de DUO si les deux gagnants forment un duo qui en a une ; sinon la scène équipée du meilleur des deux (score),
--       sinon celle de l'autre, sinon la scène 2v2 par défaut. Renvoie { scene = id, lead = id du joueur au centre }.
function Cosmetics.victoryScene(mode, winners, duos)
	if mode == "1v1" or #winners == 1 then
		local w = winners[1]
		local eq = w.inv and w.inv.equipped.victory1v1
		if eq and Cosmetics.canEquip(w.inv, eq, "victory1v1") then return { scene = eq, lead = w.id } end
		return { scene = defaultFor("victory1v1", w.charId), lead = w.id }
	end
	local a, b = winners[1], winners[2]
	if (b.score or 0) > (a.score or 0) then a, b = b, a end
	if duos then
		for _, d in ipairs(duos) do
			if d.victory and ((d.a == a.charId and d.b == b.charId) or (d.a == b.charId and d.b == a.charId)) then
				return { scene = d.victory, lead = a.id, duo = d.name }
			end
		end
	end
	for _, w in ipairs({ a, b }) do
		local eq = w.inv and w.inv.equipped.victory2v2
		if eq and Cosmetics.canEquip(w.inv, eq, "victory2v2") then return { scene = eq, lead = w.id } end
	end
	return { scene = defaultFor("victory2v2", "*"), lead = a.id }
end

return Cosmetics
