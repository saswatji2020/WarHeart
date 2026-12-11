--[[
	Agenda: the national agenda tree, shown as branches.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Agendas = require(Shared.Data.Agendas)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local BRANCHES = {
	{ name = "Industry", from = 0, to = 1 },
	{ name = "Army", from = 2, to = 3 },
	{ name = "Politics", from = 4, to = 5 },
}

local function names(ids)
	local out = {}
	for _, id in ids or {} do
		local a = Agendas.byId[id]
		table.insert(out, a and a.name or id)
	end
	return table.concat(out, ", ")
end

local function build(content)
	local me = Store.me
	local cur = me.agenda.current
	local box = Kit.box(content)
	if cur then
		local a = Agendas.byId[cur.id]
		Kit.label(box, string.format("Working on <b>%s</b>", a.name))
		Kit.bar(box, cur.progress / a.days, T.gold, 8)
		Kit.small(box, string.format("%d of %d days. %s", math.floor(cur.progress), a.days, a.desc or ""))
		Kit.button(box, "Cancel agenda", function()
			Net.command("cancelAgenda", {})
		end, { tooltip = "Progress is kept if you return to it later." })
	else
		Kit.label(box, Kit.colorText("No agenda in progress. Pick one below.", T.warn))
	end

	local all = Agendas.forNation(me.tag)
	local function render(title, list)
		table.sort(list, function(a, b)
			if a.y ~= b.y then
				return a.y < b.y
			end
			return a.x < b.x
		end)
		Kit.title(content, title)
		local section = Kit.box(content)
		for _, a in list do
			local done = me.agenda.done[a.id] == true
			local current = cur and cur.id == a.id
			local avail = me.agendaAvailability[a.id]
			local prefix = if done then "✓ " elseif current then "▶ " elseif avail == true then "○ " else "· "
			local partial = me.agenda.partial[a.id]
			local right = if done then "done" elseif current then "in progress"
				else string.format("%d days", a.days)
			if partial and not current and not done then
				right = string.format("%d/%d days", math.floor(partial), a.days)
			end
			local tip = string.format("<b>%s</b>\n%s", a.name, a.desc or "")
			if #a.prereqs > 0 then
				tip ..= "\nRequires: " .. names(a.prereqs)
			end
			if a.prereqsAny then
				tip ..= "\nRequires one of: " .. names(a.prereqsAny)
			end
			if a.exclusive then
				tip ..= "\nExcludes: " .. names(a.exclusive)
			end
			if not done and not current and avail ~= true then
				tip ..= "\n" .. Kit.colorText(tostring(avail), T.bad)
			end
			local indent = string.rep("   ", a.y)
			Kit.item(section, indent .. prefix .. a.name, right,
				if avail == true and not current and not done then function()
					Net.command("agenda", { id = a.id })
				end else nil,
				{
					color = if current then T.accent elseif done then Color3.fromRGB(44, 64, 48) else T.row,
					textColor = if done or current or avail == true then T.text else T.dim,
					tooltip = tip,
					height = 28,
				})
		end
	end
	for _, branch in BRANCHES do
		local list = {}
		for _, a in all do
			if not a.owner and a.x >= branch.from and a.x <= branch.to then
				table.insert(list, a)
			end
		end
		render(branch.name, list)
	end
	local national = {}
	for _, a in all do
		if a.owner == me.tag then
			table.insert(national, a)
		end
	end
	if #national > 0 then
		render(me.adjective .. " agenda", national)
	end
end

return {
	id = "agenda",
	title = "National Agenda",
	build = build,
}
