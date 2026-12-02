--!nonstrict
-- Démo V11 Slash Evolution : appuie sur E (ou clic gauche) pour lancer le slash autour de ton perso.
-- Touche R : ralenti x0.25 (pour juger les 5 phases).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Slash = require(ReplicatedStorage:WaitForChild("VFX"):WaitForChild("V11_SlashEvolution"))
local player = Players.LocalPlayer
local slow = false

local label = Instance.new("TextLabel")
label.Size = UDim2.fromOffset(360, 40)
label.Position = UDim2.new(0.5, -180, 0, 20)
label.BackgroundTransparency = 0.4
label.BackgroundColor3 = Color3.new(0, 0, 0)
label.TextColor3 = Color3.new(1, 0.7, 0.4)
label.TextScaled = true
label.Text = "E / clic : slash   ·   R : ralenti"
local gui = Instance.new("ScreenGui")
gui.ResetOnSpawn = false
label.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")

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
		play()
	elseif input.KeyCode == Enum.KeyCode.R then
		slow = not slow
		label.Text = if slow then "Ralenti x0.25 activé" else "Vitesse normale"
	end
end)
