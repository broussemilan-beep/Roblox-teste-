local Politique, Flags, ArretDoux = LOADED.Politique, LOADED.Flags, LOADED.ArretDoux

local passed, failed = 0, 0
local function check(name, cond, info) if cond then passed += 1 else failed += 1 print("ECHEC : " .. name .. (info and (" -> " .. tostring(info)) or "")) end end

local function contient(liste, x)
	for _, v in ipairs(liste) do
		if v == x then
			return true
		end
	end
	return false
end

-- ===================== Politique =====================
local OUVERT = {
	ArePaidRandomItemsRestricted = false,
	IsPaidItemTradingAllowed = true,
	AreAdsAllowed = true,
	AllowedExternalLinkReferences = { "Discord", 3, "YouTube" },
}

do
	local p = Politique.pour(nil)
	check("nil : restreint", p.objetsAleatoiresPayantsRestreints == true)
	check("nil : échange interdit", p.echangeAutorise == false)
	check("nil : pubs interdites", p.publicitesAutorisees == false)
	check("nil : non fiable", p.fiable == false)
	check("nil : aucun lien", #p.liensExternes == 0)

	local v = Politique.pour({})
	check("vide : restreint", v.objetsAleatoiresPayantsRestreints == true)
	check("vide : fiable mais champs douteux", v.fiable == true and #v.champsDouteux == 4, #v.champsDouteux)

	local e = Politique.pour({ erreur = "timeout", ArePaidRandomItemsRestricted = false })
	check("erreur : restreint malgré le champ", e.objetsAleatoiresPayantsRestreints == true)

	local t = Politique.pour({ ArePaidRandomItemsRestricted = "false" })
	check("mauvais type : restreint", t.objetsAleatoiresPayantsRestreints == true)
	check("mauvais type signalé", contient(t.champsDouteux, "ArePaidRandomItemsRestricted"))

	local o = Politique.pour(OUVERT)
	check("ouvert : non restreint", o.objetsAleatoiresPayantsRestreints == false)
	check("ouvert : échange", o.echangeAutorise == true)
	check("ouvert : pubs", o.publicitesAutorisees == true)
	check("ouvert : liens filtrés", #o.liensExternes == 2 and o.liensExternes[2] == "YouTube")
	check("ouvert : liens copiés", o.liensExternes ~= OUVERT.AllowedExternalLinkReferences)
	check("entrée intacte", #OUVERT.AllowedExternalLinkReferences == 3)
	check("lien autorisé", Politique.lienAutorise(o, "Discord") == true)
	check("lien refusé", Politique.lienAutorise(o, "TikTok") == false)

	local r = Politique.pour({ ArePaidRandomItemsRestricted = true, IsPaidItemTradingAllowed = true })
	check("restreint => pas d'échange payant", r.echangeAutorise == false)

	local o2 = Politique.pour(OUVERT)
	check("idempotent", o2.objetsAleatoiresPayantsRestreints == o.objetsAleatoiresPayantsRestreints
		and o2.echangeAutorise == o.echangeAutorise and o2 ~= o)

	local b = Politique.boutons(r)
	check("boutons restreint masqués", not b.noyauPayant and not b.boostChance and not b.passChance
		and not b.chanceServeur and not b.bundleAvecNoyau and not b.ouvertureImmediatePayante)
	check("détails toujours visibles", b.detailsProbabilites == true)
	local bo = Politique.boutons(o)
	check("boutons ouverts", bo.noyauPayant and bo.boostChance and bo.passChance)
	check("boutons sur nil : masqués", Politique.boutons(nil).noyauPayant == false)

	check("voir Noyau : restreint non", Politique.peutVoirNoyauPayant(r) == false)
	check("voir Noyau : ouvert oui", Politique.peutVoirNoyauPayant(o) == true)
	local okA, raisonA = Politique.peutAcheterNoyauPayant(r)
	check("achat restreint refusé", okA == false and raisonA == "politique_restreinte")
	check("achat ouvert accepté", (Politique.peutAcheterNoyauPayant(o)) == true)
	check("table brute non normalisée => refus", (Politique.peutAcheterNoyauPayant(OUVERT)) == false)

	-- estPaye
	check("estPaye nil", Politique.estPaye(nil) == true)
	check("estPaye vide", Politique.estPaye({}) == true)
	check("estPaye paye=true", Politique.estPaye({ paye = true }) == true)
	check("estPaye paye=false", Politique.estPaye({ paye = false }) == false)
	check("estPaye paye mauvais type", Politique.estPaye({ paye = "non" }) == true)
	check("estPaye origine gratuit", Politique.estPaye({ origine = "boss" }) == false)
	check("estPaye origine robux", Politique.estPaye({ origine = "robux" }) == true)
	check("estPaye boost payé [?]", Politique.estPaye({ origine = "boost_paye" }) == true)
	check("estPaye origine inconnue", Politique.estPaye({ paye = false, origine = "mystere" }) == true)
	check("estPaye contradiction => payant", Politique.estPaye({ paye = false, origine = "robux" }) == true)

	-- échange
	local okE = Politique.peutEchanger(o, o, { paye = true })
	check("échange payé, deux ouverts", okE == true)
	local okE2, rE2 = Politique.peutEchanger(o, r, { paye = true })
	check("échange payé, un restreint", okE2 == false and rE2 == "echange_paye_interdit")
	check("échange gratuit, restreint", (Politique.peutEchanger(r, r, { origine = "quete" })) == true)
	local okE3, rE3 = Politique.peutEchanger(o, o, nil)
	check("échange objet invalide", okE3 == false and rE3 == "objet_invalide")
	check("échange provenance inconnue, restreint", (Politique.peutEchanger(r, o, {})) == false)

	-- boutique
	local produits = {
		{ id = "noyau_lie", aleatoirePaye = true },
		{ id = "cosmetique", aleatoirePaye = false },
		{ id = "boost_x4" }, -- champ absent => aléatoire payant
	}
	local fr = Politique.filtrerBoutique(r, produits)
	check("boutique restreinte filtrée", #fr == 1 and fr[1].id == "cosmetique", #fr)
	local fo = Politique.filtrerBoutique(o, produits)
	check("boutique ouverte complète", #fo == 3 and fo ~= produits)
	check("boutique entrée intacte", #produits == 3)
	check("boutique nil", #Politique.filtrerBoutique(o, nil) == 0)
end

-- ===================== Flags =====================
do
	local d = Flags.lire(nil)
	check("flags défauts source", d.source == "defauts")
	check("défaut noyauxPayants off", d.valeurs.noyauxPayants == false)
	check("défaut echange off", d.valeurs.echange == false)
	check("défaut boostsChance off", d.valeurs.boostsChance == false)
	check("défaut monstresServeur on", d.valeurs.monstresServeur == true)
	check("défaut evenements off", d.valeurs.evenements == false)
	check("défaut ouvertureImmediate off", d.valeurs.ouvertureImmediate == false)

	local config = { noyauxPayants = true, echange = "oui", boostsChance = 1, monstresServeur = false, zzz = true, aaa = 2 }
	local f = Flags.lire(config)
	check("config valide prise", f.valeurs.noyauxPayants == true)
	check("false explicite pris", f.valeurs.monstresServeur == false)
	check("mauvais type ignoré (chaîne)", f.valeurs.echange == false)
	check("mauvais type ignoré (nombre)", f.valeurs.boostsChance == false)
	check("ignorés listés", #f.ignores == 2 and contient(f.ignores, "echange") and contient(f.ignores, "boostsChance"))
	check("inconnus triés", #f.inconnus == 2 and f.inconnus[1] == "aaa" and f.inconnus[2] == "zzz")
	check("absent => défaut", f.valeurs.evenements == false)
	check("config non modifiée", config.echange == "oui" and config.zzz == true)
	local f2 = Flags.lire(config)
	check("lecture idempotente", f2.valeurs.noyauxPayants == f.valeurs.noyauxPayants and f2 ~= f)
	check("config non table", Flags.lire("x").source == "defauts")

	check("actif config", Flags.actif(f, "noyauxPayants") == true)
	check("actif nom inconnu", Flags.actif(f, "inexistant") == false)
	check("actif flags nil => défaut", Flags.actif(nil, "monstresServeur") == true)
	check("actif flags nil noyaux off", Flags.actif(nil, "noyauxPayants") == false)
	check("actif valeur corrompue => défaut", Flags.actif({ valeurs = { echange = "oui" } }, "echange") == false)

	check("relire jamais lu", Flags.doitRelire(nil, 100) == true)
	check("relire 59 s", Flags.doitRelire(100, 159) == false)
	check("relire 60 s", Flags.doitRelire(100, 160) == true)
	check("relire horloge recule", Flags.doitRelire(100, 50) == true)
	check("relire période custom", Flags.doitRelire(0, 10, 10) == true)
	check("relire période invalide => 60", Flags.doitRelire(0, 30, -5) == false)

	local diff = Flags.diff(d, f)
	check("diff : deux changements", #diff == 2, #diff)
	check("diff ordre", diff[1].nom == "noyauxPayants" and diff[1].avant == false and diff[1].apres == true)
	check("diff monstres", diff[2].nom == "monstresServeur" and diff[2].apres == false)
	check("diff identique vide", #Flags.diff(f, f2) == 0)
end

-- ===================== ArretDoux =====================
do
	check("erreur sans paramètre", pcall(ArretDoux.etat, nil) == false)
	check("erreur maintenant NaN", pcall(ArretDoux.etat, { maintenant = 0 / 0 }) == false)
	check("erreur maintenant infini", pcall(ArretDoux.etat, { maintenant = math.huge }) == false)

	local n = ArretDoux.etat({ maintenant = 0 })
	check("sans arrêt : normal", n.phase == "normal" and n.achatsNoyauxBloques == false and #n.actions == 0)

	local a = ArretDoux.etat({ maintenant = 0, arretA = 1000 })
	check("loin : normal", a.phase == "normal" and a.achatsNoyauxBloques == false)
	check("loin : 700 s avant fenêtre", a.secondesAvantFenetre == 700, a.secondesAvantFenetre)
	check("fenêtre défaut 5 min", a.fenetreMinutes == 5 and a.debutFenetre == 700)

	local b = ArretDoux.etat({ maintenant = 699.9, arretA = 1000 })
	check("juste avant fenêtre", b.phase == "normal")

	local c = ArretDoux.etat({ maintenant = 700, arretA = 1000 })
	check("bord fenêtre inclus", c.phase == "fenetre")
	check("fenêtre : achats bloqués", c.achatsNoyauxBloques == true and c.sauvegardeForcee == true)
	check("fenêtre : actions", contient(c.actions, "bloquer_achats_noyaux")
		and contient(c.actions, "forcer_sauvegarde") and contient(c.actions, "annoncer"))
	check("fenêtre : 5 minutes annoncées", c.minutesAnnoncees == 5 and c.secondesRestantes == 300)

	local c2 = ArretDoux.etat({ maintenant = 800, arretA = 1000, derniereSauvegardeForcee = 700, derniereAnnonceMinutes = 4 })
	check("idempotent : pas de 2e sauvegarde", not contient(c2.actions, "forcer_sauvegarde"))
	check("idempotent : pas de 2e annonce", not contient(c2.actions, "annoncer"))
	check("idempotent : toujours bloqué", c2.achatsNoyauxBloques == true)

	local c3 = ArretDoux.etat({ maintenant = 800, arretA = 1000, derniereSauvegardeForcee = 699 })
	check("sauvegarde ancienne => refaire", contient(c3.actions, "forcer_sauvegarde"))

	local c4 = ArretDoux.etat({ maintenant = 999.5, arretA = 1000 })
	check("dernière demi-seconde : 1 minute", c4.minutesAnnoncees == 1)

	local z = ArretDoux.etat({ maintenant = 1000, arretA = 1000 })
	check("arrêt atteint", z.phase == "arret" and z.secondesRestantes == 0)
	check("arrêt : sauvegarde finale + expulsion", contient(z.actions, "sauvegarde_finale") and contient(z.actions, "expulser_joueurs"))
	local z2 = ArretDoux.etat({ maintenant = 1200, arretA = 1000, derniereSauvegardeForcee = 1001 })
	check("arrêt : finale pas refaite", not contient(z2.actions, "sauvegarde_finale") and contient(z2.actions, "expulser_joueurs"))
	check("arrêt dépassé : restant 0", z2.secondesRestantes == 0)

	local g = ArretDoux.etat({ maintenant = 0, arretA = "demain" })
	check("arretA invalide : doute bloquant", g.phase == "doute" and g.achatsNoyauxBloques == true)
	check("doute : sauvegarde demandée", contient(g.actions, "forcer_sauvegarde"))

	local h = ArretDoux.etat({ maintenant = 0, arretA = 1000, fenetreMinutes = -3 })
	check("fenêtre négative => défaut", h.fenetreMinutes == 5)
	local i = ArretDoux.etat({ maintenant = 400, arretA = 1000, fenetreMinutes = 10 })
	check("fenêtre 10 min", i.phase == "fenetre" and i.minutesAnnoncees == 10)

	-- décision combinée
	local polO = Politique.pour(OUVERT)
	local polR = Politique.pour(nil)
	local fOn = Flags.lire({ noyauxPayants = true })
	local fOff = Flags.lire(nil)
	local libre = ArretDoux.etat({ maintenant = 0 })
	check("achat tout ok", (ArretDoux.autoriserAchatNoyau(polO, fOn, libre)) == true)
	local _, r1 = ArretDoux.autoriserAchatNoyau(polR, fOn, libre)
	check("achat refus politique", r1 == "politique")
	local _, r2 = ArretDoux.autoriserAchatNoyau(polO, fOff, libre)
	check("achat refus flag", r2 == "flag")
	local _, r3 = ArretDoux.autoriserAchatNoyau(polO, fOn, c)
	check("achat refus fenêtre", r3 == "arret")
	local _, r4 = ArretDoux.autoriserAchatNoyau(polO, fOn, nil)
	check("achat refus état d'arrêt inconnu", r4 == "arret")
end

print(("Politique : %d réussis, %d échecs"):format(passed, failed))
if failed > 0 then error("tests en échec") end
