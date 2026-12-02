--!nonstrict
-- V11 Slash Evolution : contrôleur (ModuleScript « V11_Controller » du pack).
--
--   local Slash = require(ReplicatedStorage.VFX.SlashEvolution)
--   Slash.Play(character.HumanoidRootPart)            -- joue le coup complet (~0.95 s)
--   Slash.Play(cframe, { speed = 1.2, parent = workspace.FX })
--
-- Couches (voir vfx/README.md) :
--   L1 Lame principale  : Beams additifs chaînés le long de l'arc (TX_Slash_Strip)
--   L2 Matière de feu   : faisceau de Beams additifs (TX_Flow_Strip)
--   L3 Fibres           : Beams fins (TX_Decal_Fiber)
--   L4 Soutien sombre   : Beams alpha (LightEmission 0) DEVANT le feu (ZOffset plus grand), sinon l'additif les efface
--   L5 Fumée            : ParticleEmitter flipbook 4x4 OneShot
--   L6 Résidus          : ParticleEmitters (braises 2x2 Random, étincelles)
--   + MeshParts optionnels (Mesh_Main/Flow/Dark) si tu les importes dans le dossier Meshes du pack.
--
-- ⚠ Écrit et vérifié hors Studio (timeline + géométrie testées : tests/vfx). Le « collage » Roblox
--   (Beams, Emit) n'a pas encore été joué dans Studio : à valider visuellement.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(script:WaitForChild("Config"))
local SlashTimeline = require(script:WaitForChild("SlashTimeline"))
local ArcMath = require(script:WaitForChild("ArcMath"))

local Slash = {}
Slash.Config = Config

-- ------------------------------------------------------------ conversions --
local function v3(p): Vector3
	return Vector3.new(p.x or p[1], p.y or p[2], p.z or p[3])
end

local function cframeFrom(m): CFrame
	-- m = { pos = {x,y,z}, rot = {r00..r22} } (déjà en axes Roblox, calculé par build.py)
	local r = m.rot
	return CFrame.new(m.pos[1], m.pos[2], m.pos[3], r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9])
end

local function numberSeq(keys)
	local kp = {}
	for _, k in keys do
		table.insert(kp, NumberSequenceKeypoint.new(k[1], k[2], k[3] or 0))
	end
	return NumberSequence.new(kp)
end

local function colorSeq(keys)
	local kp = {}
	for _, k in keys do
		table.insert(kp, ColorSequenceKeypoint.new(k[1], Color3.new(k[2], k[3], k[4])))
	end
	return ColorSequence.new(kp)
end

-- Applique une table de propriétés « simples » (générée en JSON) à une instance.
local SEQ_PROPS = { Transparency = true, Size = true, Squash = true, WidthScale = true }
local function applyProps(inst: Instance, props)
	for k, v in props do
		if k == "Color" then
			inst.Color = colorSeq(v)
		elseif SEQ_PROPS[k] then
			inst[k] = numberSeq(v)
		elseif k == "Lifetime" or k == "Speed" or k == "Rotation" or k == "RotSpeed" then
			inst[k] = NumberRange.new(v[1], v[2])
		elseif k == "SpreadAngle" or k == "Acceleration" then
			inst[k] = if #v == 2 then Vector2.new(v[1], v[2]) else Vector3.new(v[1], v[2], v[3])
		elseif type(v) == "string" and string.find(v, "^Enum%.") then
			local _, enumName, item = string.match(v, "^(Enum)%.(%w+)%.(%w+)$")
			inst[k] = Enum[enumName][item]
		else
			inst[k] = v
		end
	end
end

local function asset(name: string): string
	return Config.assets[name] or "rbxassetid://0"
end

-- --------------------------------------------------------------- build ----
local function makeAnchor(cf: CFrame, parent: Instance): BasePart
	local p = Instance.new("Part")
	p.Name = Config.name
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.CFrame = cf
	p.Parent = parent
	return p
end

-- Attachment orienté : X (Axis) = tangente du coup, Y = « haut » local de l'arc.
local function attachment(anchor: BasePart, arcCF: CFrame, pos, tangent): Attachment
	local a = Instance.new("Attachment")
	local p = arcCF * v3(pos)
	local t = arcCF:VectorToWorldSpace(v3(tangent))
	local up = arcCF:VectorToWorldSpace(Vector3.yAxis)
	local z = t:Cross(up)
	if z.Magnitude < 1e-4 then
		z = t:Cross(Vector3.xAxis)
	end
	up = z.Unit:Cross(t).Unit
	a.CFrame = CFrame.fromMatrix(p, t.Unit, up)
	a.Parent = anchor
	return a
end

