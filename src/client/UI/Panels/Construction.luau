--[[
	Construction: queue buildings in your states (forts in a selected province).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Buildings = require(Shared.Data.Buildings)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local function targetName(entry): string
	local b = Buildings[entry.building]
	if b.scope == "province" then
		local p = Store.provinces[entry.target]
		local st = p and Store.states[p.state]
		return string.format("%s (%s)", p and p.name or ("province " .. tostring(entry.target)), st and st.name or "?")
	end
	local st = Store.states[entry.target]
	return st and st.name or "?"
end

local function build(content, state, refresh)
	local me = Store.me
	state.building = state.building or "civilian_factory"
	local eco = me.economy

	Kit.small(content, string.format("%d civilian factories are free to build (%d total). Each project uses up to %d factories, %d construction points per factory per day.",
		eco.availableCivs, eco.civTotal, Config.MAX_FACTORIES_PER_PROJECT, Config.CONSTRUCTION_PER_FACTORY))

	local tabs = {}
	for _, id in Buildings.ORDER do
		table.insert(tabs, { id = id, name = Buildings[id].short })
	end
	Kit.tabs(content, tabs, state.building, function(id)
		state.building = id
		refresh()
	end)
	local b = Buildings[state.building]
	local unlocked = b.unlock == nil or me.research.done[b.unlock] == true
	local info = Kit.box(content)
	Kit.label(info, string.format("<b>%s</b> · %d points", b.name, b.cost))
	Kit.small(info, b.desc)
	if not unlocked then
		Kit.label(info, Kit.colorText("Requires research first.", T.bad))
	end

	-- queued counts per target
	local queued = {}
	for _, e in me.construction do
		local key = e.building .. ":" .. tostring(e.target)
		queued[key] = (queued[key] or 0) + 1
		if Buildings[e.building].slot then
			queued["slot:" .. tostring(e.target)] = (queued["slot:" .. tostring(e.target)] or 0) + 1
		end
	end

	if b.scope == "province" then
		local pid = Store.selection.province
		local p = pid and Store.provinces[pid]
		local box = Kit.box(content)
		if p and p.owner == me.tag and p.controller == me.tag then
			local q = queued[b.id .. ":" .. tostring(p.id)] or 0
			Kit.label(box, string.format("Selected: <b>%s</b> · fort level %d%s", p.name or ("province " .. p.id),
				p.fort or 0, if q > 0 then string.format(" (+%d queued)", q) else ""))
			Kit.button(box, "Build fort here", function()
				Net.command("build", { building = b.id, target = p.id, count = 1 })
			end, { enabled = unlocked and (p.fort or 0) + q < (b.max or Config.MAX_FORT), why = "Already at maximum" })
		else
			Kit.small(box, "Click one of your provinces on the map to fortify it. Forts are best on borders and chokepoints.")
		end
	else
		local states = {}
		for _, st in Store.states do
			if st.owner == me.tag then
				table.insert(states, st)
			end
		end
		table.sort(states, function(a, c)
			local ca, cc = a.cores[me.tag] == true, c.cores[me.tag] == true
			if ca ~= cc then
				return ca
			end
			local fa = a.slots - (a.civ + a.mil + a.refinery)
			local fc = c.slots - (c.civ + c.mil + c.refinery)
			if fa ~= fc then
				return fa > fc
			end
			return a.name < c.name
		end)
		local box = Kit.box(content)
		for _, st in states do
			local used = st.civ + st.mil + st.refinery
			local q = queued["slot:" .. tostring(st.id)] or 0
			local qi = queued["infrastructure:" .. tostring(st.id)] or 0
			local canBuild, right
			if b.id == "infrastructure" then
				canBuild = st.infra + qi < (b.max or Config.MAX_INFRA)
				right = string.format("infra %d/%d%s", st.infra, b.max or Config.MAX_INFRA, if qi > 0 then " +" .. qi else "")
			else
				canBuild = used + q < st.slots
				right = string.format("%d/%d slots%s", used, st.slots, if q > 0 then " +" .. q else "")
			end
			canBuild = canBuild and unlocked
			local row = Kit.row(box, 28)
			Kit.label(row, string.format("<b>%s</b>%s  %s", st.name,
				if st.cores[me.tag] then "" else Kit.colorText(" (occupied)", T.warn),
				Kit.colorText(string.format("C%d M%d R%d I%d", st.civ, st.mil, st.refinery, st.infra), T.dim)),
				{ Size = UDim2.new(1, -170, 1, 0), AutomaticSize = Enum.AutomaticSize.None, TextSize = 13 })
			Kit.label(row, right, { Size = UDim2.fromOffset(90, 28), AutomaticSize = Enum.AutomaticSize.None,
				TextSize = 11, TextColor3 = T.dim })
			Kit.button(row, "Build", function()
				Net.command("build", { building = b.id, target = st.id, count = 1 })
			end, { enabled = canBuild, why = if unlocked then "No free space" else "Not researched",
				size = UDim2.fromOffset(60, 24), textSize = 11 })
		end
	end

	-- queue ------------------------------------------------------------------
	Kit.title(content, string.format("Queue (%d)", #me.construction))
	local qbox = Kit.box(content)
	if #me.construction == 0 then
		Kit.small(qbox, "Nothing under construction.")
	end
	for i, e in me.construction do
		local bb = Buildings[e.building]
		local row = Kit.row(qbox, 34)
		local mid = Kit.make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -96, 1, 0), Parent = row })
		Kit.vlist(mid, 2)
		Kit.label(mid, string.format("<b>%s</b> - %s  %s", bb.short, targetName(e),
			Kit.colorText(string.format("%d factories", e.factories or 0), T.dim)), { TextSize = 12 })
		Kit.bar(mid, e.progress / math.max(1, e.cost), if (e.factories or 0) > 0 then T.gold else T.dim, 5)
		Kit.button(row, "▲", function()
			Net.command("moveBuild", { id = e.id, dir = -1 })
		end, { size = UDim2.fromOffset(26, 24), enabled = i > 1, textSize = 11 })
		Kit.button(row, "▼", function()
			Net.command("moveBuild", { id = e.id, dir = 1 })
		end, { size = UDim2.fromOffset(26, 24), enabled = i < #me.construction, textSize = 11 })
		Kit.button(row, "X", function()
			Net.command("cancelBuild", { id = e.id })
		end, { size = UDim2.fromOffset(26, 24), color = Color3.fromRGB(120, 50, 45), textSize = 11 })
	end
end

return {
	id = "construction",
	title = "Construction",
	build = build,
	watchSelection = true,
}
