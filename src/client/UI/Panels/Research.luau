--[[
	Research: research slots and the technology list by category.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Technologies = require(Shared.Data.Technologies)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local function build(content, state, refresh)
	local me = Store.me
	state.category = state.category or "infantry"
	local research = me.research

	Kit.small(content, string.format("Year %d. Researching ahead of time costs extra; older technology is cheaper. Speed %s.",
		math.floor(me.year), Kit.pct(me.researchSpeed)))
	local slots = Kit.box(content)
	local free = nil
	for i = 1, research.slots do
		local slot = research.active[i]
		local selected = state.slot == i
		if slot then
			local tech = Technologies.byId[slot.tech]
			local cost = me.techAvailability[slot.tech] and me.techAvailability[slot.tech].cost or tech.cost
			local row = Kit.row(slots, 30)
			Kit.button(row, string.format("%d", i), function()
				state.slot = if selected then nil else i
				refresh()
			end, {
				size = UDim2.fromOffset(28, 26), color = if selected then T.accent else T.button,
				tooltip = "Select this slot, then pick a technology to replace the current one.",
			})
			local mid = Kit.make("Frame", {
				BackgroundTransparency = 1, Size = UDim2.new(1, -110, 1, 0), Parent = row,
			})
			Kit.vlist(mid, 2)
			Kit.label(mid, string.format("<b>%s</b>  %s", tech.name,
				Kit.colorText(string.format("%d/%d days", math.floor(slot.progress), cost), T.dim)), { TextSize = 13 })
			Kit.bar(mid, slot.progress / math.max(1, cost), T.blue, 5)
			Kit.button(row, "Stop", function()
				Net.command("cancelResearch", { slot = i })
			end, { size = UDim2.fromOffset(60, 24), textSize = 11, tooltip = "Progress is kept." })
		else
			free = free or i
			local row = Kit.row(slots, 30)
			Kit.button(row, string.format("%d", i), function()
				state.slot = if selected then nil else i
				refresh()
			end, { size = UDim2.fromOffset(28, 26), color = if selected then T.accent else T.button })
			Kit.label(row, Kit.colorText("Empty slot - choose a technology below", T.warn),
				{ Size = UDim2.new(1, -40, 1, 0), AutomaticSize = Enum.AutomaticSize.None })
		end
	end

	local tabs = {}
	for _, c in Technologies.CATEGORIES do
		table.insert(tabs, { id = c.id, name = c.name })
	end
	Kit.tabs(content, tabs, state.category, function(id)
		state.category = id
		refresh()
	end)

	local list = {}
	for _, tech in Technologies.list do
		if tech.category == state.category then
			table.insert(list, tech)
		end
	end
	table.sort(list, function(a, b)
		if a.year ~= b.year then
			return a.year < b.year
		end
		return a.name < b.name
	end)
	local box = Kit.box(content)
	for _, tech in list do
		local done = research.done[tech.id] == true
		local info = me.techAvailability[tech.id]
		local active = false
		for _, s in research.active do
			if s and s.tech == tech.id then
				active = true
			end
		end
		local ok = info and info.ok == true
		local right = if done then "done" elseif active then "researching"
			else string.format("%d · %d days", tech.year, info and info.cost or tech.cost)
		local tip = string.format("<b>%s</b> (%d)\n%s", tech.name, tech.year, tech.desc or "")
		if tech.prereqs and #tech.prereqs > 0 then
			local names = {}
			for _, p in tech.prereqs do
				table.insert(names, Technologies.byId[p] and Technologies.byId[p].name or p)
			end
			tip ..= "\nRequires: " .. table.concat(names, ", ")
		end
		local partial = research.partial[tech.id]
		if partial then
			tip ..= string.format("\nProgress kept: %d days", math.floor(partial))
		end
		if not done and not active and not ok and info then
			tip ..= "\n" .. Kit.colorText(tostring(info.ok), T.bad)
		end
		Kit.item(box, (if done then "✓ " elseif active then "▶ " else "") .. tech.name, right,
			if ok and not done and not active then function()
				local slot = state.slot or free
				if not slot then
					Store.fire("events", { { kind = "warning", title = "No free slot",
						text = "Select a research slot to replace, or wait for one to finish." } })
					return
				end
				state.slot = nil
				Net.command("research", { slot = slot, tech = tech.id })
			end else nil,
			{
				color = if done then Color3.fromRGB(44, 64, 48) elseif active then T.accent else T.row,
				textColor = if done or active or ok then T.text else T.dim,
				tooltip = tip,
				height = 28,
			})
	end
end

return {
	id = "research",
	title = "Research",
	build = build,
}
