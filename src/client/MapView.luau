--[[
	MapView: draws the campaign map from client-local parts.

	Each province is a hexagon made of three rotated blocks. Borders are thin
	blocks along shared hex edges and follow who controls each province, so
	front lines are visible. Map modes recolour the hexes.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Terrain = require(Shared.Data.TerrainTypes)
local Store = require(script.Parent.Store)

local MapView = {}

MapView.MODES = {
	{ id = "political", name = "Political", key = "Political map: who controls each province" },
	{ id = "terrain", name = "Terrain", key = "Terrain: affects movement, combat width and attack" },
	{ id = "diplomacy", name = "Diplomacy", key = "Your relations: allies green, enemies red" },
	{ id = "factions", name = "Alliances", key = "Alliances and their members" },
	{ id = "supply", name = "Supply", key = "Supply capacity your armies can draw on" },
	{ id = "industry", name = "Industry", key = "Factories per state" },
	{ id = "resources", name = "Resources", key = "Steel, oil and rubber deposits" },
}

local folder: Folder
local hexFolder: Folder
local borderFolder: Folder
local overlayFolder: Folder
local labelGui: Folder
local hexParts = {} -- province id -> { Part, Part, Part }
local hexHeight = {} -- province id -> top height
local edgeParts = {} -- edge key -> Part
local nationLabels = {} -- tag -> BillboardGui
local cityLabels = {} -- province id -> BillboardGui
local hoverHex, selectHex
local pathParts = {}
MapView.anchor = nil -- invisible part that billboards attach to

local WATER = Color3.fromRGB(38, 70, 104)
local OCEAN_DEEP = Color3.fromRGB(26, 48, 76)

local function terrainColor(name: string): Color3
	local t = Terrain[name]
	return Color3.fromRGB(t.color[1], t.color[2], t.color[3])
end

local function sideColor(tag: string?): Color3
	local me = Store.myTag
	if not tag then
		return Color3.fromRGB(80, 80, 80)
	end
	if not me then
		return Store.color(tag)
	end
	if tag == me then
		return Color3.fromRGB(70, 120, 220)
	end
	if Store.atWarWith(me, tag) then
		return Color3.fromRGB(200, 56, 48)
	end
	if Store.alliedWith(me, tag) then
		return Color3.fromRGB(70, 170, 90)
	end
	local d = Store.me and Store.me.diplomacy and Store.me.diplomacy[tag]
	if d then
		local o = math.clamp(d.opinion / 100, -1, 1)
		if o >= 0 then
			return Color3.fromRGB(150, 150, 150):Lerp(Color3.fromRGB(150, 200, 140), o)
		end
		return Color3.fromRGB(150, 150, 150):Lerp(Color3.fromRGB(200, 150, 110), -o)
	end
	return Color3.fromRGB(150, 150, 150)
end

local FACTION_COLORS = {
	Color3.fromRGB(70, 110, 200), Color3.fromRGB(200, 70, 60), Color3.fromRGB(220, 170, 60),
	Color3.fromRGB(80, 170, 100), Color3.fromRGB(150, 90, 190), Color3.fromRGB(70, 170, 180),
}

local function heat(f: number): Color3
	f = math.clamp(f, 0, 1)
	if f < 0.5 then
		return Color3.fromRGB(170, 40, 40):Lerp(Color3.fromRGB(220, 200, 60), f * 2)
	end
	return Color3.fromRGB(220, 200, 60):Lerp(Color3.fromRGB(60, 170, 70), (f - 0.5) * 2)
end

function MapView.colorFor(p): Color3
	local mode = Store.mapMode
	local tColor = terrainColor(p.terrain)
	if mode == "terrain" then
		return tColor
	elseif mode == "political" then
		local c = Store.color(p.controller)
		if p.owner ~= p.controller then
			c = c:Lerp(Store.color(p.owner), 0.3):Lerp(Color3.new(0, 0, 0), 0.15)
		end
		return c:Lerp(tColor, 0.16)
	elseif mode == "diplomacy" then
		return sideColor(p.controller):Lerp(tColor, 0.12)
	elseif mode == "factions" then
		local f = Store.factionOf(p.controller)
		if f then
			return FACTION_COLORS[(f.id - 1) % #FACTION_COLORS + 1]:Lerp(tColor, 0.12)
		end
		return Color3.fromRGB(120, 120, 120):Lerp(tColor, 0.2)
	elseif mode == "supply" then
		local supply = Store.supply and Store.supply[p.id]
		if not supply or supply <= 0 then
			return Color3.fromRGB(60, 60, 60):Lerp(tColor, 0.2)
		end
		return heat(supply / 12):Lerp(tColor, 0.1)
	elseif mode == "industry" then
		local st = Store.states[p.state]
		local n = st and (st.civ + st.mil + st.refinery) or 0
		local base = Color3.fromRGB(70, 70, 76)
		if n == 0 then
			return base:Lerp(tColor, 0.25)
		end
		local mil = st.mil / math.max(1, n)
		local hue = Color3.fromRGB(230, 200, 90):Lerp(Color3.fromRGB(200, 80, 60), mil)
		return base:Lerp(hue, math.clamp(0.3 + n / 12, 0, 1))
	elseif mode == "resources" then
		local st = Store.states[p.state]
		if not st then
			return tColor
		end
		local r = st.resources
		local total = r.steel + r.oil + r.rubber
		if total <= 0 then
			return Color3.fromRGB(80, 80, 86):Lerp(tColor, 0.3)
		end
		local c = Color3.new(
			math.clamp(r.oil / 8, 0, 1) * 0.6 + 0.2,
			math.clamp(r.rubber / 8, 0, 1) * 0.6 + 0.2,
			math.clamp(r.steel / 8, 0, 1) * 0.6 + 0.2
		)
		return c
	end
	return tColor
end

local function hexTop(p): number
	local t = Terrain[p.terrain]
	return 0.6 + t.height * 1.4
end

local function makeHex(parent: Instance, cx: number, cz: number, height: number, radius: number, color: Color3, props)
	local parts = {}
	local w = math.sqrt(3) * radius
	for k = 0, 2 do
		local part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Color = color
		part.Size = Vector3.new(w + 0.02, height, radius + 0.02)
		part.CFrame = CFrame.new(cx, height / 2, cz) * CFrame.Angles(0, math.rad(60 * k), 0)
		if props then
			for key, v in props do
				part[key] = v
			end
		end
		part.Parent = parent
		parts[k + 1] = part
	end
	return parts
end

local function moveHex(parts, cx: number, cz: number, y: number)
	for k, part in parts do
		part.CFrame = CFrame.new(cx, y, cz) * CFrame.Angles(0, math.rad(60 * (k - 1)), 0)
	end
end

---------------------------------------------------------------------------
-- Borders
---------------------------------------------------------------------------

local function edgeKey(a: number, b: number): number
	if a > b then
		a, b = b, a
	end
	return a * 100000 + b
end

local function updateEdge(p, q)
	local key = edgeKey(p.id, q.id)
	local kind = nil
	if p.controller ~= q.controller then
		kind = "nation"
	elseif p.state ~= q.state then
		kind = "state"
	end
	local part = edgeParts[key]
	if not kind then
		if part then
			part:Destroy()
			edgeParts[key] = nil
		end
		return
	end
	if not part then
		local R = Store.static.radius
		part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		local mid = Vector3.new((p.x + q.x) / 2, 0, (p.z + q.z) / 2)
		local dir = Vector3.new(q.x - p.x, 0, q.z - p.z).Unit
		local y = math.max(hexHeight[p.id], hexHeight[q.id]) + 0.03
		part.CFrame = CFrame.lookAt(mid + Vector3.new(0, y, 0), mid + Vector3.new(0, y, 0) + dir)
		part.Size = Vector3.new(R + 0.1, 0.06, 0.2)
		part.Parent = borderFolder
		edgeParts[key] = part
	end
	if kind == "nation" then
		local atWar = Store.atWarWith(p.controller, q.controller)
		part.Color = if atWar then Color3.fromRGB(150, 24, 24) else Color3.fromRGB(24, 24, 28)
		part.Size = Vector3.new(part.Size.X, 0.08, if atWar then 0.42 else 0.32)
		part.Transparency = 0
	else
		part.Color = Color3.fromRGB(30, 30, 34)
		part.Size = Vector3.new(part.Size.X, 0.05, 0.1)
		part.Transparency = 0.55
	end
end

local function updateBordersAround(ids)
	local done = {}
	for _, id in ids do
		local p = Store.provinces[id]
		if p then
			for _, nb in p.neighbors do
				local key = edgeKey(id, nb)
				if not done[key] then
					done[key] = true
					updateEdge(p, Store.provinces[nb])
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Labels
---------------------------------------------------------------------------

local function makeBillboard(name: string, worldPos: Vector3, sizeOffset: UDim2): BillboardGui
	local bb = Instance.new("BillboardGui")
	bb.Name = name
	bb.Adornee = MapView.anchor
	bb.StudsOffsetWorldSpace = worldPos
	bb.Size = sizeOffset
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.ResetOnSpawn = false
	bb.Parent = labelGui
	return bb
end

local function buildCityLabels()
	for _, bb in cityLabels do
		bb:Destroy()
	end
	cityLabels = {}
	for _, p in Store.provinces do
		if p.vp >= 3 and p.name then
			local bb = makeBillboard("City" .. p.id, Vector3.new(p.x, hexHeight[p.id] + 0.2, p.z), UDim2.fromOffset(140, 30))
			bb.MaxDistance = if p.vp >= 20 then 400 else 170
			bb.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
			local dot = Instance.new("Frame")
			dot.AnchorPoint = Vector2.new(0.5, 0.5)
			dot.Position = UDim2.fromScale(0.5, 0.78)
			dot.Size = if p.vp >= 20 then UDim2.fromOffset(9, 9) else UDim2.fromOffset(6, 6)
			dot.BackgroundColor3 = if p.vp >= 20 then Color3.fromRGB(250, 220, 120) else Color3.fromRGB(235, 235, 235)
			dot.BorderSizePixel = 0
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(1, 0)
			c.Parent = dot
			local s = Instance.new("UIStroke")
			s.Thickness = 1
			s.Color = Color3.fromRGB(20, 20, 20)
			s.Parent = dot
			dot.Parent = bb
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Size = UDim2.new(1, 0, 0, 16)
			label.Position = UDim2.fromScale(0, 0)
			label.Font = if p.vp >= 20 then Enum.Font.GothamBold else Enum.Font.GothamMedium
			label.TextSize = if p.vp >= 20 then 13 else 11
			label.TextColor3 = Color3.fromRGB(245, 240, 225)
			label.TextStrokeTransparency = 0.35
			label.Text = p.name .. (if p.vp > 0 then string.format(" (%d)", p.vp) else "")
			label.Parent = bb
			cityLabels[p.id] = bb
		end
	end
end

function MapView.updateNationLabels()
	local sums = {}
	for _, p in Store.provinces do
		local c = p.controller
		if c then
			local s = sums[c]
			if not s then
				s = { x = 0, z = 0, n = 0 }
				sums[c] = s
			end
			s.x += p.x
			s.z += p.z
			s.n += 1
		end
	end
	for tag, bb in nationLabels do
		if not sums[tag] then
			bb:Destroy()
			nationLabels[tag] = nil
		end
	end
	for tag, s in sums do
		local cx, cz = s.x / s.n, s.z / s.n
		-- snap to the nearest province actually held, so concave shapes look right
		local best, bestD = nil, math.huge
		for _, p in Store.provinces do
			if p.controller == tag then
				local d = (p.x - cx) ^ 2 + (p.z - cz) ^ 2
				if d < bestD then
					best, bestD = p, d
				end
			end
		end
		local bb = nationLabels[tag]
		if not bb then
			bb = makeBillboard("Nation" .. tag, Vector3.zero, UDim2.fromScale(1, 1))
			bb.AlwaysOnTop = false
			local label = Instance.new("TextLabel")
			label.Name = "Text"
			label.BackgroundTransparency = 1
			label.Size = UDim2.fromScale(1, 1)
			label.Font = Enum.Font.GothamBlack
			label.TextScaled = true
			label.TextColor3 = Color3.fromRGB(250, 246, 235)
			label.TextTransparency = 0.15
			label.TextStrokeTransparency = 0.5
			label.Parent = bb
			nationLabels[tag] = bb
		end
		local width = math.clamp(math.sqrt(s.n) * Store.static.radius * 1.6, 14, 90)
		bb.Size = UDim2.fromScale(width, width * 0.16)
		bb.StudsOffsetWorldSpace = Vector3.new(best.x, hexHeight[best.id] + 1.2, best.z)
		bb.Text.Text = string.upper(Store.nationName(tag))
	end
end

-- Nation names show when zoomed out, city names when zoomed in.
function MapView.setZoom(distance: number)
	local showNations = distance > 110
	for _, bb in nationLabels do
		bb.Enabled = showNations
	end
end

---------------------------------------------------------------------------
-- Overlays: hover, selection, paths
---------------------------------------------------------------------------

function MapView.setHover(provId: number?)
	local p = provId and Store.provinces[provId]
	if not p then
		for _, part in hoverHex do
			part.Transparency = 1
		end
		return
	end
	moveHex(hoverHex, p.x, p.z, hexHeight[p.id] + 0.06)
	for _, part in hoverHex do
		part.Transparency = 0.75
	end
end

function MapView.setSelectedProvince(provId: number?)
	local p = provId and Store.provinces[provId]
	if not p then
		for _, part in selectHex do
			part.Transparency = 1
		end
		return
	end
	moveHex(selectHex, p.x, p.z, hexHeight[p.id] + 0.08)
	for _, part in selectHex do
		part.Transparency = 0.55
	end
end

function MapView.drawPaths(paths)
	for _, part in pathParts do
		part:Destroy()
	end
	pathParts = {}
	for divId, path in paths do
		local d = Store.divisions[tonumber(divId)]
		if d and #path > 0 then
			local prev = Store.provinces[d.location]
			for i, id in path do
				local p = Store.provinces[id]
				if not prev or not p then
					break
				end
				local a = Vector3.new(prev.x, hexHeight[prev.id] + 0.35, prev.z)
				local b = Vector3.new(p.x, hexHeight[p.id] + 0.35, p.z)
				local seg = Instance.new("Part")
				seg.Anchored = true
				seg.CanCollide = false
				seg.CanQuery = false
				seg.CanTouch = false
				seg.CastShadow = false
				seg.Material = Enum.Material.Neon
				local hostile = Store.myTag and Store.atWarWith(Store.myTag, p.controller)
				seg.Color = if hostile then Color3.fromRGB(255, 90, 70) else Color3.fromRGB(120, 220, 120)
				seg.Size = Vector3.new(0.25, 0.12, (b - a).Magnitude)
				seg.CFrame = CFrame.lookAt((a + b) / 2, b)
				seg.Parent = overlayFolder
				table.insert(pathParts, seg)
				if i == #path then
					local tip = seg:Clone()
					tip.Shape = Enum.PartType.Ball
					tip.Size = Vector3.new(0.9, 0.9, 0.9)
					tip.CFrame = CFrame.new(b)
					tip.Parent = overlayFolder
					table.insert(pathParts, tip)
				end
				prev = p
			end
		end
	end
end

---------------------------------------------------------------------------
-- Build and refresh
---------------------------------------------------------------------------

function MapView.recolorAll()
	for id, parts in hexParts do
		local c = MapView.colorFor(Store.provinces[id])
		for _, part in parts do
			part.Color = c
		end
	end
end

function MapView.recolor(ids)
	for _, id in ids do
		local parts = hexParts[id]
		if parts then
			local c = MapView.colorFor(Store.provinces[id])
			for _, part in parts do
				part.Color = c
			end
		end
	end
end

function MapView.refreshBorders()
	for _, part in edgeParts do
		part:Destroy()
	end
	edgeParts = {}
	for _, p in Store.provinces do
		for _, nb in p.neighbors do
			if nb > p.id then
				updateEdge(p, Store.provinces[nb])
			end
		end
	end
end

function MapView.bounds()
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, p in Store.provinces do
		minX = math.min(minX, p.x)
		maxX = math.max(maxX, p.x)
		minZ = math.min(minZ, p.z)
		maxZ = math.max(maxZ, p.z)
	end
	return minX, maxX, minZ, maxZ
end

function MapView.provinceTop(id: number): number
	return hexHeight[id] or 1
end

function MapView.build()
	if folder then
		folder:Destroy()
	end
	if labelGui then
		labelGui:Destroy()
	end
	hexParts, hexHeight, edgeParts, nationLabels, cityLabels, pathParts = {}, {}, {}, {}, {}, {}

	folder = Instance.new("Folder")
	folder.Name = "WarHeartMap"
	hexFolder = Instance.new("Folder")
	hexFolder.Name = "Provinces"
	hexFolder.Parent = folder
	borderFolder = Instance.new("Folder")
	borderFolder.Name = "Borders"
	borderFolder.Parent = folder
	overlayFolder = Instance.new("Folder")
	overlayFolder.Name = "Overlays"
	overlayFolder.Parent = folder

	local anchor = Instance.new("Part")
	anchor.Name = "LabelAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.CFrame = CFrame.new(0, 0, 0)
	anchor.Parent = folder
	MapView.anchor = anchor

	labelGui = Instance.new("Folder")
	labelGui.Name = "WarHeartMapLabels"
	labelGui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local R = Store.static.radius
	local minX, maxX, minZ, maxZ = MapView.bounds()
	local sea = Instance.new("Part")
	sea.Name = "Sea"
	sea.Anchored = true
	sea.CanCollide = false
	sea.CanQuery = false
	sea.CastShadow = false
	sea.Material = Enum.Material.SmoothPlastic
	sea.Color = WATER
	sea.Size = Vector3.new(maxX - minX + R * 30, 0.4, maxZ - minZ + R * 30)
	sea.CFrame = CFrame.new((minX + maxX) / 2, -0.1, (minZ + maxZ) / 2)
	sea.Parent = folder
	local deep = sea:Clone()
	deep.Name = "Ocean"
	deep.Color = OCEAN_DEEP
	deep.Size = Vector3.new(4000, 0.4, 4000)
	deep.CFrame = CFrame.new((minX + maxX) / 2, -0.4, (minZ + maxZ) / 2)
	deep.Parent = folder

	for _, p in Store.provinces do
		local h = hexTop(p)
		hexHeight[p.id] = h
		local parts = makeHex(hexFolder, p.x, p.z, h, R, MapView.colorFor(p))
		for _, part in parts do
			part:SetAttribute("Province", p.id)
		end
		hexParts[p.id] = parts
	end

	hoverHex = makeHex(overlayFolder, 0, 0, 0.05, R * 0.98, Color3.fromRGB(255, 255, 255),
		{ Transparency = 1, CanQuery = false, Material = Enum.Material.Neon })
	selectHex = makeHex(overlayFolder, 0, 0, 0.05, R * 0.98, Color3.fromRGB(255, 230, 120),
		{ Transparency = 1, CanQuery = false, Material = Enum.Material.Neon })

	MapView.refreshBorders()
	buildCityLabels()
	MapView.updateNationLabels()
	folder.Parent = workspace
end

function MapView.hexFolder(): Folder
	return hexFolder
end

local labelsPending = false
function MapView.init()
	Store.on("provinces", function(ids)
		MapView.recolor(ids)
		updateBordersAround(ids)
		if not labelsPending then
			labelsPending = true
			task.delay(1, function()
				labelsPending = false
				MapView.updateNationLabels()
			end)
		end
	end)
	Store.on("states", function()
		if Store.mapMode == "industry" or Store.mapMode == "resources" then
			MapView.recolorAll()
		end
	end)
	Store.on("mapMode", MapView.recolorAll)
	Store.on("supply", function()
		if Store.mapMode == "supply" then
			MapView.recolorAll()
		end
	end)
	Store.on("global", function()
		-- wars and alliances change border styles and the diplomacy colours
		if Store.mapMode == "diplomacy" or Store.mapMode == "factions" then
			MapView.recolorAll()
		end
	end)
	local lastWars = ""
	Store.on("global", function()
		local parts = {}
		for _, w in Store.wars do
			table.insert(parts, w.id .. ":" .. table.concat(w.attackers, ",") .. "/" .. table.concat(w.defenders, ","))
		end
		local sig = table.concat(parts, ";")
		if sig ~= lastWars then
			lastWars = sig
			MapView.refreshBorders()
		end
	end)
	Store.on("selection", function()
		MapView.setSelectedProvince(Store.selection.province)
	end)
end

return MapView
