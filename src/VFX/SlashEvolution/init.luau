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

-- Miroir gauche/droite (x -> -x) d'un arc : angle a -> 180 - a (le coup change de sens)
local function mirrorParams(p)
	local q = table.clone(p)
	q.angle_start, q.angle_end = 180 - p.angle_start, 180 - p.angle_end
	return q
end

-- S·cf·S avec S = diag(-1, 1, 1)
-- (le miroir sert aux variantes posées à la main ; les variantes « follow » sont calées sur le sabre via angleMap)
local function mirrorCF(c: CFrame): CFrame
	local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = c:GetComponents()
	return CFrame.new(-x, y, z, r00, -r01, -r02, -r10, r11, r12, -r20, r21, r22)
end

-- Spec d'arc préparée pour une variante : params miroir, CFrame miroir + mis à l'échelle
local function prepareSpec(spec, variant)
	local S = variant.scale or 1
	local prm = if variant.mirror then mirrorParams(spec.params) else spec.params
	local m = variant.angleMap -- { src_start, src_span, dst_start, dst_span } : VFX calée sur le coup de sabre
	if m then
		prm = table.clone(prm)
		prm.angle_start = m[3] + (prm.angle_start - m[1]) * m[4] / m[2]
		prm.angle_end = m[3] + (prm.angle_end - m[1]) * m[4] / m[2]
	end
	local c = cframeFrom(spec.cf)
	if variant.mirror then
		c = mirrorCF(c)
	end
	return { spec = spec, params = prm, arcCF = CFrame.new(c.Position * S) * c.Rotation, S = S }
end

local function variantAllows(variant, layer: string): boolean
	if not variant.layers then
		return true
	end
	return table.find(variant.layers, layer) ~= nil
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

local function buildBeamArc(anchor: BasePart, ps)
	local spec, S, arcCF = ps.spec, ps.S, ps.arcCF
	local segs = ArcMath.segments(ps.params, spec.segments or 4)
	local items = {}
	local atts = {}
	local scaled = function(p)
		return { x = p.x * S, y = p.y * S, z = p.z * S }
	end
	for i, seg in segs do
		atts[i] = atts[i] or attachment(anchor, arcCF, scaled(seg.p0), seg.t0)
		atts[i + 1] = attachment(anchor, arcCF, scaled(seg.p1), seg.t1)
		local b = Instance.new("Beam")
		b.Attachment0, b.Attachment1 = atts[i], atts[i + 1]
		b.CurveSize0, b.CurveSize1 = seg.curve0 * S, seg.curve1 * S
		b.Width0, b.Width1 = seg.w0 * S, seg.w1 * S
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
	-- bouillonnement « sur les deux » : texture de base + variantes _b1/_b2 (si uploadées)
	local boilTex = { asset(spec.texture) }
	for _, sfx in { "_b1", "_b2" } do
		local id = Config.assets[spec.texture .. sfx]
		if id and id ~= "rbxassetid://0" then
			table.insert(boilTex, id)
		end
	end
	return { layer = spec.layer, items = items, atts = atts, spec = spec, arcCF = arcCF, segs = segs, S = S,
		boilTex = boilTex, boilK = 1 }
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

local function buildEmitters(anchor: BasePart, ps, variant)
	local out = {}
	for name, def in Config.emitters do
		local arcCF = ps.arcCF
		local list = {}
		if (name == "Embers" or name == "Sparks" or name == "FireBurst" or name == "Fragments")
			and not variantAllows(variant, "L6_Embers")
		then
			continue
		end
		if name == "Smoke" and not variantAllows(variant, "L5_Smoke") then
			continue
		end
		for _, s in def.along or { 0.5 } do
			local pos = ArcMath.pointAt(ps.params, s, def.across or 0.6)
			local a = Instance.new("Attachment")
			a.CFrame = arcCF * CFrame.new(v3(pos) * ps.S)
			a.Parent = anchor
			local e = Instance.new("ParticleEmitter")
			e.Name = name
			e.Enabled = false
			e.Texture = asset(def.texture)
			applyProps(e, def.props)
			e.Parent = a
			table.insert(list, e)
		end
		out[name] = { emitters = list, def = def, fired = {}, k = variant.emitScale or 1 }
	end
	return out
end

-- Lumières de feu : le feu « éclaire » le sol et le perso (indispensable sans additif)
local function buildLights(anchor: BasePart, ps)
	local L = Config.lights
	local out = {}
	if not L or L.count == 0 then
		return out
	end
	local arcCF = ps.arcCF
	local n = math.max(2, math.round(L.count * ps.S))
	for i = 1, n do
		local s = (i - 0.5) / n
		local a = Instance.new("Attachment")
		a.CFrame = arcCF * CFrame.new(v3(ArcMath.pointAt(ps.params, s, L.across)) * ps.S)
		a.Parent = anchor
		local pl = Instance.new("PointLight")
		pl.Color = Color3.new(L.color[1], L.color[2], L.color[3])
		pl.Range = L.range * ps.S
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