local function buildBeamArc(anchor: BasePart, spec)
	local arcCF = cframeFrom(spec.cf)
	local segs = ArcMath.segments(spec.params, spec.segments or 4)
	local items = {}
	local atts = {}
	for i, seg in segs do
		atts[i] = atts[i] or attachment(anchor, arcCF, seg.p0, seg.t0)
		atts[i + 1] = attachment(anchor, arcCF, seg.p1, seg.t1)
		local b = Instance.new("Beam")
		b.Attachment0, b.Attachment1 = atts[i], atts[i + 1]
		b.CurveSize0, b.CurveSize1 = seg.curve0, seg.curve1
		b.Width0, b.Width1 = seg.w0, seg.w1
		b.Texture = asset(spec.texture)
		b.TextureMode = Enum.TextureMode.Stretch
		b.TextureLength = (spec.params.u_tiles or 1) / #segs
		b.TextureSpeed = spec.textureSpeed or 0
		b.LightEmission = spec.lightEmission or (if spec.mode == "ALPHA" then 0 else 1)
		b.LightInfluence = 0
		b.Brightness = spec.brightness or 1
		b.Color = colorSeq(spec.color or { { 0, 1, 1, 1 }, { 1, 1, 1, 1 } })
		b.FaceCamera = spec.faceCamera ~= false
		b.Segments = spec.beamSegments or 16
		b.ZOffset = spec.zOffset or 0
		b.Transparency = NumberSequence.new(1)
		b.Parent = anchor
		table.insert(items, { beam = b, seg = seg })
	end
	return { layer = spec.layer, items = items, atts = atts, spec = spec, arcCF = arcCF, segs = segs }
end

local function buildMesh(anchor: BasePart, spec, pack: Instance?)
	local template = pack and pack:FindFirstChild("Meshes") and pack.Meshes:FindFirstChild(spec.name)
	if not template or not template:IsA("MeshPart") then
		return nil -- pas importé : les Beams suffisent
	end
	local m = template:Clone()
	m.Anchored, m.CanCollide, m.CanQuery, m.CanTouch, m.CastShadow = true, false, false, false, false
	m.TextureID = asset(spec.texture)
	m.Transparency = 1
	m.Parent = anchor
	return { layer = spec.layer, part = m, spec = spec, size = m.Size }
end

local function buildEmitters(anchor: BasePart, rootSpec)
	local out = {}
	for name, def in Config.emitters do
		local arcCF = cframeFrom(rootSpec.cf)
		local list = {}
		for _, s in def.along or { 0.5 } do
			local pos = ArcMath.pointAt(rootSpec.params, s, def.across or 0.6)
			local a = Instance.new("Attachment")
			a.CFrame = arcCF * CFrame.new(v3(pos))
			a.Parent = anchor
			local e = Instance.new("ParticleEmitter")
			e.Name = name
			e.Enabled = false
			e.Texture = asset(def.texture)
			applyProps(e, def.props)
			e.Parent = a
			table.insert(list, e)
		end
		out[name] = { emitters = list, def = def, fired = {} }
	end
	return out
end

-- Lumières de feu : le feu « éclaire » le sol et le perso (indispensable sans additif)
local function buildLights(anchor: BasePart, rootSpec)
	local L = Config.lights
	local out = {}
	if not L or L.count == 0 then
		return out
	end
	local arcCF = cframeFrom(rootSpec.cf)
	for i = 1, L.count do
		local s = (i - 0.5) / L.count
		local a = Instance.new("Attachment")
		a.CFrame = arcCF * CFrame.new(v3(ArcMath.pointAt(rootSpec.params, s, L.across)))
		a.Parent = anchor
		local pl = Instance.new("PointLight")
		pl.Color = Color3.new(L.color[1], L.color[2], L.color[3])
		pl.Range = L.range
		pl.Brightness = 0
		pl.Shadows = false
		pl.Parent = a
		table.insert(out, { light = pl, s = s })
	end
	return out
end

local function updateLights(lights, st)
	for _, l in lights do
		local head = math.clamp((st.reveal - l.s) * 6, 0, 1)
		l.light.Brightness = Config.lights.brightness * head * st.glow
	end
end

