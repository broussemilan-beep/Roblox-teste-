--!nonstrict
-- Scène de test V11 : sol en dalles sombres (comme les rendus Blender), nuit, Bloom pour le glow.
local Lighting = game:GetService("Lighting")

local floor = Instance.new("Folder")
floor.Name = "SlashStage"
floor.Parent = workspace
local TILE, N = 8, 12
for i = -N, N - 1 do
	for j = -N, N - 1 do
		local p = Instance.new("Part")
		p.Anchored = true
		p.Size = Vector3.new(TILE - 0.15, 1, TILE - 0.15)
		p.Position = Vector3.new(i * TILE + TILE / 2, -0.5, j * TILE + TILE / 2)
		p.Material = Enum.Material.SmoothPlastic
		p.Reflectance = 0.08
		p.Color = if (i + j) % 2 == 0 then Color3.fromRGB(34, 31, 31) else Color3.fromRGB(28, 26, 26)
		p.TopSurface = Enum.SurfaceType.Smooth
		p.Parent = floor
	end
end
local base = Instance.new("Part")
base.Anchored = true
base.Size = Vector3.new(TILE * N * 2, 1, TILE * N * 2)
base.Position = Vector3.new(0, -0.6, 0)
base.Color = Color3.fromRGB(10, 9, 9)
base.Parent = floor

Lighting.ClockTime = 0
Lighting.Brightness = 0.6
Lighting.Ambient = Color3.fromRGB(30, 26, 26)
Lighting.OutdoorAmbient = Color3.fromRGB(35, 30, 30)
Lighting.FogColor = Color3.fromRGB(12, 10, 10)
Lighting.FogStart, Lighting.FogEnd = 60, 220
local bloom = Instance.new("BloomEffect")
bloom.Intensity, bloom.Size, bloom.Threshold = 1.2, 28, 0.85
bloom.Parent = Lighting
local cc = Instance.new("ColorCorrectionEffect")
cc.Contrast, cc.Saturation = 0.15, 0.1
cc.Parent = Lighting
