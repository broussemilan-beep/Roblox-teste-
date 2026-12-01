--!nonstrict
-- PROTOTYPE JOUABLE (non testé dans Studio) : interface minimale branchée sur les vraies remotes du serveur.
-- Frapper le sac (bouton FRAPPER ou touche F) = Force ; maintenir TIRER (ou Espace) puis relâcher au sommet de la jauge = lancer + Perfect.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local joueur = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("BigHit"):WaitForChild("Shared")
local Core = Shared:WaitForChild("Core")
local Perfect = require(Core:WaitForChild("Perfect"))
local Lancer = require(Core:WaitForChild("Lancer"))
local Nombres = require(Core:WaitForChild("Nombres"))
local reseau = ReplicatedStorage:WaitForChild("Reseau")
local rFrappes = reseau:WaitForChild("Frappes")
local rDebut = reseau:WaitForChild("DebutCharge")
local rRelache = reseau:WaitForChild("Relache")
local rReponse = reseau:WaitForChild("Reponse")

local function fmt(n)
	local ok, s = pcall(Nombres.formater, n)
	return ok and s or tostring(math.floor(n or 0))
end

----------------------------------------------------------------- interface
local gui = Instance.new("ScreenGui")
gui.Name = "BigHit"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = joueur:WaitForChild("PlayerGui")

local function creer(classe, props, parent)
	local o = Instance.new(classe)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end

local function arrondi(o, r)
	creer("UICorner", { CornerRadius = UDim.new(0, r) }, o)
end

