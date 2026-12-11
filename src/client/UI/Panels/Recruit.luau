--[[
	Recruit: division templates, the designer and the recruitment queue.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Battalions = require(Shared.Data.Battalions)
local Equipment = require(Shared.Data.Equipment)
local Military = require(Shared.Sim.Military)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local function composition(line, support): string
	local counts, orderList = {}, {}
	for _, id in line do
		if not counts[id] then
			table.insert(orderList, id)
		end
		counts[id] = (counts[id] or 0) + 1
	end
	local parts = {}
	for _, id in orderList do
		local b = Battalions.byId[id]
		table.insert(parts, string.format("%d %s", counts[id], b and b.short or id))
	end
	local sup = {}
	for _, id in support do
		local b = Battalions.byId[id]
		table.insert(sup, b and b.short or id)
	end
	local text = table.concat(parts, " · ")
	if #sup > 0 then
		text ..= "  +  " .. table.concat(sup, ", ")
	end
	return text
end

local function needsText(needs): string
	local parts = {}
	for arch, n in needs do
		table.insert(parts, string.format("%d %s", n, Equipment.ARCHETYPE_NAMES[arch] or arch))
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function summary(line, support)
	local needs, manpower, training, width = {}, 0, 0, 0
	local soft, hard, def, brk, org, orgN, speed = 0, 0, 0, 0, 0, 0, math.huge
	for _, list in { line, support } do
		for _, id in list do
			local b = Battalions.byId[id]
			if b then
				for arch, n in b.needs do
					needs[arch] = (needs[arch] or 0) + n
				end
				manpower += b.manpower or 0
				training = math.max(training, b.training or 0)
				width += b.width or 0
				soft += b.soft or 0
				hard += b.hard or 0
				def += b.defense or 0
				brk += b.breakthrough or 0
				if b.org then
					org += b.org
					orgN += 1
				end
				if b.kind == "line" and b.speed then
					speed = math.min(speed, b.speed)
				end
			end
		end
	end
	return {
		needs = needs, manpower = manpower, training = training, width = width, soft = soft, hard = hard,
		defense = def, breakthrough = brk, org = if orgN > 0 then org / orgN else 0,
		speed = if speed == math.huge then 0 else speed,
	}
end

local function designer(content, state, refresh, me)
	local d = state.design
	local box = Kit.box(content, { BackgroundColor3 = Color3.fromRGB(46, 42, 36) })
	Kit.title(box, if d.id then "Edit division template" else "New division template")
	local name = Kit.textbox(box, d.name, "Template name")
	name:GetPropertyChangedSignal("Text"):Connect(function()
		d.name = name.Text
	end)
	local s = summary(d.line, d.support)
	Kit.label(box, string.format("<b>%s</b>", composition(d.line, d.support)))
	Kit.small(box, string.format("Width %d · manpower %s · training %d days · speed %.1f km/h",
		s.width, Kit.num(s.manpower), s.training, s.speed))
	Kit.small(box, string.format("Soft attack %d · hard attack %d · defence %d · breakthrough %d · organisation %d",
		s.soft, s.hard, s.defense, s.breakthrough, s.org))
	Kit.small(box, "Needs: " .. needsText(s.needs))

	local function listEditor(title: string, kind: string, list, max: number)
		Kit.label(box, string.format("<b>%s</b> (%d/%d)", title, #list, max))
		local current = Kit.make("Frame", {
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = box,
		})
		Kit.make("UIGridLayout", { CellSize = UDim2.fromOffset(64, 24), CellPadding = UDim2.fromOffset(4, 4), Parent = current })
		for i, id in list do
			local b = Battalions.byId[id]
			Kit.button(current, (b and b.short or id) .. " ×", function()
				table.remove(list, i)
				refresh()
			end, { size = UDim2.fromScale(1, 1), textSize = 11, color = Color3.fromRGB(70, 60, 48),
				tooltip = "Remove " .. (b and b.name or id) })
		end
		local adders = Kit.make("Frame", {
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = box,
		})
		Kit.make("UIGridLayout", { CellSize = UDim2.new(1 / 3, -4, 0, 26), CellPadding = UDim2.fromOffset(4, 4), Parent = adders })
		for _, b in Battalions.list do
			if b.kind == kind then
				local ok = b.unlock == nil or me.research.done[b.unlock] == true
				local dup = kind == "support" and table.find(list, b.id) ~= nil
				Kit.button(adders, "+ " .. b.name, function()
					table.insert(list, b.id)
					refresh()
				end, {
					size = UDim2.fromScale(1, 1), textSize = 11,
					enabled = ok and #list < max and not dup,
					why = if not ok then "Needs research" elseif dup then "Already added" else "Full",
					tooltip = string.format("<b>%s</b>\nNeeds %s\nSoft %d, hard %d, defence %d, breakthrough %d",
						b.name, needsText(b.needs), b.soft or 0, b.hard or 0, b.defense or 0, b.breakthrough or 0),
				})
			end
		end
	end
	listEditor("Line battalions", "line", d.line, Config.MAX_LINE_BATTALIONS)
	listEditor("Support companies", "support", d.support, Config.MAX_SUPPORT_COMPANIES)

	local old = nil
	if d.id then
		for _, tpl in me.templates do
			if tpl.id == d.id then
				old = tpl
			end
		end
	end
	local cost = Military.templateEditCost(old, d.line, d.support)
	local row = Kit.row(box, 30)
	Kit.button(row, string.format("Save (%d XP)", cost), function()
		if d.id then
			Net.command("editTemplate", { id = d.id, name = d.name, line = d.line, support = d.support })
		else
			Net.command("createTemplate", { name = d.name, line = d.line, support = d.support })
		end
		state.design = nil
		refresh()
	end, {
		enabled = #d.line > 0 and me.armyXP >= cost and #d.name > 0,
		why = if #d.line == 0 then "Add at least one line battalion"
			elseif #d.name == 0 then "Give the template a name"
			else string.format("Needs %d army experience (you have %d)", cost, math.floor(me.armyXP)),
		color = Color3.fromRGB(60, 120, 70),
	})
	Kit.button(row, "Cancel", function()
		state.design = nil
		refresh()
	end)
end

local function build(content, state, refresh)
	local me = Store.me

	local prio = Kit.row(content, 28)
	Kit.label(prio, "Equipment goes first to:", { Size = UDim2.fromOffset(160, 28), AutomaticSize = Enum.AutomaticSize.None })
	for _, mode in { "reinforce", "recruit" } do
		Kit.button(prio, if mode == "reinforce" then "Reinforcing" else "New divisions", function()
			Net.command("recruitPriority", { mode = mode })
		end, { color = if me.recruitPriority == mode then T.accent else T.button, textSize = 12 })
	end

	if state.design then
		designer(content, state, refresh, me)
	end

	Kit.title(content, "Division templates")
	for _, tpl in me.templates do
		local box = Kit.box(content)
		Kit.label(box, string.format("<b>%s</b>", tpl.name))
		Kit.small(box, composition(tpl.line, tpl.support))
		Kit.small(box, string.format("Needs %s · %s manpower · %d days training", needsText(tpl.needs),
			Kit.num(tpl.manpower), tpl.training))
		local row = Kit.row(box, 28)
		Kit.button(row, "Recruit 1", function()
			Net.command("recruit", { template = tpl.id, count = 1 })
		end, { color = Color3.fromRGB(60, 110, 70) })
		Kit.button(row, "Recruit 4", function()
			Net.command("recruit", { template = tpl.id, count = 4 })
		end, { color = Color3.fromRGB(60, 110, 70) })
		Kit.button(row, "Edit", function()
			state.design = { id = tpl.id, name = tpl.name, line = table.clone(tpl.line), support = table.clone(tpl.support) }
			refresh()
		end)
		Kit.button(row, "Copy", function()
			state.design = { name = tpl.name .. " II", line = table.clone(tpl.line), support = table.clone(tpl.support) }
			refresh()
		end)
		Kit.button(row, "Delete", function()
			Net.command("deleteTemplate", { id = tpl.id })
		end, { color = Color3.fromRGB(110, 50, 45), tooltip = "Templates still in use cannot be deleted." })
	end
	Kit.button(content, "+ New template", function()
		state.design = { name = "New Division", line = { "infantry", "infantry", "infantry", "infantry" }, support = {} }
		refresh()
	end, { color = T.accent })

	-- queue ------------------------------------------------------------------
	Kit.title(content, string.format("Training (%d)", #me.recruitQueue))
	local qbox = Kit.box(content)
	if #me.recruitQueue == 0 then
		Kit.small(qbox, "No divisions in training.")
	end
	local byId = {}
	for _, tpl in me.templates do
		byId[tpl.id] = tpl
	end
	for _, e in me.recruitQueue do
		local tpl = byId[e.templateId]
		local eqFill, n = 0, 0
		if tpl then
			for arch, need in tpl.needs do
				local held = 0
				for _, c in (e.equipment and e.equipment[arch]) or {} do
					held += c
				end
				eqFill += math.min(1, held / math.max(1, need))
				n += 1
			end
		end
		eqFill = if n > 0 then eqFill / n else 1
		local mpFill = if tpl then math.min(1, (e.manpower or 0) / math.max(1, tpl.manpower)) else 1
		local row = Kit.row(qbox, 36)
		local mid = Kit.make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -40, 1, 0), Parent = row })
		Kit.vlist(mid, 2)
		Kit.label(mid, string.format("<b>%s</b>  %s", tpl and tpl.name or "?",
			Kit.colorText(string.format("training %d/%d · equipment %s · manpower %s", math.floor(e.progress),
				e.training, Kit.pct(eqFill), Kit.pct(mpFill)), T.dim)), { TextSize = 12 })
		Kit.bar(mid, e.progress / math.max(1, e.training), T.blue, 5)
		Kit.button(row, "X", function()
			Net.command("cancelRecruit", { id = e.id })
		end, { size = UDim2.fromOffset(28, 26), color = Color3.fromRGB(120, 50, 45),
			tooltip = "Cancel: equipment and manpower are returned." })
	end
end

return {
	id = "recruit",
	title = "Recruit & Deploy",
	build = build,
}