-- -------------------------------------------------------------- update ----
local function updateBeams(arc, st)
	local erode = st.erode
	for _, it in arc.items do
		local keys = ArcMath.revealKeys(it.seg.s0, it.seg.s1, st.reveal, erode, 0.05)
		it.beam.Transparency = numberSeq(keys)
		it.beam.Width0 = it.seg.w0 * st.scale
		it.beam.Width1 = it.seg.w1 * st.scale
		it.beam.Brightness = (arc.spec.brightness or 1) * st.glow
	end
	-- l'arc grandit (pic) : on écarte les attachments du centre
	for i, a in arc.atts do
		local seg = arc.segs[math.min(i, #arc.segs)]
		local p = if i > #arc.segs then seg.p1 else seg.p0
		a.Position = arc.arcCF * (v3(p) * st.scale)
	end
end

local function updateMesh(m, st, t)
	local spec = m.spec
	-- balayage : le mesh tourne de -sweep à 0 pendant le tracé (le « tracé » d'un mesh sans UV animées)
	local sweep = math.rad(spec.sweepDeg or 60) * (1 - st.reveal)
	m.part.CFrame = m.base * CFrame.Angles(0, sweep, 0) * CFrame.new(v3(spec.center) * st.scale)
	m.part.Size = m.size * st.scale
	m.part.Transparency = 1 - (1 - st.erode) * math.min(1, st.reveal * 2) * (spec.opacity or 1)
end

local function fireEmitters(emitters, t)
	for _, em in emitters do
		for i, burst in em.def.bursts do -- { at = s, count = n }
			if not em.fired[i] and t >= burst.at then
				em.fired[i] = true
				for _, e in em.emitters do
					e:Emit(burst.count)
				end
			end
		end
	end
end

-- ------------------------------------------------------------- impact ----
-- Tremblement caméra + flash coloré bref (côté client uniquement). Style battlegrounds : court et sec.
local function impact(opts)
	if not RunService:IsClient() or opts.shake == false then
		return
	end
	local cam = Workspace.CurrentCamera
	local imp = Config.impact
	local cc = Instance.new("ColorCorrectionEffect")
	cc.TintColor = Color3.new(imp.flashTint[1], imp.flashTint[2], imp.flashTint[3])
	cc.Brightness = 0.12
	cc.Contrast = 0.25
	cc.Parent = game:GetService("Lighting")
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local k = (os.clock() - t0) / imp.shakeTime
		if k >= 1 then
			conn:Disconnect()
			cc:Destroy()
			return
		end
		local a = imp.shake * (1 - k) ^ 2
		cam.CFrame = cam.CFrame * CFrame.new(math.noise(k * 30, 1) * a, math.noise(k * 30, 2) * a, 0)
		cc.Brightness = 0.12 * (1 - k)
		cc.TintColor = Color3.new(1, 1, 1):Lerp(cc.TintColor, 1 - k)
	end)
end

-- ----------------------------------------------------------------- API ----
-- target : BasePart (ex. HumanoidRootPart) ou CFrame. opts : { speed, parent, pack, onPhase, shake = false }
function Slash.Play(target, opts)
	opts = opts or {}
	local origin: CFrame = if typeof(target) == "CFrame" then target else target.CFrame
	local rootCF = origin * cframeFrom(Config.root)
	local anchor = makeAnchor(rootCF, opts.parent or Workspace)
	local pack = opts.pack or script -- le dossier Meshes est un enfant de ce ModuleScript
	local arcs, meshes = {}, {}
	for _, spec in Config.beams do
		table.insert(arcs, buildBeamArc(anchor, spec))
	end
	for _, spec in Config.meshes do
		local m = buildMesh(anchor, spec, pack)
		if m then
			m.base = rootCF * cframeFrom(spec.cf)
			table.insert(meshes, m)
		end
	end
	local emitters = buildEmitters(anchor, Config.beams[1])
	local lights = buildLights(anchor, Config.beams[1])
	local speed = opts.speed or 1
	local t0 = os.clock()
	local lastPhase = nil
	local impacted = false
	local conn
	local function step()
		local t = (os.clock() - t0) * speed
		local phase = SlashTimeline.phaseAt(Config.phases, t)
		if phase ~= lastPhase then
			lastPhase = phase
			if opts.onPhase then
				task.spawn(opts.onPhase, phase, t)
			end
		end
		for _, arc in arcs do
			updateBeams(arc, SlashTimeline.layerState(Config.layers[arc.layer], t, Config))
		end
		updateLights(lights, SlashTimeline.layerState(Config.layers.L1_Main, t, Config))
		for _, m in meshes do
			updateMesh(m, SlashTimeline.layerState(Config.layers[m.layer], t, Config), t)
		end
		fireEmitters(emitters, t)
		if not impacted and t >= Config.flash.at - Config.flash.width then
			impacted = true
			impact(opts)
		end
		if t >= Config.duration then
			conn:Disconnect()
			for _, arc in arcs do
				for _, it in arc.items do
					it.beam.Enabled = false
				end
			end
			task.delay(Config.particleTail or 1.5, function()
				anchor:Destroy()
			end)
		end
	end
	conn = RunService.Heartbeat:Connect(step)
	step()
	return {
		anchor = anchor,
		Stop = function()
			if conn.Connected then
				conn:Disconnect()
			end
			anchor:Destroy()
		end,
	}
end

return Slash
