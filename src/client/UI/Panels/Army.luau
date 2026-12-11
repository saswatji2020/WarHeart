--[[
	Army: armies with generals and automated orders, and land doctrines.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Doctrines = require(Shared.Data.Doctrines)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local ORDERS = {
	{ id = "none", name = "Manual", tip = "No automation: you move the divisions yourself." },
	{ id = "hold", name = "Hold", tip = "Spread along the border or front facing the target, and retake lost ground." },
	{ id = "advance", name = "Advance", tip = "Push into the target's territory, attacking where the odds are good." },
	{ id = "exercise", name = "Exercise", tip = "Train in place: gains experience but uses some equipment." },
}

local function modText(mods): string
	local parts = {}
	for k, v in mods do
		local name = string.gsub(k, "_", " ")
		if math.abs(v) < 1 then
			table.insert(parts, string.format("%s %+d%%", name, math.floor(v * 100 + 0.5)))
		else
			table.insert(parts, string.format("%s %+d", name, v))
		end
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function build(content, state, refresh)
	local me = Store.me
	local sel = Store.selection.divisions

	-- quick actions on the current selection ----------------------------------
	local selBox = Kit.box(content)
	Kit.label(selBox, string.format("<b>%d</b> divisions selected", #sel))
	local row = Kit.row(selBox, 28)
	Kit.button(row, "New army from selection", function()
		Net.command("createArmy", { divisions = sel, name = string.format("%d. Army", #me.armies + 1) })
	end, { enabled = #sel > 0, why = "Select divisions on the map first",
		tooltip = string.format("Up to %d divisions per army.", Config.MAX_DIVISIONS_PER_ARMY) })
	Kit.button(row, "Remove from army", function()
		Net.command("removeFromArmy", { divisions = sel })
	end, { enabled = #sel > 0, why = "Select divisions first" })

	-- armies --------------------------------------------------------------------
	Kit.title(content, string.format("Armies (%d)", #me.armies))
	local enemies, neighbours = {}, {}
	for _, tag in Store.nationOrder do
		local d = me.diplomacy[tag]
		if d and not d.eliminated then
			if d.atWar then
				table.insert(enemies, tag)
			else
				table.insert(neighbours, tag)
			end
		end
	end
	local generals = {}
	for _, g in me.generals do
		generals[g.id] = g
	end
	for _, army in me.armies do
		local box = Kit.box(content)
		local g = generals[army.general]
		local strength, org, n = 0, 0, 0
		for _, id in army.divisions do
			local d = Store.divisions[id]
			if d then
				strength += d.strength
				org += d.org
				n += 1
			end
		end
		Kit.label(box, string.format("<b>%s</b>  %s", army.name,
			Kit.colorText(string.format("%d divisions · str %d%% · org %d%%", #army.divisions,
				if n > 0 then strength // n else 0, if n > 0 then org // n else 0), T.dim)))
		Kit.small(box, if g then string.format("General %s (skill %d, atk %d, def %d)", g.name, g.level, g.attack, g.defense)
			else "No general assigned")

		local orderRow = Kit.row(box, 26)
		for _, o in ORDERS do
			local active = army.order.type == o.id
			Kit.button(orderRow, o.name, function()
				local target = army.order.target or enemies[1]
				Net.command("armyOrder", { army = army.id, order = o.id, target = if target then target else nil })
			end, { color = if active then T.accent else T.button, textSize = 11, tooltip = o.tip })
		end
		if army.order.type == "hold" or army.order.type == "advance" then
			local targets = if army.order.type == "advance" then enemies else table.move(enemies, 1, #enemies, #neighbours + 1, table.clone(neighbours))
			local tRow = Kit.make("Frame", {
				BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = box,
			})
			Kit.make("UIGridLayout", { CellSize = UDim2.new(1 / 3, -4, 0, 24), CellPadding = UDim2.fromOffset(4, 4), Parent = tRow })
			if army.order.type == "hold" then
				Kit.button(tRow, "All borders", function()
					Net.command("armyOrder", { army = army.id, order = "hold" })
				end, { size = UDim2.fromScale(1, 1), textSize = 11,
					color = if not army.order.target then T.accent else T.button })
			end
			for _, tag in targets do
				Kit.button(tRow, "vs " .. Store.nationName(tag), function()
					Net.command("armyOrder", { army = army.id, order = army.order.type, target = tag })
				end, { size = UDim2.fromScale(1, 1), textSize = 11,
					color = if army.order.target == tag then T.accent else T.button })
			end
		end
		local actions = Kit.row(box, 26)
		Kit.button(actions, "Select", function()
			Store.setSelection(table.clone(army.divisions), nil)
		end, { textSize = 11 })
		Kit.button(actions, "Add selected", function()
			Net.command("addToArmy", { army = army.id, divisions = sel })
		end, { textSize = 11, enabled = #sel > 0, why = "Select divisions first" })
		Kit.button(actions, "Next general", function()
			local ids = {}
			for _, gg in me.generals do
				table.insert(ids, gg.id)
			end
			table.sort(ids)
			local i = table.find(ids, army.general) or 0
			local nextId = ids[(i % math.max(1, #ids)) + 1]
			Net.command("armyGeneral", { army = army.id, general = nextId })
		end, { textSize = 11, enabled = #me.generals > 0 })
		Kit.button(actions, "Disband", function()
			Net.command("disbandArmy", { army = army.id })
		end, { textSize = 11, color = Color3.fromRGB(110, 50, 45), tooltip = "Divisions stay; only the army is dissolved." })
	end

	-- doctrine ------------------------------------------------------------------
	Kit.title(content, "Land doctrine")
	Kit.small(content, string.format("Army experience: %d. A nation follows one school; switching schools forfeits bought tiers.",
		math.floor(me.armyXP)))
	for _, school in Doctrines.schools do
		local box = Kit.box(content)
		local mine = me.doctrine.school == school.id
		Kit.label(box, string.format("<b>%s</b>%s", school.name, if mine then Kit.colorText("  (current)", T.good) else ""))
		Kit.small(box, school.desc)
		for i, tier in school.tiers do
			local owned = mine and me.doctrine.tier >= i
			Kit.small(box, string.format("%s %s: %s", if owned then "✓" else tostring(i) .. ".", tier.name, modText(tier.modifiers)),
				{ TextColor3 = if owned then T.good else T.dim })
		end
		local cost = me.doctrineCosts[school.id]
		local ok = type(cost) == "number" and me.armyXP >= cost
		Kit.button(box, if type(cost) == "number" then string.format("Adopt next tier (%d XP)", cost) else tostring(cost), function()
			Net.command("doctrine", { school = school.id })
		end, { enabled = ok, why = if type(cost) == "number" then "Not enough army experience" else tostring(cost) })
	end

	-- generals ------------------------------------------------------------------
	Kit.title(content, "Generals")
	local gbox = Kit.box(content)
	for _, g in me.generals do
		Kit.small(gbox, string.format("<b>%s</b> · skill %d · attack %d · defence %d · logistics %d", g.name, g.level,
			g.attack, g.defense, g.logistics))
	end
	local _ = state
	local _ = refresh
end

return {
	id = "army",
	title = "Army",
	build = build,
	watchSelection = true,
}