local function contour(o, ep, col)
	creer("UIStroke", { Thickness = ep, Color = col or Color3.fromRGB(20, 20, 30), ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end

local function pastille(pos, texte)
	local f = creer("Frame", { Size = UDim2.fromOffset(190, 44), Position = pos, BackgroundColor3 = Color3.fromRGB(40, 30, 24) }, gui)
	arrondi(f, 14)
	contour(f, 3, Color3.fromRGB(255, 200, 80))
	local t = creer("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = texte, TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.FredokaOne, TextSize = 24 }, f)
	contour(t, 2)
	return t
end

local texteForce = pastille(UDim2.new(0, 12, 0, 12), "FORCE 0")
local textePieces = pastille(UDim2.new(1, -202, 0, 12), "PIÈCES 0")

local texteAide = creer("TextLabel", {
	Size = UDim2.fromOffset(520, 36), Position = UDim2.new(0.5, -260, 0, 14), BackgroundTransparency = 1,
	Text = "Frappe le sac pour gagner de la Force, puis TIRE !", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.FredokaOne, TextSize = 22,
}, gui)
contour(texteAide, 2)

local function gros(nom, pos, taille, col)
	local b = creer("TextButton", {
		Name = nom, Text = nom, Size = taille, Position = pos, BackgroundColor3 = col, TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.FredokaOne, TextSize = 30, AutoButtonColor = true,
	}, gui)
	arrondi(b, 28)
	contour(b, 4)
	return b
end

local boutonTirer = gros("TIRER", UDim2.new(0.5, -90, 1, -140), UDim2.fromOffset(180, 100), Color3.fromRGB(230, 70, 50))
local boutonFrapper = gros("FRAPPER", UDim2.new(0, 24, 1, -140), UDim2.fromOffset(170, 100), Color3.fromRGB(60, 140, 230))

-- jauge de charge
local jauge = creer("Frame", { Size = UDim2.fromOffset(420, 30), Position = UDim2.new(0.5, -210, 1, -190), BackgroundColor3 = Color3.fromRGB(30, 30, 40), Visible = false }, gui)
arrondi(jauge, 15)
contour(jauge, 3)
local fenetre = creer("Frame", { Size = UDim2.new(0.08, 0, 1, 0), Position = UDim2.new(0.92, 0, 0, 0), BackgroundColor3 = Color3.fromRGB(80, 220, 110), BorderSizePixel = 0 }, jauge)
arrondi(fenetre, 15)
local remplissage = creer("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(255, 190, 60), BorderSizePixel = 0 }, jauge)
arrondi(remplissage, 15)

-- annonce centrale
local annonce = creer("TextLabel", {
	Size = UDim2.fromOffset(700, 90), Position = UDim2.new(0.5, -350, 0.28, 0), BackgroundTransparency = 1, Text = "",
	TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.FredokaOne, TextSize = 64, TextTransparency = 1,
}, gui)
local contourAnnonce = creer("UIStroke", { Thickness = 5, Color = Color3.fromRGB(20, 20, 30), Transparency = 1 }, annonce)
local sousAnnonce = creer("TextLabel", {
	Size = UDim2.fromOffset(700, 40), Position = UDim2.new(0.5, -350, 0.28, 90), BackgroundTransparency = 1, Text = "",
	TextColor3 = Color3.fromRGB(255, 230, 140), Font = Enum.Font.FredokaOne, TextSize = 30, TextTransparency = 1,
}, gui)
contour(sousAnnonce, 3)

local COULEURS = {
	critique = Color3.fromRGB(255, 90, 220), perfect = Color3.fromRGB(255, 220, 60),
	bien = Color3.fromRGB(120, 230, 140), rate = Color3.fromRGB(200, 200, 210),
}
local NOMS = { critique = "CRITIQUE !!", perfect = "PERFECT !", bien = "BIEN", rate = "RATÉ" }

local function annoncer(texte, couleur, sous)
	annonce.Text = texte
	annonce.TextColor3 = couleur
	annonce.TextTransparency = 0
	contourAnnonce.Transparency = 0
	annonce.Rotation = -4
	annonce.TextSize = 40
	TweenService:Create(annonce, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { TextSize = 70, Rotation = 0 }):Play()
	sousAnnonce.Text = sous or ""
	sousAnnonce.TextTransparency = 0
	task.delay(2.2, function()
		TweenService:Create(annonce, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
		TweenService:Create(contourAnnonce, TweenInfo.new(0.5), { Transparency = 1 }):Play()
		TweenService:Create(sousAnnonce, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
	end)
end

----------------------------------------------------------------- frappes (entraînement)
local force, pieces = 0, 0
local enAttente = 0
local function frapper()
	enAttente += 1
	local sac = workspace:FindFirstChild("SacEntrainement")
	if sac and sac:IsA("BasePart") then
		sac.Size = Vector3.new(5.6, 8.4, 5.6)
		TweenService:Create(sac, TweenInfo.new(0.12), { Size = Vector3.new(5, 8, 5) }):Play()
	end
	boutonFrapper.Size = UDim2.fromOffset(160, 92)
	TweenService:Create(boutonFrapper, TweenInfo.new(0.1), { Size = UDim2.fromOffset(170, 100) }):Play()
end
boutonFrapper.MouseButton1Click:Connect(frapper)
task.spawn(function()
	while true do
		task.wait(0.5)
		if enAttente > 0 then
			local n = math.min(enAttente, 20)
			enAttente -= n
			rFrappes:FireServer({ n = n })
		end
	end
end)

----------------------------------------------------------------- charge et lancer
local t0 = nil -- heure serveur du début de charge
local charge = false
local enVol = false

local function debutCharge()
	if charge or enVol then
		return
	end
	charge = true
	t0 = workspace:GetServerTimeNow()
	jauge.Visible = true
	rDebut:FireServer({})
end

local function relache()
	if not charge then
		return
	end
	charge = false
	jauge.Visible = false
	rRelache:FireServer({ tClient = workspace:GetServerTimeNow() })
end

boutonTirer.MouseButton1Down:Connect(debutCharge)
boutonTirer.MouseButton1Up:Connect(relache)
UserInputService.InputBegan:Connect(function(input, pris)
	if pris then
		return
	end
	if input.KeyCode == Enum.KeyCode.Space then
		debutCharge()
	elseif input.KeyCode == Enum.KeyCode.F then
		frapper()
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.Space then
		relache()
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		relache() -- relâché hors du bouton : on tire quand même (jamais de charge bloquée)
	end
end)

RunService.RenderStepped:Connect(function()
	if charge and t0 then
		local p = Perfect.phaseJauge(workspace:GetServerTimeNow() - t0)
		remplissage.Size = UDim2.fromScale(p, 1)
		fenetre.BackgroundColor3 = (p > 0.9) and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(80, 220, 110)
	end
end)

local function voler(r)
	enVol = true
	local depart = Vector3.new(0, 6, -8)
	local sac = creer("Part", {
		Name = "SacLance", Shape = Enum.PartType.Ball, Size = Vector3.new(7, 7, 7), Anchored = true, CanCollide = false,
		Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(240, 90, 50), Position = depart,
	}, workspace)
	local cam = workspace.CurrentCamera
	local duree = Lancer.dureeVol(r)
	local debut = os.clock()
	cam.CameraType = Enum.CameraType.Scriptable
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - debut
		local d, h = Lancer.trajectoire(r, t)
		local pos = depart + Vector3.new(0, h, -d)
		sac.Position = pos
		sac.CFrame = CFrame.new(pos) * CFrame.Angles(t * 6, 0, 0)
		local cible = pos + Vector3.new(0, 14, 46)
		cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cible, pos), 0.12)
		if t >= duree then
			conn:Disconnect()
			task.delay(0.8, function()
				sac:Destroy()
				cam.CameraType = Enum.CameraType.Custom
				enVol = false
			end)
		end
	end)
end

rReponse.OnClientEvent:Connect(function(nom, rep)
	if nom == "Frappes" then
		if rep.ok and rep.donnees then
			force = rep.donnees.force or force
			texteForce.Text = "FORCE " .. fmt(force)
		end
	elseif nom == "DebutCharge" then
		if rep.ok and rep.donnees and rep.donnees.tDebutCharge then
			t0 = rep.donnees.tDebutCharge -- on s'aligne sur l'heure serveur, celle du jugement
		elseif not rep.ok then
			charge = false
			jauge.Visible = false
		end
	elseif nom == "Relache" then
		if rep.ok and rep.donnees then
			local d = rep.donnees
			local r = d.resultat or {}
			pieces += d.pieces or 0
			textePieces.Text = "PIÈCES " .. fmt(pieces)
			local q = d.qualite or "rate"
			annoncer(NOMS[q] or q, COULEURS[q] or Color3.new(1, 1, 1), "x" .. string.format("%.2f", r.avancement or 0) .. "   +" .. fmt(d.pieces or 0) .. " pièces" .. (r.noyau and "   + NOYAU !" or ""))
			voler(r)
		else
			annoncer("PAS ENCORE", Color3.fromRGB(200, 200, 210), tostring(rep.code))
		end
	end
end)
