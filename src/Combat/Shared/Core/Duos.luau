--!nonstrict
-- ULTIMES À DEUX (2v2) : seulement pour les duos prévus, chaque duo a son combo (Milan, 30/11).
-- Données à la main (pas générées). Un duo = deux persos (ordre indifférent), un nom, une durée de film (s).
-- Les deux premiers sont les idées de Milan du 30/11, en BROUILLON : il n'a pas encore fixé quels duos existeront.
local Duos = {}

Duos.List = {
	{ a = "Patch", b = "Strate", name = "Le Colosse", duration = 7.0, draft = true },   -- golem de pierre et de technologie
	{ a = "Patch", b = "Barbare", name = "La Chaîne", duration = 7.5, draft = true },  -- combo enchaîné à deux
}

-- Le duo formé par deux persos (ou nil)
function Duos.find(list, charA, charB)
	for _, d in ipairs(list or Duos.List) do
		if (d.a == charA and d.b == charB) or (d.a == charB and d.b == charA) then return d end
	end
	return nil
end

return Duos
