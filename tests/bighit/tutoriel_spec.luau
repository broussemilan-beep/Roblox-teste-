local Tutoriel, donnees = LOADED.Tutoriel, LOADED.TutorielDonnees
local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

local function a(o, ty)
	for _, x in o do if x.type == ty then return x end end
	return nil
end

-- Données réelles
local etapes = Tutoriel.etapes(donnees)
check("16 étapes", #etapes == 16, #etapes)
check("S00 premier", etapes[1].id == "S00")
check("S01 texte exact", Tutoriel.etape(donnees, "S01").texte.fr == "Tape le sac !")
check("S02 force 20", Tutoriel.etape(donnees, "S02").sortie.valeur == 20)
local chaine, id = 0, "S00"
while id and chaine < 30 do id = (Tutoriel.etape(donnees, id) or {}).suivante chaine += 1 end
check("chaîne S00->fin de 16", chaine == 16, chaine)

-- Initial
local e0, o0 = Tutoriel.initial(donnees, nil, 0)
check("initial S00", e0.etape == "S00")
check("ordre étape", a(o0, "etape") ~= nil)

-- S00 : 2,5 s ou tap
local e1 = Tutoriel.avancer(e0, { type = "tick", t = 2.4 }, donnees)
check("S00 pas avant 2,5 s", e1.etape == "S00")
local e2, o2 = Tutoriel.avancer(e1, { type = "tick", t = 2.5 }, donnees)
check("S00 -> S01 à 2,5 s", e2.etape == "S01")
check("texte S01 affiché", a(o2, "afficher") and a(o2, "afficher").en == "Tap the bag!")
check("surligner sac", a(o2, "surligner") and a(o2, "surligner").chemin == "Workspace.Dojo.SacEntrainement_1")
check("verif serveur", a(o2, "verif_serveur") ~= nil)
local et = Tutoriel.avancer(e0, { type = "tap_ui", t = 0.5 }, donnees)
check("S00 tap passe", et.etape == "S01")
check("pas de mutation", e0.etape == "S00" and e1.etape == "S00")

-- S01 -> S02 -> S03
local e = Tutoriel.avancer(e2, { type = "frappe", t = 3 }, donnees)
check("frappe -> S02", e.etape == "S02")
e = Tutoriel.avancer(e, { type = "force", valeur = 19, t = 4 }, donnees)
check("force 19 reste S02", e.etape == "S02")
e = Tutoriel.avancer(e, { type = "force", valeur = 20, t = 5 }, donnees)
check("force 20 -> S03", e.etape == "S03")
local s03 = e

-- Idempotence
local x1, ox1 = Tutoriel.avancer(s03, { type = "tick", t = 6 }, donnees)
local x2, ox2 = Tutoriel.avancer(s03, { type = "tick", t = 6 }, donnees)
check("idempotent", x1.etape == x2.etape and #ox1 == #ox2)

-- Échelle d'aide
local h = s03
local niveaux = {}
for _, t in { 12.9, 13, 25, 50, 95 } do
	local o
	h, o = Tutoriel.avancer(h, { type = "tick", t = t }, donnees)
	for _, x in o do if x.type == "aide" then table.insert(niveaux, x.niveau) end end
end
check("aide 1..4", #niveaux == 4 and niveaux[1] == 1 and niveaux[4] == 4, #niveaux)
check("geste -> assisté à 90 s", h.assiste == true and h.etape == "S03")
local h2 = Tutoriel.avancer(h, { type = "tick", t = 96 }, donnees)
check("pas de doublon d'aide", h2.aide == 4)
local h3, oh3 = Tutoriel.avancer(h, { type = "tick", t = 190 }, donnees)
check("absent à 3 min", h3.absent and a(oh3, "absent") ~= nil)
local h4 = Tutoriel.avancer(h3, { type = "frappe", t = 191 }, donnees)
check("action remet l'aide à 0", h4.aide == 0 and not h4.absent)

-- S03 -> S04, ratés -> Perfect assisté
e = Tutoriel.avancer(s03, { type = "lancer", perfect = false, t = 7 }, donnees)
check("lancer -> S04", e.etape == "S04")
for i = 1, 3 do e = Tutoriel.avancer(e, { type = "lancer", perfect = false, t = 7 + i }, donnees) end
check("3 ratés -> assisté", e.assiste == true and e.etape == "S04")
local o
e, o = Tutoriel.avancer(e, { type = "lancer", perfect = false, t = 11 }, donnees)
check("Perfect assisté valide S04", e.etape == "S05" and a(o, "perfect_assiste") ~= nil, e.etape)

-- Monstre : pause et reprise
local p, op = Tutoriel.avancer(e, { type = "monstre_debut", t = 12 }, donnees)
check("pause", p.pause and a(op, "pause") ~= nil)
local p2 = Tutoriel.avancer(p, { type = "noyau_place", t = 13 }, donnees)
check("ignoré en pause", p2.etape == "S05" and not p2.noyau_place)
p2 = Tutoriel.avancer(p2, { type = "tick", t = 500 }, donnees)
check("pas d'aide en pause", p2.aide == 0)
local p3, op3 = Tutoriel.avancer(p2, { type = "monstre_fin", t = 600 }, donnees)
check("reprise même étape", not p3.pause and p3.etape == "S05" and a(op3, "reprise_etape") ~= nil)
check("temps de pause décompté", p3.entree_t == e.entree_t + 588, p3.entree_t)

-- Passer : refusé avant S05 / sans 2 Perfect, accepté sinon
local r, orr = Tutoriel.avancer(s03, { type = "passer", t = 8 }, donnees)
check("passer refusé S03", r.etape == "S03" and a(orr, "refus") ~= nil)
local ps = Tutoriel.avancer(e, { type = "passer", t = 12 }, donnees)
check("passer refusé 1 perfect", ps.etape == "S05")
local e5 = table.clone(e) e5.perfect_total = 2
local pp, opp = Tutoriel.avancer(e5, { type = "passer", t = 12 }, donnees)
check("passer -> S12", pp.etape == "S12")
check("cadeau donné quand même", a(opp, "donner_cadeau") ~= nil and pp.cadeau_donne)
check("choix proposé", a(opp, "proposer_choix") ~= nil)

-- Cadeau unique
local c1, oc1 = Tutoriel.avancer(e, { type = "noyau_place", t = 13 }, donnees)
check("cadeau 1 fois", a(oc1, "donner_cadeau") ~= nil and c1.cadeau_donne)
local _, oc2 = Tutoriel.avancer(c1, { type = "noyau_place", t = 14 }, donnees)
check("pas de 2e cadeau", a(oc2, "donner_cadeau") == nil)

-- Reprise (X_REPRISE)
local rp, orp = Tutoriel.initial(donnees, { etat = "S09", cadeau_donne = true, coup_choisi = "uppercut" }, 0)
check("reprise S09", rp.etape == "S09" and a(orp, "reprise") ~= nil)
check("pas de récompense rejouée", a(orp, "donner_cadeau") == nil)

-- Conditions synthétiques
check("ou", Tutoriel.evaluer(rp, { type = "ou", conditions = { { type = "zone_min", valeur = 5 }, { type = "coup_choisi" } } }, 0))
check("ou faux", not Tutoriel.evaluer(rp, { type = "ou", valeur = { { type = "zone_min", valeur = 5 } } }, 0))
check("type inconnu faux", not Tutoriel.evaluer(rp, { type = "zzz" }, 0))
check("erreur args", not pcall(Tutoriel.avancer, nil, {}, donnees))

-- Partie complète pilotée par les données : jamais bloquée
local function evenementPour(s, t)
	local ty, v = s.type, s.valeur
	if ty == "ou" then local l = s.conditions or v return evenementPour(l[1], t) end
	local m = { frappes_min = "frappe", lancers_min = "lancer", perfect_min = "lancer", noyau_place = "noyau_place",
		minuteur_fini = "minuteur_fini", coup_choisi = "coup_choisi", boss_vaincu = "boss_vaincu", tap_ui = "tap_ui",
		special_utilise = "lancer" }
	if ty == "force_min" then return { type = "force", valeur = v, t = t } end
	if ty == "zone_min" then return { type = "zone", valeur = v, t = t } end
	if ty == "achat" then return { type = "achat", id = type(v) == "string" and v or "Toile_II", t = t } end
	if m[ty] then return { type = m[ty], perfect = true, special = true, id = "coup_1", t = t } end
	return { type = "tick", t = t }
end
local g, t, n = Tutoriel.initial(donnees, nil, 0), 0, 0
while not g.fini and n < 400 do
	n += 1
	t += 1
	local def = Tutoriel.etape(donnees, g.etape)
	g = Tutoriel.avancer(g, evenementPour(def.sortie, t), donnees)
	t += 30
	g = Tutoriel.avancer(g, { type = "tick", t = t }, donnees)
end
check("partie complète jusqu'à S15", g.fini and g.etape == "S15", g.etape)
check("cadeau une fois en partie", g.cadeau_donne)

print(("Tutoriel : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
