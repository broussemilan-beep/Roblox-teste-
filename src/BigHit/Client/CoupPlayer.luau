--!nonstrict
-- BIG HIT (CLIENT) : joue N'IMPORTE QUEL coup spécial à partir de ses données (Shared/Data/Coups.luau) et de sa chronologie (Core/CoupTimeline).
-- La PC de Milan ne fournit que les ASSETS : AnimIds (id d'animation publiés) et Effets (émetteurs du pack, générés par gen_effets.py).
-- ⚠ Écrit et compilé ici, JAMAIS joué dans Studio. La logique de temps est testée dans tests/bighit/timeline_spec.luau ; le reste est du collage Roblox.
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")
local CoupTimeline = require(script.Parent.Parent.Shared.Core.CoupTimeline)
local Coups = require(script.Parent.Parent.Shared.Data.Coups)          -- liste de coups, indexée aussi par id (voir CoupPlayer.find)
local Effets = require(script.Parent:WaitForChild("Effets"))            -- généré : python3 gen_effets.py effets.json $(python3 liste_fx.py) > Effets.luau
local AnimIds = require(script.Parent:WaitForChild("AnimIds"))          -- { [coupId] = { charge = "rbxassetid://..", coup = "rbxassetid://.." } } : rempli par la PC après publication

local CoupPlayer = {}
local byId
function CoupPlayer.find(id)
	if not byId then byId = {} for _, c in ipairs(Coups) do if c.id then byId[c.id] = c end end end
	return byId[id]
end

local function hex(c): Color3?
	if not c then return nil end
	local r, g, b = string.match(c, "^#?(%x%x)(%x%x)(%x%x)$")
	if not r then return nil end
	return Color3.fromRGB(tonumber(r, 16), tonumber(g, 16), tonumber(b, 16))
end
local function recolorer(seq: ColorSequence, teinte: Color3?): ColorSequence
	if not teinte then return seq end
	local pts = {}
	for _, k in seq.Keypoints do
		local c = k.Value
		table.insert(pts, ColorSequenceKeypoint.new(k.Time, Color3.new(math.min(1, c.R * 2 * teinte.R), math.min(1, c.G * 2 * teinte.G), math.min(1, c.B * 2 * teinte.B))))
	end
	return ColorSequence.new(pts)
end

-- Ancres : poing / paume = os du bras droit, sac = le sac visé, sol = sous le sac, ciel = 30 studs au-dessus, monde = devant le joueur, corps = torse.
local function anchorPosition(ctx, anchor: string?): Vector3
	local root = ctx.root
	if anchor == "sac" then return ctx.bag.Position end
	if anchor == "sol" then return ctx.bag.Position - Vector3.new(0, ctx.bag.Size.Y / 2, 0) end
	if anchor == "ciel" then return ctx.bag.Position + Vector3.new(0, 30, 0) end
	if anchor == "monde" then return root.Position + root.CFrame.LookVector * 12 end
	if anchor == "corps" then return root.Position end
	local arm = ctx.character:FindFirstChild("Right Arm")
	return arm and (arm.CFrame * CFrame.new(0, -1, 0)).Position or root.Position
end

local function emitAt(def, position: Vector3, axis: Vector3?, tint: Color3?, count: number, loop: boolean?)
	local ancre = Instance.new("Part")
	ancre.Anchored = true; ancre.CanCollide = false; ancre.CanQuery = false; ancre.CanTouch = false; ancre.Transparency = 1; ancre.Size = Vector3.new(0.2, 0.2, 0.2)
	ancre.CFrame = axis and CFrame.lookAt(position, position + axis) or CFrame.new(position)
	ancre.Parent = workspace
	local att = Instance.new("Attachment"); att.Parent = ancre
	local emitters = {}
	for _, d in def do
		local e = Instance.new("ParticleEmitter")
		for cle, v in d do
			if cle ~= "classe" and cle ~= "EmitCount" then
				pcall(function() e[cle] = (cle == "Color") and recolorer(v, tint) or v end)
			end
		end
		e.Parent = att
		if loop then e.Enabled = true else e.Enabled = false; e:Emit(count) end
		table.insert(emitters, e)
	end
	if not loop then Debris:AddItem(ancre, 3) end
	return ancre, emitters
end

-- ctx = { character, root, bag, humanoid, camera } ; role = "local" | "observer" ; renvoie un objet avec :Stop()
function CoupPlayer.play(coupId: string, ctx, role: string?)
	local coup = CoupPlayer.find(coupId)
	if not coup then warn("[CoupPlayer] coup inconnu : " .. tostring(coupId)) return nil end
	role = role or "local"
	local events = CoupTimeline.build(coup, role)
	local loops, cancelled = {}, false
	local ids = AnimIds[coupId]
	local track
	if ids and ids.coup and ids.coup ~= "rbxassetid://0" then
		local animator = ctx.humanoid:FindFirstChildOfClass("Animator") or ctx.humanoid
		local a = Instance.new("Animation"); a.AnimationId = ids.coup
		track = animator:LoadAnimation(a); track:Play()
	end
	local axis = (ctx.bag.Position - ctx.root.Position) * Vector3.new(1, 0, 1)
	axis = axis.Magnitude > 0 and axis.Unit or ctx.root.CFrame.LookVector
	local t0 = os.clock()
	task.spawn(function()
		for _, e in ipairs(events) do
			local wait = e.t - (os.clock() - t0)
			if wait > 0 then task.wait(wait) end
			if cancelled then break end
			if e.kind == "fx_burst" then
				local def = Effets[e.fx]
				if def then emitAt(def, anchorPosition(ctx, e.anchor), axis, hex(e.color), e.count) end
			elseif e.kind == "fx_start" then
				local def = Effets[e.fx]
				if def then loops[e.fx .. "@" .. tostring(e.anchor)] = (emitAt(def, anchorPosition(ctx, e.anchor), axis, hex(e.color), e.active, true)) end
			elseif e.kind == "fx_stop" then
				local k = e.fx .. "@" .. tostring(e.anchor)
				if loops[k] then for _, d in loops[k]:GetDescendants() do if d:IsA("ParticleEmitter") then d.Enabled = false end end Debris:AddItem(loops[k], 2) loops[k] = nil end
			elseif e.kind == "shake" then
				local t1 = os.clock()
				task.spawn(function()
					while os.clock() - t1 < e.duration and not cancelled do
						local k = 1 - (os.clock() - t1) / e.duration
						ctx.humanoid.CameraOffset = Vector3.new((math.random() - 0.5) * e.amplitude * k, (math.random() - 0.5) * e.amplitude * k, 0)
						RunService.RenderStepped:Wait()
					end
					ctx.humanoid.CameraOffset = Vector3.zero
				end)
			elseif e.kind == "freeze" then
				if track then track:AdjustSpeed(0) task.delay(e.duration, function() track:AdjustSpeed(1) end) end
			elseif e.kind == "light" then
				local l = Instance.new("PointLight"); l.Color = hex(e.color) or Color3.new(1, 1, 1); l.Range = 20; l.Brightness = 4
				l.Parent = ctx.root; Debris:AddItem(l, e.flash or 0.15)
			end
		end
	end)
	return { Stop = function() cancelled = true for _, a in loops do a:Destroy() end if track then track:Stop() end end }
end

return CoupPlayer
