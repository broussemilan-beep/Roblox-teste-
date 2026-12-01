--!nonstrict
-- PROTOTYPE (non testé dans Studio) : une piste de 3 300 studs, un sac d'entraînement, des repères de distance et une lumière chaude.
-- Remplacé plus tard par les pistes Blender (jeu_simple/modeles/Pistes.fbx).
local Lighting = game:GetService("Lighting")

local dossier = Instance.new("Folder")
dossier.Name = "MondeProto"
dossier.Parent = workspace

local function bloc(nom, taille, pos, couleur, matiere)
	local p = Instance.new("Part")
	p.Name = nom
	p.Size = taille
	p.Position = pos
	p.Anchored = true
	p.CanCollide = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Color = couleur
	p.Material = matiere or Enum.Material.SmoothPlastic
	p.Parent = dossier
	return p
end

local LONGUEUR, LARGEUR, TRANCHE = 3300, 56, 30
-- sol en damier long (tranches alternées)
for i = 0, math.floor(LONGUEUR / TRANCHE) - 1 do
	local c = (i % 2 == 0) and Color3.fromRGB(216, 179, 122) or Color3.fromRGB(150, 100, 60)
	bloc("Sol" .. i, Vector3.new(LARGEUR, 2, TRANCHE), Vector3.new(0, -1, -(i * TRANCHE + TRANCHE / 2) + 30), c, Enum.Material.Slate)
end
bloc("SolArriere", Vector3.new(LARGEUR, 2, 60), Vector3.new(0, -1, 60), Color3.fromRGB(150, 100, 60), Enum.Material.Slate)
-- murs en strates (3 bandes), de chaque côté
for _, cote in ipairs({ -1, 1 }) do
	local x = cote * (LARGEUR / 2 + 6)
	bloc("MurBas", Vector3.new(12, 10, LONGUEUR + 120), Vector3.new(x, 4, -LONGUEUR / 2 + 30), Color3.fromRGB(110, 70, 42), Enum.Material.Slate)
	bloc("MurMilieu", Vector3.new(11, 8, LONGUEUR + 120), Vector3.new(x, 13, -LONGUEUR / 2 + 30), Color3.fromRGB(196, 150, 100), Enum.Material.Slate)
	bloc("MurHaut", Vector3.new(10, 6, LONGUEUR + 120), Vector3.new(x, 20, -LONGUEUR / 2 + 30), Color3.fromRGB(140, 96, 60), Enum.Material.Slate)
end
-- repères de distance tous les 200 studs
for k = 1, math.floor(LONGUEUR / 200) do
	local z = -k * 200
	local bande = bloc("Repere" .. k, Vector3.new(LARGEUR, 0.2, 2), Vector3.new(0, 0.1, z), Color3.fromRGB(255, 70, 50), Enum.Material.Neon)
	bande.CanCollide = false
	local ancre = bloc("Panneau" .. k, Vector3.new(1, 1, 1), Vector3.new(0, 18, z), Color3.new(1, 1, 1))
	ancre.Transparency = 1
	ancre.CanCollide = false
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(160, 60)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 600
	bb.Parent = ancre
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Text = tostring(k * 200)
	t.TextColor3 = Color3.new(1, 1, 1)
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.Parent = bb
	local s = Instance.new("UIStroke")
	s.Thickness = 3
	s.Parent = t
end
-- le sac d'entraînement devant le joueur
local sac = bloc("SacEntrainement", Vector3.new(5, 8, 5), Vector3.new(0, 4, -8), Color3.fromRGB(190, 60, 50), Enum.Material.Fabric)
sac.CanCollide = false
-- point d'apparition
local spawn = Instance.new("SpawnLocation")
spawn.Size = Vector3.new(8, 1, 8)
spawn.Position = Vector3.new(0, 0.5, 6)
spawn.Anchored = true
spawn.Neutral = true
spawn.Transparency = 1
spawn.Parent = dossier
-- lumière : soleil bas et chaud, halo, brume légère
Lighting.ClockTime = 16.5
Lighting.Brightness = 3
Lighting.Ambient = Color3.fromRGB(120, 100, 90)
Lighting.OutdoorAmbient = Color3.fromRGB(150, 130, 120)
local atmo = Instance.new("Atmosphere")
atmo.Density = 0.28
atmo.Color = Color3.fromRGB(255, 190, 140)
atmo.Haze = 1.2
atmo.Parent = Lighting
local bloom = Instance.new("BloomEffect")
bloom.Intensity = 0.5
bloom.Size = 30
bloom.Threshold = 1.4
bloom.Parent = Lighting
