--[[
	SelectionPanel: bottom panel describing the selected divisions or the
	selected province, with the matching orders.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Terrain = require(Shared.Data.TerrainTypes)
local Kit = require(script.Parent.Kit)
local Store = require(script.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Net)

local SelectionPanel = {
	awaitingMoveTarget = false, -- touch: the next tap on the map is a move order
}
local T = Kit.Theme

local frame, content
local provinceInfo = nil
local provinceInfoId = nil
local divisionInfo = nil
local divisionInfoId = nil
local confirmDisbandUntil = 0

local function bars(parent, strength: number, org: number)
	local f = Kit.make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(60, 12), Parent = parent })
	local function bar(y, frac, color)
		local back = Kit.make("Frame", {
			BackgroundColor3 = Color3.fromRGB(18, 18, 20), BorderSizePixel = 0, Position = UDim2.fromOffset(0, y),
			Size = UDim2.new(1, 0, 0, 5), Parent = f,
		})
		Kit.make("Frame", {
			BackgroundColor3 = color, BorderSizePixel = 0, Size = UDim2.fromScale(math.clamp(frac, 0, 1), 1), Parent = back,
		})
	end
	bar(0, strength / 100, T.good)
	bar(6, org / 100, T.warn)
	return f
end

local function renderDivisions(ids)
	local list = {}
	for _, id in ids do
		local d = Store.divisions[id]
		if d then
			table.insert(list, d)
		end
	end
	local head = Kit.row(content, 28)
	Kit.label(head, string.format("<b>%d division%s selected</b>", #list, if #list == 1 then "" else "s"),
		{ Size = UDim2.fromOffset(170, 28), AutomaticSize = Enum.AutomaticSize.None })
	Kit.button(head, "Halt (H)", function()
		Net.command("halt", { divisions = ids })
	end, { textSize = 11 })
	Kit.button(head, "Army (C)", function()
		local n = Store.me and #Store.me.armies or 0
		Net.command("createArmy", { divisions = ids, name = string.format("%d. Army", n + 1) })
	end, { textSize = 11, tooltip = "Form a new army from the selection." })
	if UserInputService.TouchEnabled then
		Kit.button(head, if SelectionPanel.awaitingMoveTarget then "Tap target..." else "Move", function()
			SelectionPanel.awaitingMoveTarget = not SelectionPanel.awaitingMoveTarget
			SelectionPanel.refresh()
		end, { textSize = 11, color = if SelectionPanel.awaitingMoveTarget then T.accent else T.button })
	end
	local confirming = os.clock() < confirmDisbandUntil
	Kit.button(head, if confirming then "Confirm disband" else "Disband", function()
		SelectionPanel.requestDisband(ids)
	end, { textSize = 11, color = Color3.fromRGB(110, 50, 45),
		tooltip = "Equipment and some manpower return to the reserves. Press twice (or Delete twice) to confirm." })

	local grid = Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = content,
	})
	Kit.make("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 22), CellPadding = UDim2.fromOffset(6, 2), Parent = grid })
	for i, d in list do
		if i > 12 then
			Kit.small(content, string.format("... and %d more", #list - 12))
			break
		end
		local cell = Kit.make("TextButton", {
			BackgroundColor3 = T.row, BorderSizePixel = 0, Text = "", AutoButtonColor = true, Parent = grid,
		})
		Kit.corner(cell, 4)
		Kit.hlist(cell, 6)
		Kit.padding(cell, 0, 6)
		bars(cell, d.strength, d.org)
		local flags = d.flags
		local status = if bit32.band(flags, 1) ~= 0 then " »" elseif bit32.band(flags, 2) ~= 0 then " !" elseif bit32.band(flags, 8) ~= 0 then " →" else ""
		Kit.make("TextLabel", {
			BackgroundTransparency = 1, Text = d.name .. status, Font = T.font, TextSize = 12, TextColor3 = T.text,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, -70, 1, 0), Parent = cell,
		})
		cell.MouseButton1Click:Connect(function()
			Store.setSelection({ d.id }, nil)
		end)
	end

	if #list == 1 then
		local d = list[1]
		if divisionInfoId ~= d.id then
			divisionInfoId = d.id
			divisionInfo = nil
			task.spawn(function()
				local info = Net.query("division", d.id)
				if divisionInfoId == d.id then
					divisionInfo = info
					SelectionPanel.refresh()
				end
			end)
		end
		local info = divisionInfo
		if info and info.stats then
			local s = info.stats
			Kit.small(content, string.format("%s · %s · equipment %s · manpower %s · experience %s · supply %s · entrenched %.0f",
				info.template or "?", if info.general then "under " .. info.general else "no general",
				Kit.pct(info.equipmentFill or 0), Kit.num(info.manpower or 0), Kit.pct(info.xp or 0),
				Kit.pct(info.supply or 0), info.entrench or 0))
			Kit.small(content, string.format("Soft %.0f · hard %.0f · defence %.0f · breakthrough %.0f · armour %.0f · piercing %.0f · speed %.1f · width %d",
				s.soft, s.hard, s.defense, s.breakthrough, s.armor, s.piercing, s.speed, s.width))
		end
	end
	Kit.small(content, "Right-click a province to move · Shift adds waypoints · Ctrl redeploys by rail (safe territory only)")
end

local function renderProvince(id: number)
	local p = Store.provinces[id]
	if not p then
		return
	end
	if provinceInfoId ~= id then
		provinceInfoId = id
		provinceInfo = nil
		task.spawn(function()
			local info = Net.query("province", id)
			if provinceInfoId == id then
				provinceInfo = info
				SelectionPanel.refresh()
			end
		end)
	end
	local st = Store.states[p.state]
	local head = Kit.row(content, 26)
	Kit.make("Frame", {
		BackgroundColor3 = Store.color(p.controller), Size = UDim2.fromOffset(26, 18), BorderSizePixel = 0, Parent = head,
	})
	Kit.label(head, string.format("<b>%s</b>  %s", p.name or ("Province " .. id), Kit.colorText(st and st.name or "", T.dim)),
		{ Size = UDim2.new(1, -40, 1, 0), AutomaticSize = Enum.AutomaticSize.None, TextSize = 15 })
	local owner = Store.nationName(p.owner)
	local ctrl = Store.nationName(p.controller)
	local t = Terrain[p.terrain]
	Kit.small(content, string.format("%s%s · %s · victory points %d · fort %d",
		owner, if p.owner ~= p.controller then " (occupied by " .. ctrl .. ")" else "", t and t.name or p.terrain,
		p.vp, p.fort or 0))
	if st then
		Kit.small(content, string.format("State: %s · %d civilian, %d military, %d refineries · infrastructure %d · slots %d · steel %d, oil %d, rubber %d · population %s",
			st.name, st.civ, st.mil, st.refinery, st.infra, st.slots, st.resources.steel, st.resources.oil,
			st.resources.rubber, Kit.num(st.pop)))
	end
	if t then
		Kit.small(content, string.format("Terrain: movement x%.1f, combat width %d, attackers %+d%%", t.moveCost, t.width,
			math.floor(t.attack * 100 + 0.5)))
	end
	local here = Store.divisionsAt(id)
	if #here > 0 then
		local byNation = {}
		for _, d in here do
			byNation[d.nation] = (byNation[d.nation] or 0) + 1
		end
		local parts = {}
		for tag, n in byNation do
			table.insert(parts, string.format("%s %d", Store.nationName(tag), n))
		end
		Kit.small(content, "Divisions here: " .. table.concat(parts, ", "))
	end
	local b = Store.battles[id]
	if b then
		Kit.label(content, string.format("Battle: %s (%d) attacking %s (%d) · %d hours · attacker winning %s",
			Store.nationName(b.attacker), b.attackers, Store.nationName(b.defender), b.defenders, b.hours, Kit.pct(b.progress / 100)),
			{ TextSize = 12, TextColor3 = T.warn })
	end
	if provinceInfo and provinceInfo.hostile then
		Kit.small(content, Kit.colorText("Enemy territory", T.bad))
	end
	if Store.myTag and p.owner == Store.myTag and p.controller == Store.myTag then
		local row = Kit.row(content, 26)
		Kit.button(row, "Build fort", function()
			Net.command("build", { building = "fort", target = id, count = 1 })
		end, { textSize = 11, tooltip = "Queue a level of land fort in this province." })
		if st then
			Kit.button(row, "Build infrastructure", function()
				Net.command("build", { building = "infrastructure", target = st.id, count = 1 })
			end, { textSize = 11 })
		end
	end
end

local dirty = false
function SelectionPanel.refresh()
	dirty = true
end

-- Disbanding needs a second press within three seconds.
function SelectionPanel.requestDisband(ids)
	if #ids == 0 then
		return
	end
	if os.clock() < confirmDisbandUntil then
		confirmDisbandUntil = 0
		Net.command("disband", { divisions = ids })
		Store.setSelection({}, nil)
	else
		confirmDisbandUntil = os.clock() + 3
		SelectionPanel.refresh()
		task.delay(3.05, SelectionPanel.refresh)
	end
end

local function render()
	dirty = false
	Kit.clear(content)
	local sel = Store.selection
	if #sel.divisions > 0 then
		frame.Visible = true
		renderDivisions(sel.divisions)
	elseif sel.province then
		frame.Visible = true
		renderProvince(sel.province)
	else
		frame.Visible = false
		SelectionPanel.awaitingMoveTarget = false
	end
end

function SelectionPanel.init(parent: Instance)
	frame = Kit.make("Frame", {
		Name = "Selection", BackgroundColor3 = T.panel, BackgroundTransparency = 0.05, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 60, 1, -8), Size = UDim2.new(0, 560, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, Visible = false, Parent = parent,
	})
	Kit.corner(frame, 8)
	Kit.stroke(frame, T.border)
	Kit.padding(frame, 8, 10)
	content = Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = frame,
	})
	Kit.vlist(content, 4)
	Store.on("selection", function()
		confirmDisbandUntil = 0
		render()
	end)
	local last = 0
	Store.on("divisions", function()
		if os.clock() - last > 0.5 then
			last = os.clock()
			dirty = true
		end
	end)
	Store.on("global", SelectionPanel.refresh)
	game:GetService("RunService").Heartbeat:Connect(function()
		if dirty then
			render()
		end
	end)
end

return SelectionPanel
