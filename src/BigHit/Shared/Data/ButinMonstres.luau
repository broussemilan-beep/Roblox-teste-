--!nonstrict
-- BIG HIT : table de butin des 8 monstres de serveur (CONCEPTION_V5 §5.4). Données pures, sans logique.
-- Jetons : barème de base de 40 (Gros-Sable) à 400 (Reine), ensuite × p̂ × N borné entre 0,5× et 2× (voir Butin.jetonsCombat).
-- Exclusif : id et nom VISÉS par la conception. L'id réel du catalogue Coups est obtenu au chargement par Butin.resoudreContenu
-- (id exact, puis nom, puis coup de base contenu dans le nom, puis même rang) ; la référence d'origine est conservée dans exclusif.source.
-- Taux d'exclusif : PAR TIRAGE. Couronne : PAR COMBAT, Actif minimum (taux Actif / taux MVP). Les couronnes ne sont jamais achetables.
local M = {}

M.VERSION = 1
M.BAREME_JETONS = { min = 40, max = 400 }

-- Piste de maîtrise : paliers atteints au nombre de victoires ACTIVES contre un même monstre.
M.MAITRISE = {
	{ victoires = 3, type = "jetons", valeur = 100 },
	{ victoires = 5, type = "titre", valeur = "Chasseur" },
	{ victoires = 10, type = "jetons", valeur = 300 },
	{ victoires = 15, type = "cadre", valeur = "Cadre du monstre" },
	{ victoires = 20, type = "jetons", valeur = 600 },
	{ victoires = 30, type = "aura", valeur = "Aura du monstre" },
}

M.MONSTRES = {
	{
		id = "gros_sable", nom = "Gros-Sable", jetons = 40, achatJetons = 1500,
		exclusif = { id = "tempete_de_sable", nom = "Tempête de Sable", rang = "Mythique", taux = 0.005 },
		couronne = { id = "couronne_de_sable", nom = "Couronne de Sable", tauxActif = 0.001, tauxMVP = 0.005 },
	},
	{
		id = "medusac", nom = "Médusac", jetons = 60, achatJetons = 2000,
		exclusif = { id = "hado_gant_abyssal", nom = "Hado-Gant Abyssal", rang = "Mythique", taux = 0.005 },
		couronne = { id = "diademe_meduse", nom = "Diadème Méduse", tauxActif = 0.001, tauxMVP = 0.005 },
	},
	{
		id = "punchiball", nom = "Punchiball", jetons = 80, achatJetons = 2500,
		exclusif = { id = "black_flache_rythmique", nom = "Black Flache Rythmique", rang = "Céleste", taux = 0.003 },
		couronne = { id = "couronne_metronome", nom = "Couronne Métronome", tauxActif = 0.001, tauxMVP = 0.005 },
	},
	{
		id = "oni_tatami", nom = "Oni-Tatami", jetons = 120, achatJetons = 3000,
		exclusif = { id = "masque_brise", nom = "Masque Brisé", rang = "Céleste", taux = 0.003 },
		couronne = { id = "cornes_d_oni", nom = "Cornes d'Oni", tauxActif = 0.001, tauxMVP = 0.005 },
	},
	{
		id = "sacraken", nom = "Sacraken", jetons = 160, achatJetons = 3000,
		exclusif = { id = "encre_abyssale", nom = "Encre Abyssale", rang = "Céleste", taux = 0.003 },
		couronne = { id = "couronne_d_encre", nom = "Couronne d'Encre", tauxActif = 0.001, tauxMVP = 0.005 },
	},
	{
		id = "titan_tonnerre", nom = "Titan-Tonnerre", jetons = 220, achatJetons = 4000,
		exclusif = { id = "chirp_dori_titan", nom = "Chirp-Dori Titan", rang = "Céleste", taux = 0.002 },
		couronne = { id = "aureole_electrique", nom = "Auréole Électrique", tauxActif = 0.0005, tauxMVP = 0.0025 },
	},
	{
		id = "nebulosac", nom = "Nébulosac", jetons = 300, achatJetons = nil, -- non achetable
		exclusif = { id = "trou_noir", nom = "Trou Noir", rang = "Divin", taux = 0.0005 },
		couronne = { id = "couronne_nebuleuse", nom = "Couronne Nébuleuse", tauxActif = 0.0005, tauxMVP = 0.0025 },
	},
	{
		id = "reine_selenite", nom = "Reine Sélénite", jetons = 400, achatJetons = nil, -- non achetable
		fragmentLunaireJour = 1, -- +1 Fragment Lunaire/jour (système existant, hors de ce module)
		exclusif = { id = "eclat_selenite", nom = "Éclat Sélénite", rang = "Divin", taux = 0.0005 },
		-- stock mondial de 750 : 4 % / 8 % TANT QU'IL RESTE du stock (compteur tenu par le serveur, pas ici)
		couronne = { id = "couronne_selenite", nom = "Couronne Sélénite", tauxActif = 0.04, tauxMVP = 0.08, stockMondial = 750 },
	},
}

return M
