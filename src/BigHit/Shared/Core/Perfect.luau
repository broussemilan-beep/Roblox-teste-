--!nonstrict
-- Perfect : jauge déterministe de la charge, écart au centre de la cible, qualité,
-- niveau de charge (1..4) et JUGEMENT SERVEUR du relâché (AXE 05 §4.6 et §7.1).
-- Module PUR : aucune globale Roblox. L'heure est toujours un paramètre, en secondes.
-- Aucune fonction ne modifie ses arguments : chaque résultat est une nouvelle table.
local M = {}

-- Réglages par défaut. Un cfg partiel peut surcharger n'importe quelle clé.
M.DEFAUTS = {
	dureeMonteeS = 1.2, -- l'aiguille monte de 0 à 100 % en 1,2 s, puis redescend (AXE 01 §3.2)
	fenetreCritiqueS = 0.012, -- CRITIQUE ±12 ms (AXE 05 §7.1)
	fenetrePerfectS = 0.045, -- PERFECT ±45 ms
	fenetreBienS = 0.120, -- BIEN ±120 ms
	bonusFenetreS = 0, -- bonus des coups équipés (utilisé par juger)
	bonusFenetreMaxS = 0.030, -- plafond du bonus [P]
	seuilsNiveau = { 0.25, 0.50, 0.70 }, -- 0-24 % N1, 25-49 % N2, 50-69 % N3, 70 %+ N4
	avanceMaxS = 0.05, -- tClient peut précéder tDebutCharge d'au plus 50 ms
	toleranceBaseS = 0.12, -- tolérance = min(0,60, ping + 0,12)
	toleranceMaxS = 0.60,
	retenueMaxS = 0.30, -- repli : tRecu - min(ping/2, 0,30)
	margeBorneS = 0.010, -- « collé à la borne » : à moins de 10 ms de la tolérance
	plafondSiRejete = "perfect", -- une heure estimée ne peut jamais donner un CRITIQUE
}

-- Ordre des qualités, du pire au meilleur.
M.RANG = { rate = 0, bien = 1, perfect = 2, critique = 3 }

local function lire(cfg, cle)
	if type(cfg) == "table" and cfg[cle] ~= nil then
		return cfg[cle]
	end
	return M.DEFAUTS[cle]
end

