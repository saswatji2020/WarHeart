--[[
	Units: division counters and battle markers on the map.

	Divisions are grouped by side, province and destination. Each group is one
	clickable counter showing the number of divisions with strength and
	organisation bars. Moving groups slide along their route.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local Store = require(script.Parent.Store)
local MapView = require(script.Parent.MapView)

local Units = {}

local gui: Folder
local pool = {} -- reusable counters
local active = {} -- key -> counter
local battleMarkers = {} -- province id -> BillboardGui
local dirty = true
local lastBuild = 0

local FLAG_ATTACKING, FLAG_BATTLE, FLAG_STRAT, FLAG_MOVING = 1, 2, 4, 8

local function hasFlag(flags: number, f: number): boolean
	return bit32.band(flags, f) ~= 0
end

local function relation(tag: string): string
	local me = Store.myTag
	if tag == me then
		return "own"
	end
	if me and Store.alliedWith(me, tag) then
		return "ally"
	end
	if me and Store.atWarWith(me, tag) then
		return "enemy"
	end
	return "neutral"
end

local function newCounter()
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(46, 30)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.ResetOnSpawn = false
	bb.Active = true
	bb.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local button = Instance.new("TextButton")
	button.Name = "Button"
	button.Size = UDim2.new(1, 0, 0, 20)
	button.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Font = Enum.Font.GothamBold
	button.TextSize = 13
	button.TextColor3 = Color3.fromRGB(255, 255, 255)
	button.TextStrokeTransparency = 0.5
	button.Text = ""
	button.Parent = bb
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 3)
	corner.Parent = button
	local stroke = Instance.new("UIStroke")
	stroke.Name = "Stroke"
	stroke.Thickness = 1.5
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.fromRGB(15, 15, 15)
	stroke.Parent = button

	local function bar(name: string, y: number, color: Color3)
		local back = Instance.new("Frame")
		back.Name = name
		back.Position = UDim2.fromOffset(0, y)
		back.Size = UDim2.new(1, 0, 0, 4)
		back.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
		back.BorderSizePixel = 0
		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.Size = UDim2.fromScale(1, 1)
		fill.BackgroundColor3 = color
		fill.BorderSizePixel = 0
		fill.Parent = back
		back.Parent = bb
	end
	bar("Strength", 21, Color3.fromRGB(90, 200, 90))
	bar("Org", 25, Color3.fromRGB(230, 190, 60))

	local icon = Instance.new("TextLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.Size = UDim2.fromOffset(14, 14)
	icon.Position = UDim2.new(1, -2, 0, -8)
	icon.Font = Enum.Font.GothamBold
	icon.TextSize = 12
	icon.TextColor3 = Color3.fromRGB(255, 220, 120)
	icon.TextStrokeTransparency = 0.2
	icon.Text = ""
	icon.Parent = bb

	local counter = { gui = bb, button = button, group = nil }
	button.MouseButton1Click:Connect(function()
		local g = counter.group
		if g then
			Units.onCounterClicked(g)
		end
	end)
	return counter
end

local function acquire()
	local c = table.remove(pool)
	if not c then
		c = newCounter()
	end
	c.gui.Adornee = MapView.anchor
	c.gui.Parent = gui
	c.gui.Enabled = true
	return c
end

local function release(c)
	c.gui.Enabled = false
	c.group = nil
	table.insert(pool, c)
end

-- Selecting from a counter: own units are selected, others show the province.
function Units.onCounterClicked(group)
	local shift = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
	if group.relation == "own" then
		local ids = {}
		if shift then
			ids = table.clone(Store.selection.divisions)
		end
		for _, d in group.divisions do
			if not table.find(ids, d.id) then
				table.insert(ids, d.id)
			end
		end
		Store.setSelection(ids, nil)
	else
		Store.setSelection({}, group.location)
	end
end

local function rebuild()
	dirty = false
	local groups = {}
	for _, d in Store.divisions do
		local rel = relation(d.nation)
		local moving = hasFlag(d.flags, FLAG_MOVING) and d.next ~= 0 and not hasFlag(d.flags, FLAG_ATTACKING)
		local key = rel .. ":" .. (if rel == "own" or rel == "enemy" then rel else d.nation) .. ":" .. d.location
			.. ":" .. (if moving then d.next else 0)
		local g = groups[key]
		if not g then
			g = {
				key = key, relation = rel, location = d.location, next = if moving then d.next else 0,
				divisions = {}, progress = 0, nations = {},
			}
			groups[key] = g
		end
		table.insert(g.divisions, d)
		g.nations[d.nation] = (g.nations[d.nation] or 0) + 1
		g.progress = math.max(g.progress, if moving then d.progress else 0)
	end

	-- several groups in one province stack vertically
	local stackIndex = {}
	local keys = {}
	for key in groups do
		table.insert(keys, key)
	end
	table.sort(keys)

	local selected = {}
	for _, id in Store.selection.divisions do
		selected[id] = true
	end

	local used = {}
	for _, key in keys do
		local g = groups[key]
		local c = active[key]
		if not c then
			c = acquire()
			active[key] = c
		end
		used[key] = true
		c.group = g
		local p = Store.provinces[g.location]
		local pos = Vector3.new(p.x, MapView.provinceTop(p.id) + 1.2, p.z)
		if g.next ~= 0 then
			local q = Store.provinces[g.next]
			if q then
				local t = math.clamp(g.progress / 100, 0, 1) * 0.85
				pos = pos:Lerp(Vector3.new(q.x, MapView.provinceTop(q.id) + 1.2, q.z), t)
			end
		end
		local slot = stackIndex[g.location] or 0
		stackIndex[g.location] = slot + 1
		c.gui.StudsOffsetWorldSpace = pos
		c.gui.StudsOffset = Vector3.new(0, slot * 1.6, 0)

		-- dominant nation colours the counter
		local best, bestN = nil, 0
		for tag, n in g.nations do
			if n > bestN then
				best, bestN = tag, n
			end
		end
		local strength, org, anySelected, attacking, battle, strat = 0, 0, false, false, false, false
		for _, d in g.divisions do
			strength += d.strength
			org += d.org
			if selected[d.id] then
				anySelected = true
			end
			attacking = attacking or hasFlag(d.flags, FLAG_ATTACKING)
			battle = battle or hasFlag(d.flags, FLAG_BATTLE)
			strat = strat or hasFlag(d.flags, FLAG_STRAT)
		end
		local n = #g.divisions
		c.button.BackgroundColor3 = Store.color(best)
		c.button.Text = tostring(n)
		local stroke = c.button.Stroke
		if anySelected then
			stroke.Color = Color3.fromRGB(255, 240, 120)
			stroke.Thickness = 2.5
		elseif g.relation == "enemy" then
			stroke.Color = Color3.fromRGB(220, 40, 40)
			stroke.Thickness = 2
		elseif g.relation == "own" then
			stroke.Color = Color3.fromRGB(240, 240, 240)
			stroke.Thickness = 1.5
		else
			stroke.Color = Color3.fromRGB(15, 15, 15)
			stroke.Thickness = 1.5
		end
		c.gui.Strength.Fill.Size = UDim2.fromScale(math.clamp(strength / n / 100, 0, 1), 1)
		c.gui.Org.Fill.Size = UDim2.fromScale(math.clamp(org / n / 100, 0, 1), 1)
		c.gui.Icon.Text = if attacking then "»" elseif battle then "!" elseif strat then "≈" else ""
		c.gui.MaxDistance = if g.relation == "own" then 1e6 else 420
	end
	for key, c in active do
		if not used[key] then
			active[key] = nil
			release(c)
		end
	end

	-- battle markers
	local seen = {}
	for provId, b in Store.battles do
		seen[provId] = true
		local bb = battleMarkers[provId]
		if not bb then
			bb = Instance.new("BillboardGui")
			bb.Size = UDim2.fromOffset(40, 24)
			bb.AlwaysOnTop = true
			bb.LightInfluence = 0
			bb.ResetOnSpawn = false
			bb.Adornee = MapView.anchor
			local label = Instance.new("TextLabel")
			label.Name = "Swords"
			label.BackgroundTransparency = 1
			label.Size = UDim2.new(1, 0, 0, 16)
			label.Font = Enum.Font.GothamBlack
			label.TextSize = 16
			label.TextColor3 = Color3.fromRGB(255, 255, 255)
			label.TextStrokeTransparency = 0
			label.Text = "X"
			label.Parent = bb
			local back = Instance.new("Frame")
			back.Name = "Bar"
			back.Position = UDim2.fromOffset(0, 18)
			back.Size = UDim2.new(1, 0, 0, 5)
			back.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
			back.BorderSizePixel = 0
			local fill = Instance.new("Frame")
			fill.Name = "Fill"
			fill.BackgroundColor3 = Color3.fromRGB(70, 170, 70)
			fill.BorderSizePixel = 0
			fill.Parent = back
			back.Parent = bb
			bb.Parent = gui
			battleMarkers[provId] = bb
		end
		local p = Store.provinces[provId]
		bb.StudsOffsetWorldSpace = Vector3.new(p.x, MapView.provinceTop(provId) + 2.6, p.z)
		-- green share is the side the player is on (attacker by default)
		local share = b.progress / 100
		if Store.myTag and b.defender and (b.defender == Store.myTag or Store.alliedWith(Store.myTag, b.defender)) then
			share = 1 - share
		end
		bb.Bar.Fill.Size = UDim2.fromScale(share, 1)
		local flash = (os.clock() * 2) % 1 < 0.5
		bb.Swords.TextColor3 = if flash then Color3.fromRGB(255, 220, 120) else Color3.fromRGB(255, 255, 255)
	end
	for provId, bb in battleMarkers do
		if not seen[provId] then
			bb:Destroy()
			battleMarkers[provId] = nil
		end
	end
end

function Units.counterScreenPositions()
	local out = {}
	local camera = workspace.CurrentCamera
	for _, c in active do
		local g = c.group
		if g and g.relation == "own" then
			local v, onScreen = camera:WorldToViewportPoint(c.gui.StudsOffsetWorldSpace)
			if onScreen then
				table.insert(out, { x = v.X, y = v.Y, group = g })
			end
		end
	end
	return out
end

function Units.reset()
	for key, c in active do
		release(c)
		active[key] = nil
	end
	for provId, bb in battleMarkers do
		bb:Destroy()
		battleMarkers[provId] = nil
	end
	dirty = true
end

function Units.init()
	gui = Instance.new("Folder")
	gui.Name = "WarHeartUnits"
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	local function mark()
		dirty = true
	end
	Store.on("divisions", mark)
	Store.on("selection", mark)
	Store.on("global", mark)
	Store.on("session", mark)
	Store.on("reset", Units.reset)
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		if (dirty and now - lastBuild > 0.2) or now - lastBuild > 1 then
			lastBuild = now
			rebuild()
		end
	end)
end

return Units