-- Avancée pilotée par la pointe du sabre (variante « follow ») : {{t, progression}}, t en s depuis le début
local REVEAL_LAG = { L1_Main = 0, L2_Fire = 0.02, L3_Fiber = 0.035, L4_Dark = 0.05 } -- le sombre SUIT le feu
local function curveReveal(curve, layer: string, tReal: number): number?
	local lag = REVEAL_LAG[layer]
	if not curve or lag == nil then
		return nil
	end
	local x = tReal - lag
	if x <= curve[1][1] then
		return 0
	end
	for i = 2, #curve do
		local a, b = curve[i - 1], curve[i]
		if x <= b[1] then
			return a[2] + (b[2] - a[2]) * (x - a[1]) / math.max(b[1] - a[1], 1e-6)
		end
	end
	return 1
end

-- -------------------------------------------------------------- update ----
local function updateBeams(arc, st)
	local erode = st.erode
	for _, it in arc.items do
		local keys = ArcMath.revealKeys(it.seg.s0, it.seg.s1, st.reveal, erode, 0.10, st.tail)
		it.beam.Transparency = numberSeq(keys)
		local k0 = ArcMath.widthFactor(it.seg.s0, st.reveal, st.thin)
		local k1 = ArcMath.widthFactor(it.seg.s1, st.reveal, st.thin)
		it.beam.Width0 = it.seg.w0 * st.scale * arc.S * k0
		it.beam.Width1 = it.seg.w1 * st.scale * arc.S * k1
		it.beam.Brightness = (arc.spec.brightness or 1) * st.glow
	end
	-- l'arc grandit (pic) : on écarte les attachments du centre
	for i, a in arc.atts do
		local seg = arc.segs[math.min(i, #arc.segs)]
		local p = if i > #arc.segs then seg.p1 else seg.p0
		a.Position = arc.arcCF * (v3(p) * st.scale * arc.S)
	end
end

-- VIE de la matière : variante de texture à Config.boil.fps (12 i/s = « sur les deux » des anime)
local function updateBoil(arc, tReal: number)
	local n = #arc.boilTex
	if n < 2 then
		return
	end
	local k = math.floor(tReal * (Config.boil and Config.boil.fps or 12)) % n + 1
	if k ~= arc.boilK then
		arc.boilK = k
		for _, it in arc.items do
			it.beam.Texture = arc.boilTex[k]
		end
	end
end

-- Tête vivante : étincelles + lumière qui suivent la tête du tracé
local function buildHead(anchor: BasePart, ps)
	local a = Instance.new("Attachment")
	a.Name = "HeadFlare"
	a.Parent = anchor
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.Texture = asset("TX_Spark")
	applyProps(e, Config.headFlare.props)
	e.Parent = a
	local l = Instance.new("PointLight")
	l.Color = Color3.new(1, 0.55, 0.2)
	l.Range = 10 * ps.S
	l.Brightness = 0
	l.Shadows = false
	l.Parent = a
	return { att = a, emitter = e, light = l, ps = ps }
end

local function updateHead(h, reveal: number)
	if not h then
		return
	end
	local on = reveal > 0.01 and reveal < 0.995
	h.light.Brightness = if on then Config.headFlare.light else 0
	if on then
		local p = ArcMath.pointAt(h.ps.params, reveal, 0.18)
		h.att.Position = h.ps.arcCF * (v3(p) * h.ps.S)
		h.emitter:Emit(Config.headFlare.perFrame)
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
					e:Emit(math.max(1, math.round(burst.count * em.k)))
				end
			end
		end
	end
end

-- ------------------------------------------------------------- impact ----
-- Tremblement caméra + flash coloré bref (côté client uniquement). Style battlegrounds : court et sec.
local function impact(opts, k: number)
	if not RunService:IsClient() or opts.shake == false or k <= 0 then
		return
	end
	local cam = Workspace.CurrentCamera
	local imp = Config.impact
	local shakeK = k
	local cc = Instance.new("ColorCorrectionEffect")
	cc.TintColor = Color3.new(imp.flashTint[1], imp.flashTint[2], imp.flashTint[3])
	cc.Brightness = 0.12 * k
	cc.Contrast = 0.25 * k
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
		local a = imp.shake * shakeK * (1 - k) ^ 2
		cam.CFrame = cam.CFrame * CFrame.new(math.noise(k * 30, 1) * a, math.noise(k * 30, 2) * a, 0)
		cc.Brightness = 0.12 * shakeK * (1 - k)
		cc.TintColor = Color3.new(1, 1, 1):Lerp(cc.TintColor, 1 - k)
	end)
end

-- IMPACT FRAME (anime / TSB) : 1-2 images en noir et blanc — monde blanc, perso et slashs en noir
local function impactFrame(opts, nFrames: number, arcs)
	if not RunService:IsClient() or opts.impactFrame == false or nFrames <= 0 then
		return
	end
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Brightness, cc.Contrast, cc.Saturation = 1, 1, -1
	cc.Parent = game:GetService("Lighting")
	local hl
	if opts.character then
		hl = Instance.new("Highlight")
		hl.FillColor, hl.FillTransparency, hl.OutlineTransparency = Color3.new(0, 0, 0), 0, 1
		hl.Adornee = opts.character
		hl.Parent = opts.character
	end
	local saved = {}
	for _, arc in arcs do
		for _, it in arc.items do
			saved[it.beam] = { it.beam.Color, it.beam.LightEmission }
			it.beam.Color = ColorSequence.new(Color3.new(0, 0, 0))
			it.beam.LightEmission = 0
		end
	end
	task.delay(nFrames / 24, function()
		cc:Destroy()
		if hl then
			hl:Destroy()
		end
		for b, v in saved do
			if b.Parent then
				b.Color, b.LightEmission = v[1], v[2]
			end
		end
	end)
end

-- ÉCLATEMENT : les émetteurs « followTail » lâchent leurs fragments quand la queue (mort) passe à leur hauteur
local function followTailEmit(emitters, tail: number)
	for _, em in emitters do
		if em.def.followTail then
			for i, e in em.emitters do
				local s = em.def.along[i]
				if not em.fired[-i] and tail >= s then
					em.fired[-i] = true
					e:Emit(math.max(1, math.round(em.def.count * em.k)))
				end
			end
		end
	end
end

-- ----------------------------------------------------------------- API ----
-- target : BasePart (ex. HumanoidRootPart) ou CFrame.
-- opts : { variant = "Big" | "ChildA" | "ChildB", speed, parent, pack, onPhase, shake = false,
--         character (pour l'impact frame), impactFrame = false }
function Slash.Play(target, opts)
	opts = opts or {}
	local origin: CFrame = if typeof(target) == "CFrame" then target else target.CFrame
	local variant = Config.variants[opts.variant or "Big"] or {}
	local rootCF = origin * cframeFrom(variant.root or Config.root)
	local anchor = makeAnchor(rootCF, opts.parent or Workspace)
	local pack = opts.pack or script -- le dossier Meshes est un enfant de ce ModuleScript
	local arcs, meshes = {}, {}
	local mainPS = nil
	for _, spec in Config.beams do
		if variantAllows(variant, spec.layer) then
			local ps = prepareSpec(spec, variant)
			mainPS = mainPS or ps
			table.insert(arcs, buildBeamArc(anchor, ps))
		end
	end
	for _, spec in (if opts.variant and opts.variant ~= "Big" then {} else Config.meshes) do
		local m = buildMesh(anchor, spec, pack)
		if m then
			m.base = rootCF * cframeFrom(spec.cf)
			table.insert(meshes, m)
		end
	end
	local emitters = buildEmitters(anchor, mainPS, variant)
	local head = if Config.headFlare and variantAllows(variant, "L1_Main") then buildHead(anchor, mainPS) else nil
	local lights = buildLights(anchor, mainPS)
	local speed = (opts.speed or 1) * (variant.speed or 1)
	local t0 = os.clock()
	local lastPhase = nil
	local impacted = false
	local conn
	local drawEnd = if variant.revealCurve then variant.revealCurve[#variant.revealCurve][1] else 0.14
	local lastStep = -1
	local impactDone = false
	local function step()
		local tRaw = (os.clock() - t0) * (opts.speed or 1)
		-- ANIME : le tracé (action rapide) « en uns », puis tenue et mort « sur les deux » (12 i/s)
		local tReal = tRaw
		if tRaw > drawEnd then
			tReal = drawEnd + math.floor((tRaw - drawEnd) * Config.twosFps + 1e-6) / Config.twosFps
		end
		local t = tReal * (variant.speed or 1)
		local phase = SlashTimeline.phaseAt(Config.phases, t)
		if phase ~= lastPhase then
			lastPhase = phase
			if opts.onPhase then
				task.spawn(opts.onPhase, phase, t)
			end
		end
		if tReal ~= lastStep then -- nouveau « dessin » : on met à jour la VFX
			lastStep = tReal
			local swell = SlashTimeline.swell(t)
			for _, arc in arcs do
				updateBoil(arc, tReal)
				local st = SlashTimeline.layerState(Config.layers[arc.layer], t, Config)
				local cr = curveReveal(variant.revealCurve, arc.layer, tReal)
				if cr then
					st.reveal = cr -- la tête du slash suit la lame
					st.glow = SlashTimeline.glowOf(Config.layers[arc.layer], t, cr, st.erode, Config) -- sinon feu éteint
				end
				st.scale *= swell -- dépassement (squash & stretch)
				updateBeams(arc, st)
				if arc.layer == "L1_Main" and arc == arcs[1] then
					updateHead(head, st.reveal)
				end
			end
			local stMain = SlashTimeline.layerState(Config.layers.L1_Main, t, Config)
			updateLights(lights, stMain)
			followTailEmit(emitters, stMain.tail)
			for _, m in meshes do
				updateMesh(m, SlashTimeline.layerState(Config.layers[m.layer], t, Config), t)
			end
		end
		fireEmitters(emitters, t)
		if not impactDone and tRaw >= (Config.combo.lead or 0.1) then
			impactDone = true
			impactFrame(opts, variant.impactFrames or 0, arcs)
		end
		if not impacted and t >= Config.flash.at - Config.flash.width then
			impacted = true
			impact(opts, variant.shake or 1)
		end
		if tRaw * (variant.speed or 1) >= Config.duration then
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

-- ------------------------------------------------------------- combo ----
-- Joue l'animation R6 du combo et déclenche chaque VFX sur son KeyframeMarker :
--   Slash1 -> petit slash horizontal (ChildA), Slash2 -> petit slash montant (ChildB),
--   BigSlash -> le gros V11. Les marqueurs sont placés un peu AVANT l'impact (voir r6.py)
--   pour que la phase de tracé de la VFX tombe pile sur la frame du coup.
-- opts : { animationId = "rbxassetid://..." (sinon KeyframeSequence du pack, Studio uniquement), speed, shake }
function Slash.PlayCombo(character: Model, opts)
	opts = opts or {}
	local hum = character:FindFirstChildOfClass("Humanoid")
	local hrp = character:FindFirstChild("HumanoidRootPart")
	assert(hum and hrp, "PlayCombo : il faut un Humanoid et un HumanoidRootPart")
	if hum.RigType ~= Enum.HumanoidRigType.R6 then
		warn("[V11] l'animation du combo est faite pour un rig R6 (RigType actuel : " .. tostring(hum.RigType) .. ")")
	end
	local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = hum
	local anim = Instance.new("Animation")
	if opts.animationId then
		anim.AnimationId = opts.animationId
	else
		local folder = script:FindFirstChild("Animations")
		local kfs = folder and folder:FindFirstChild(Config.combo.animation)
		assert(kfs, "KeyframeSequence du combo introuvable dans le pack")
		-- id temporaire : fonctionne dans Studio (Play / Run). En jeu publié, uploade l'anim et passe animationId.
		anim.AnimationId = game:GetService("KeyframeSequenceProvider"):RegisterKeyframeSequence(kfs)
	end
	local track = animator:LoadAnimation(anim)
	track.Priority = Enum.AnimationPriority.Action
	local conns = {}
	for _, step in Config.combo.steps do
		table.insert(conns, track:GetMarkerReachedSignal(step.marker):Connect(function()
			Slash.Play(hrp, { variant = step.variant, speed = opts.speed, shake = opts.shake, parent = opts.parent,
				character = character, impactFrame = opts.impactFrame })
		end))
	end
	table.insert(conns, track.Stopped:Connect(function()
		for _, c in conns do
			c:Disconnect()
		end
	end))
	track:Play(0.05, 1, opts.speed or 1)
	return track
end

-- Construit un mannequin R6 standard (parties + Motor6D aux C0/C1 de Roblox, données de Config.r6).
function Slash.BuildR6Dummy(cf: CFrame, parent: Instance?): Model
	local m = Instance.new("Model")
	m.Name = "V11_R6Dummy"
	local parts = {}
	for name, size in Config.r6.parts do
		local p = Instance.new("Part")
		p.Name = name
		p.Size = Vector3.new(size[1], size[2], size[3])
		p.CanCollide = false
		p.Color = if name == "Head" then Color3.fromRGB(30, 28, 28) else Color3.fromRGB(22, 20, 22)
		p.Transparency = if name == "HumanoidRootPart" then 1 else 0
		p.Parent = m
		parts[name] = p
	end
	parts.HumanoidRootPart.Anchored = true
	for _, j in Config.r6.joints do
		local mo = Instance.new("Motor6D")
		mo.Name = j.name
		mo.Part0, mo.Part1 = parts[j.part0], parts[j.part1]
		local a, b = j.c0, j.c1
		mo.C0 = CFrame.new(a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12])
		mo.C1 = CFrame.new(b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12])
		mo.Parent = parts[j.part0]
	end
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R6
	hum.Parent = m
	Instance.new("Animator").Parent = hum
	m.PrimaryPart = parts.HumanoidRootPart
	m:PivotTo(cf)
	m.Parent = parent or Workspace
	return m
end

return Slash