local function fini(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function montee(cfg)
	local m = lire(cfg, "dureeMonteeS")
	if not fini(m) or m <= 0 then
		error("Perfect : dureeMonteeS invalide")
	end
	return m
end

-- Curseur 0..1 en aller-retour : 0 au départ, 1 au sommet (t = m), 0 à t = 2m, etc.
-- Un temps négatif ou invalide donne 0 (la charge n'a pas commencé).
function M.phaseJauge(tDepuisDebutS, cfg)
	local m = montee(cfg)
	if not fini(tDepuisDebutS) or tDepuisDebutS <= 0 then
		return 0
	end
	local r = tDepuisDebutS % (2 * m)
	local p = if r <= m then r / m else (2 * m - r) / m
	if p < 0 then
		return 0
	elseif p > 1 then
		return 1
	end
	return p
end

-- Distance (s) au centre de la cible la plus proche. Les cibles sont les sommets
-- t = m, 3m, 5m... Avant le premier sommet, seule la cible t = m existe.
-- Un temps invalide renvoie math.huge (donc « raté »).
function M.ecart(tDepuisDebutS, cfg)
	local m = montee(cfg)
	if not fini(tDepuisDebutS) then
		return math.huge
	end
	if tDepuisDebutS <= m then
		return m - tDepuisDebutS
	end
	local periode = 2 * m
	local r = (tDepuisDebutS - m) % periode
	return math.min(r, periode - r)
end

-- Qualité selon l'écart. Le bonus (borné dans [0, bonusFenetreMaxS]) élargit
-- PERFECT et BIEN, jamais CRITIQUE. Renvoie "critique" | "perfect" | "bien" | "rate".
function M.qualite(ecartS, bonusFenetreS, cfg)
	if type(ecartS) ~= "number" or ecartS ~= ecartS then
		return "rate"
	end
	local e = math.abs(ecartS)
	if e == math.huge then
		return "rate"
	end
	local b = 0
	if fini(bonusFenetreS) and bonusFenetreS > 0 then
		b = math.min(bonusFenetreS, lire(cfg, "bonusFenetreMaxS"))
	end
	if e <= lire(cfg, "fenetreCritiqueS") then
		return "critique"
	elseif e <= lire(cfg, "fenetrePerfectS") + b then
		return "perfect"
	elseif e <= lire(cfg, "fenetreBienS") + b then
		return "bien"
	end
	return "rate"
end

-- Niveau de charge 1..4, lu sur la position du curseur au relâché.
function M.niveauCharge(dureeChargeS, cfg)
	if not fini(dureeChargeS) or dureeChargeS <= 0 then
		return 1
	end
	local p = M.phaseJauge(dureeChargeS, cfg)
	local seuils = lire(cfg, "seuilsNiveau")
	local niveau = 1
	for i, s in ipairs(seuils) do
		if p >= s then
			niveau = i + 1
		end
	end
	return math.clamp(niveau, 1, 4)
end

-- JUGEMENT SERVEUR du relâché (AXE 05 §7.1).
-- tDebutCharge et tRecu sont des heures SERVEUR ; tClient est l'heure ESTIMÉE par le client.
-- Renvoie { qualite, ecartS, tRetenu, rejete, raison?, tolerance, colleBorne }.
-- Ne lève jamais d'erreur sur des entrées réseau (seul un cfg invalide lève une erreur).
function M.juger(tDebutCharge, tClient, tRecu, ping, cfg)
	if not fini(tDebutCharge) or not fini(tRecu) then
		return {
			qualite = "rate",
			ecartS = math.huge,
			tRetenu = if fini(tRecu) then tRecu elseif fini(tDebutCharge) then tDebutCharge else 0,
			rejete = true,
			raison = "heure_serveur_invalide",
			tolerance = 0,
			colleBorne = false,
		}
	end
	if tRecu < tDebutCharge then
		return {
			qualite = "rate",
			ecartS = math.huge,
			tRetenu = tRecu,
			rejete = true,
			raison = "heure_serveur_incoherente",
			tolerance = 0,
			colleBorne = false,
		}
	end

	-- Ping invalide ou négatif : traité comme 0 (tolérance minimale, aucune retenue).
	local p = if fini(ping) and ping > 0 then ping else 0
	local tolerance = math.min(lire(cfg, "toleranceMaxS"), p + lire(cfg, "toleranceBaseS"))
	local retenue = math.min(p / 2, lire(cfg, "retenueMaxS"))

	local accepte, raison = false, nil
	if not fini(tClient) then
		raison = "tclient_invalide"
	elseif tClient < tDebutCharge - lire(cfg, "avanceMaxS") or tClient > tRecu then
		raison = "hors_plage"
	elseif tRecu - tClient > tolerance then
		raison = "hors_tolerance"
	else
		accepte = true
	end

	local tRetenu
	if accepte then
		tRetenu = tClient
	else
		-- Estimation prudente : jamais avant le début de la charge, jamais après la réception.
		tRetenu = math.max(tDebutCharge, tRecu - retenue)
	end

	local e = M.ecart(tRetenu - tDebutCharge, cfg)
	local q = M.qualite(e, lire(cfg, "bonusFenetreS"), cfg)
	if not accepte then
		-- Une heure estimée a une erreur de ±ping/2 : elle ne peut jamais valoir mieux que le plafond.
		local plafond = lire(cfg, "plafondSiRejete")
		if M.RANG[q] > M.RANG[plafond] then
			q = plafond
		end
	end

	return {
		qualite = q,
		ecartS = e,
		tRetenu = tRetenu,
		rejete = not accepte,
		raison = raison,
		tolerance = tolerance,
		colleBorne = accepte and (tRecu - tClient) >= tolerance - lire(cfg, "margeBorneS"),
	}
end

return M
