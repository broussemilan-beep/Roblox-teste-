--!nonstrict
-- Démo V11 Slash Evolution (R6) :
--   E / clic : COMBO complet sur le mannequin R6 (2 petits slashs puis le gros, animation + VFX synchronisées)
--   F        : le combo sur TON perso (si ton avatar est en R6 : Game Settings > Avatar > R6)
--   G        : uniquement le gros slash autour de toi
--   R        : ralenti x0.25 (pour juger les phases)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Slash = require(ReplicatedStorage:WaitForChild("VFX"):WaitForChild("V11_SlashEvolution"))
local player = Players.LocalPlayer
local slow = false

local label = Instance.new("TextLabel")
label.Size = UDim2.fromOffset(640, 36)
label.Position = UDim2.new(0.5, -320, 0, 20)
label.BackgroundTransparency = 0.4
label.BackgroundColor3 = Color3.new(0, 0, 0)
label.TextColor3 = Color3.new(1, 0.7, 0.4)
label.TextScaled = true
label.Text = "E : combo mannequin · F : combo perso · G : gros slash · R : ralenti"
local gui = Instance.new("ScreenGui")
gui.ResetOnSpawn = false
label.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")

-- mannequin R6 local (le client anime ses propres modèles sans souci de réseau)
local dummy = Slash.BuildR6Dummy(CFrame.new(0, 3, -14) * CFrame.Angles(0, math.rad(180), 0), workspace)

local function combo(model)
	Slash.PlayCombo(model, { speed = if slow then 0.25 else 1 })
end

local function play()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return
	end
	Slash.Play(hrp, {
		speed = if slow then 0.25 else 1,
		onPhase = function(phase)
			label.Text = phase .. (if slow then "  (ralenti)" else "")
		end,
	})
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.E or input.UserInputType == Enum.UserInputType.MouseButton1 then
		combo(dummy)
	elseif input.KeyCode == Enum.KeyCode.F and player.Character then
		combo(player.Character)
	elseif input.KeyCode == Enum.KeyCode.G then
		play()
	elseif input.KeyCode == Enum.KeyCode.R then
		slow = not slow
		label.Text = if slow then "Ralenti x0.25 activé" else "Vitesse normale"
	end
end)
