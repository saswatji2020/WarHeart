--[[
	Politics: government overview, laws, advisors and decisions.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Laws = require(Shared.Data.Laws)
local Advisors = require(Shared.Data.Advisors)
local Decisions = require(Shared.Data.Decisions)
local Ideologies = require(Shared.Data.Ideologies)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local function modifierText(mods): string
	if not mods then
		return ""
	end
	local parts = {}
	for k, v in mods do
		local name = string.gsub(k, "_", " ")
		table.insert(parts, string.format("%s %+d%%", name, math.floor(v * 100 + 0.5)))
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function build(content, state)
	local me = Store.me
	local ideology = Ideologies[me.ideology]

	-- overview ---------------------------------------------------------------
	local head = Kit.box(content)
	Kit.title(head, me.name)
	Kit.label(head, string.format("Led by <b>%s</b> · %s", me.leader, ideology and ideology.name or me.ideology))
	if ideology and ideology.desc then
		Kit.small(head, ideology.desc)
	end
	Kit.stat(head, "Political capital", string.format("%d  (%+.2f/day)", math.floor(me.pc), me.pcGain))
	Kit.stat(head, "Stability", Kit.pct(me.stability), {
		color = if me.stability < 0.4 then T.bad else T.text,
		tooltip = "Affects factory output, political capital and how much the people tolerate war.",
	})
	Kit.stat(head, "War resolve", Kit.pct(me.warSupport), {
		tooltip = "Needed for harsher laws. Defensive wars raise it; offensive wars by peaceful ideologies lower it.",
	})
	Kit.stat(head, "Surrender progress", string.format("%s of %s", Kit.pct(me.surrender), Kit.pct(me.surrenderLimit)), {
		color = if me.surrender > me.surrenderLimit * 0.6 then T.bad else T.text,
		tooltip = "When enough of your victory points are held by enemies you capitulate.",
	})
	if #me.spirits > 0 then
		local parts = {}
		for _, s in me.spirits do
			table.insert(parts, string.format("%s %+d%%", string.gsub(s.key, "_", " "), math.floor(s.value * 100 + 0.5)))
		end
		Kit.small(head, "National spirit: " .. table.concat(parts, ", "))
	end

	-- laws -------------------------------------------------------------------
	Kit.title(content, "Laws")
	Kit.small(content, string.format("Changing a law costs %d political capital.", Config.LAW_CHANGE_COST))
	for _, cat in Laws.CATEGORIES do
		local box = Kit.box(content)
		local current = me.laws[cat.id]
		Kit.label(box, string.format("<b>%s</b>", cat.name))
		for _, law in Laws.byCategory[cat.id] do
			local isCurrent = law.id == current
			local avail = me.lawAvailability[law.id]
			local mods = modifierText(law.modifiers)
			local tip = string.format("<b>%s</b>\n%s%s", law.name, law.desc or "", if mods ~= "" then "\n" .. mods else "")
			if not isCurrent and avail ~= true then
				tip ..= "\n" .. Kit.colorText(tostring(avail), T.bad)
			end
			Kit.item(box, (if isCurrent then "● " else "○ ") .. law.name, if isCurrent then "current" else nil,
				if isCurrent or avail ~= true then nil else function()
					Net.command("law", { id = law.id })
				end,
				{
					color = if isCurrent then T.accent else T.row,
					textColor = if isCurrent or avail == true then T.text else T.dim,
					tooltip = tip,
					height = 26,
				})
		end
	end

	-- advisors ---------------------------------------------------------------
	Kit.title(content, "Advisors")
	Kit.small(content, string.format("Hiring costs %d political capital. Political slots: %d, high command slots: %d.",
		Config.ADVISOR_COST, Config.MAX_POLITICAL_ADVISORS, Config.MAX_MILITARY_ADVISORS))
	local hired = Kit.box(content)
	if #me.advisors == 0 then
		Kit.small(hired, "No advisors hired.")
	end
	for _, id in me.advisors do
		local a = Advisors.byId[id]
		if a then
			local row = Kit.row(hired, 28)
			Kit.label(row, string.format("<b>%s</b>  %s", a.name, Kit.colorText(a.desc, T.dim)),
				{ Size = UDim2.new(1, -70, 1, 0), AutomaticSize = Enum.AutomaticSize.None })
			Kit.button(row, "Dismiss", function()
				Net.command("fire", { id = id })
			end, { size = UDim2.fromOffset(64, 24), textSize = 11 })
		end
	end
	for _, slot in { "political", "military" } do
		local box = Kit.box(content)
		Kit.label(box, if slot == "political" then "<b>Political advisors</b>" else "<b>High command</b>")
		for _, a in Advisors.list do
			if a.slot == slot and not table.find(me.advisors, a.id) then
				local avail = me.advisorAvailability[a.id]
				Kit.item(box, a.name, a.desc, if avail == true then function()
					Net.command("hire", { id = a.id })
				end else nil, {
					textColor = if avail == true then T.text else T.dim,
					tooltip = if avail == true then "Hire for " .. Config.ADVISOR_COST .. " political capital"
						else Kit.colorText(tostring(avail), T.bad),
					height = 26,
				})
			end
		end
	end

	-- decisions --------------------------------------------------------------
	Kit.title(content, "Decisions")
	local dbox = Kit.box(content)
	for _, d in Decisions.list do
		local avail = me.decisionAvailability[d.id]
		local ready = me.decisionCooldowns[d.id]
		local right = string.format("%d PC", d.cost)
		if ready and ready > Store.clock.day then
			right = string.format("ready in %dd", ready - Store.clock.day)
		end
		Kit.item(dbox, d.name, right, if avail == true then function()
			Net.command("decision", { id = d.id })
		end else nil, {
			textColor = if avail == true then T.text else T.dim,
			tooltip = string.format("<b>%s</b>\n%s\nCost %d PC, cooldown %d days%s", d.name, d.desc, d.cost, d.cooldown,
				if avail ~= true then "\n" .. Kit.colorText(tostring(avail), T.bad) else ""),
			height = 28,
		})
	end
	local _ = state
end

return {
	id = "politics",
	title = "Politics",
	build = build,
}
