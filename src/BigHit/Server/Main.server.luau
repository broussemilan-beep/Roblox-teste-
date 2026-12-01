--!nonstrict
-- Collage Roblox (NON testé) : branche la couche Serveur pure sur le moteur.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local RunService = game:GetService("RunService")

-- Localisation de Shared (selon le mappage Rojo)
local function trouverShared()
	local parent = script.Parent and script.Parent.Parent
	local s = parent and parent:FindFirstChild("Shared")
	if s then
		return s
	end
	return ReplicatedStorage:WaitForChild("BigHit"):WaitForChild("Shared")
end

local Shared = trouverShared()
local Core = Shared:WaitForChild("Core")
local Serveur = require(Core:WaitForChild("Serveur"))

-- Données de jeu : chaque ModuleScript de Shared/Data devient contenu[Nom]
local contenu = {}
local dossierData = Shared:FindFirstChild("Data")
if dossierData then
	for _, m in ipairs(dossierData:GetChildren()) do
		if m:IsA("ModuleScript") then
			local ok, donnees = pcall(require, m)
			if ok then
				contenu[m.Name] = donnees
			end
		end
	end
end

-- Remotes
local reseau = ReplicatedStorage:FindFirstChild("Reseau")
if not reseau then
	reseau = Instance.new("Folder")
	reseau.Name = "Reseau"
	reseau.Parent = ReplicatedStorage
end

local function remote(nom)
	local r = reseau:FindFirstChild(nom)
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = nom
		r.Parent = reseau
	end
	return r
end

local reponseRemote = remote("Reponse")
local lancerResultat = remote("Lancer_Resultat")

-- Plateforme réelle
local alea = Random.new()
local politiques = {}
local configFlags = {} -- à alimenter par la relecture périodique des interrupteurs
local store = DataStoreService:GetDataStore("BigHit_Profils_v1")
if RunService:IsStudio() then
	-- Studio sans « accès aux services API » : pas de sauvegarde, profil neuf à chaque partie (mode test) au lieu d'expulser le joueur
	local okAcces = pcall(function()
		return store:GetAsync("__test")
	end)
	if not okAcces then
		store = nil
		warn("[BigHit] Studio sans accès API : mode test, aucune sauvegarde")
	end
end

local plateforme = {
	now = function()
		return workspace:GetServerTimeNow()
	end,
	ping = function(joueur)
		return joueur:GetNetworkPing()
	end,
	rng = function()
		return alea:NextNumber()
	end,
	store = store,
	policy = function(joueur)
		return politiques[joueur.UserId]
	end,
	flags = function()
		return configFlags
	end,
	contenu = contenu,
	jobId = game.JobId,
	journal = function(evt)
		if evt.code == "erreur_interne" or evt.code == "suspicion" or evt.code == "sauvegarde_echouee" then
			warn("[BigHit] " .. tostring(evt.code) .. " uid=" .. tostring(evt.uid) .. " " .. tostring(evt.erreur or ""))
		end
	end,
}

local serveur = Serveur.nouveau(plateforme)

for nom in pairs(Serveur.REMOTES) do
	local r = remote(nom)
	r.OnServerEvent:Connect(function(joueur, charge)
		local ok, reponse = pcall(function()
			return serveur:traiter(joueur, nom, charge)
		end)
		if not ok or type(reponse) ~= "table" then
			warn("[BigHit] gestionnaire " .. nom .. " : " .. tostring(reponse))
			return
		end
		reponseRemote:FireClient(joueur, nom, {
			ok = reponse.ok,
			code = reponse.code,
			donnees = reponse.ok and reponse.donnees or nil,
		})
		if nom == "Relache" and reponse.ok and reponse.donnees then
			lancerResultat:FireAllClients({
				userId = joueur.UserId,
				tRelache = reponse.donnees.tRelache,
				resultat = reponse.donnees.resultat,
			})
		end
	end)
end

local function arrivee(joueur)
	local okP, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(joueur)
	end)
	politiques[joueur.UserId] = okP and info or nil
	local reponse = serveur:joueurArrive(joueur)
	if not reponse.ok and reponse.code ~= "deja_charge" then
		joueur:Kick("Profil indisponible, réessaie dans un instant.")
	end
end

local function depart(joueur)
	serveur:joueurPart(joueur)
	politiques[joueur.UserId] = nil
end

Players.PlayerAdded:Connect(arrivee)
Players.PlayerRemoving:Connect(depart)
for _, joueur in ipairs(Players:GetPlayers()) do
	task.spawn(arrivee, joueur)
end

MarketplaceService.ProcessReceipt = function(recu)
	local ok, decision = pcall(function()
		return serveur:traiterRecu(recu)
	end)
	if ok and decision == "PurchaseGranted" then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- Sauvegarde périodique (la dérive de task.wait est sans importance ici)
task.spawn(function()
	while true do
		task.wait(60)
		serveur:sauvegarderTous()
	end
end)

game:BindToClose(function()
	for _, joueur in ipairs(Players:GetPlayers()) do
		serveur:joueurPart(joueur)
	end
end)
