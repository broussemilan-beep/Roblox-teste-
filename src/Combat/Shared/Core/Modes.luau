--!nonstrict
-- Les MODES de jeu : UN SEUL système de combat, trois configurations (Milan, 27/11/2026 : « un système unique qui marche dans les 3 modes »).
-- Tout ce qui diffère d'un mode à l'autre est ici, en données. Le moteur (Sim.luau) ne contient aucun « si 1v1 / si 2v2 / si battle royale ».
--   teams / perTeam : nombre d'équipes et de joueurs par équipe (teams = 0 : chacun pour soi, une équipe par joueur)
--   rounds          : manches du match (on gagne à la majorité : 3 -> 2) ; roundTime : durée d'une manche en secondes (0 = pas de chrono)
--   arena           : demi-côté de l'arène en studs ; spawnRadius : distance de départ au centre, en fraction de la demi-arène
--   dmKey           : nom du multiplicateur d'équilibrage du mode dans Balance (en plus de dm1, valable partout)
--   secondAttackerMul : multiplicateur des dégâts d'un attaquant qui ne fait PAS partie du combo en cours (empilement)
--   ult             : "behind" = un ultime par manche, un second seulement si on est mené ; "gauge" = chaque fois que la jauge est pleine
--   respawn / spawnProtect : mode arène : secondes avant le retour après un K.O., secondes de protection au retour ; continuous : la partie ne finit jamais
--   events          : événements programmés (le Roi : toutes les 10, 15 ou 20 minutes au hasard, durée, dégâts du porteur, pièces)
--   zone            : zone qui rétrécit (battle royale) : startT (début), shrinkT (durée), rMin (fraction finale), dps (PV par seconde dehors)
local Modes = {
	["1v1"] = { teams = 2, perTeam = 1, rounds = 3, roundTime = 99, arena = 58, spawnRadius = 14 / 58, dmKey = nil, secondAttackerMul = 0.7, ult = "behind" },
	["2v2"] = { teams = 2, perTeam = 2, rounds = 3, roundTime = 99, arena = 58, spawnRadius = 14 / 58, dmKey = "dm2", secondAttackerMul = 0.7, ult = "behind" },
	-- Battle royale : une seule manche, pas de chrono (la zone décide), grande arène, ultime à chaque jauge pleine.
	["ffa"] = { teams = 0, perTeam = 1, rounds = 1, roundTime = 0, arena = 120, spawnRadius = 0.7, dmKey = "dmFFA", secondAttackerMul = 0.5, ult = "gauge",
		zone = { startT = 45, shrinkT = 100, rMin = 0.12, dps = 4 } },
	-- ARÈNE OUVERTE (comme TSB et JJS) : une carte, tout le monde se bat, on revient après un K.O. ; un événement « Le Roi » de temps en temps.
	["arene"] = { teams = 0, perTeam = 1, rounds = 0, roundTime = 0, arena = 80, spawnRadius = 0.7, dmKey = "dmFFA", secondAttackerMul = 0.5, ult = "gauge",
		respawn = 3, spawnProtect = 2.5, continuous = true, maxPlayers = 12,
		-- pièces (Milan, 27/11) : 100 au Roi ; une victoire = 1 pièce, plus selon la série (base + par série, plafond) : à régler avec le prix des skins et émotes
		coins = { kill = { base = 1, perStreak = 0.5, cap = 5 } },
		events = { king = { everyS = { 600, 900, 1200 }, duration = 120, damageMul = 1.5, coins = 100 } } },
}
return Modes
