--[[
	Diplomacy: wars, alliances, requests and relations with every nation.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local function tagList(tags): string
	local out = {}
	for _, t in tags do
		table.insert(out, Kit.colorText(Store.nationName(t), Store.color(t):Lerp(Color3.new(1, 1, 1), 0.35)))
	end
	return table.concat(out, ", ")
end

local function build(content, state, refresh)
	local me = Store.me
	local myTag = me.tag

	-- pending requests --------------------------------------------------------
	local hasPending = next(me.pendingInvites) or next(me.pendingJoinRequests) or next(me.pendingAccessRequests)
	if hasPending then
		Kit.title(content, "Requests")
		local box = Kit.box(content)
		for key, inv in me.pendingInvites do
			local fname = "an alliance"
			for _, f in Store.factions do
				if f.id == inv.faction then
					fname = f.name
				end
			end
			local row = Kit.row(box, 28)
			Kit.label(row, string.format("Invitation to join <b>%s</b>", fname),
				{ Size = UDim2.new(1, -150, 1, 0), AutomaticSize = Enum.AutomaticSize.None })
			Kit.button(row, "Accept", function()
				Net.command("respondInvite", { faction = tonumber(key), accept = true })
			end, { size = UDim2.fromOffset(66, 24), color = Color3.fromRGB(60, 120, 70) })
			Kit.button(row, "Decline", function()
				Net.command("respondInvite", { faction = tonumber(key), accept = false })
			end, { size = UDim2.fromOffset(66, 24) })
		end
		for tag in me.pendingJoinRequests do
			local row = Kit.row(box, 28)
			Kit.label(row, string.format("<b>%s</b> asks to join your alliance", Store.nationName(tag)),
				{ Size = UDim2.new(1, -150, 1, 0), AutomaticSize = Enum.AutomaticSize.None })
			Kit.button(row, "Accept", function()
				Net.command("respondJoin", { tag = tag, accept = true })
			end, { size = UDim2.fromOffset(66, 24), color = Color3.fromRGB(60, 120, 70) })
			Kit.button(row, "Decline", function()
				Net.command("respondJoin", { tag = tag, accept = false })
			end, { size = UDim2.fromOffset(66, 24) })
		end
		for tag in me.pendingAccessRequests do
			local row = Kit.row(box, 28)
			Kit.label(row, string.format("<b>%s</b> requests military access", Store.nationName(tag)),
				{ Size = UDim2.new(1, -150, 1, 0), AutomaticSize = Enum.AutomaticSize.None })
			Kit.button(row, "Grant", function()
				Net.command("respondAccess", { tag = tag, accept = true })
			end, { size = UDim2.fromOffset(66, 24), color = Color3.fromRGB(60, 120, 70) })
			Kit.button(row, "Refuse", function()
				Net.command("respondAccess", { tag = tag, accept = false })
			end, { size = UDim2.fromOffset(66, 24) })
		end
	end

	-- war goal being prepared --------------------------------------------------
	if me.justifying then
		local j = me.justifying
		local box = Kit.box(content)
		Kit.label(box, string.format("Justifying a war goal against <b>%s</b>", Store.nationName(j.target)))
		Kit.bar(box, j.progress / math.max(1, j.days), T.bad, 8)
		Kit.small(box, string.format("%d of %d days", math.floor(j.progress), j.days))
		Kit.button(box, "Abandon justification", function()
			Net.command("cancelJustify", {})
		end)
	end

	-- wars --------------------------------------------------------------------
	Kit.title(content, "Wars")
	local warsBox = Kit.box(content)
	if #Store.wars == 0 then
		Kit.small(warsBox, "Varnholt is at peace.")
	end
	for _, w in Store.wars do
		local mine = table.find(w.attackers, myTag) or table.find(w.defenders, myTag)
		Kit.label(warsBox, string.format("<b>%s</b>%s", w.name, if mine then Kit.colorText("  (you are fighting)", T.bad) else ""))
		Kit.small(warsBox, "Attackers: " .. tagList(w.attackers))
		Kit.small(warsBox, "Defenders: " .. tagList(w.defenders))
		if not mine then
			local ok = me.interventions[tostring(w.id)]
			Kit.button(warsBox, string.format("Intervene for the defenders (%d PC)", Config.INTERVENE_COST), function()
				Net.command("intervene", { war = w.id })
			end, {
				enabled = ok == true,
				why = if ok ~= true then tostring(ok) else nil,
				tooltip = if ok == true then "Join this war on the defending side." else nil,
			})
		end
		Kit.spacer(warsBox, 4)
	end

	-- alliance ----------------------------------------------------------------
	Kit.title(content, "Alliance")
	local fBox = Kit.box(content)
	local faction = Store.factionOf(myTag)
	if faction then
		Kit.label(fBox, string.format("<b>%s</b>, led by %s", faction.name, Store.nationName(faction.leader)))
		Kit.small(fBox, "Members: " .. tagList(faction.members))
		Kit.button(fBox, "Leave alliance", function()
			Net.command("leaveFaction", {})
		end, { tooltip = "Leaving while at war is not possible." })
	else
		Kit.small(fBox, "You are not part of an alliance. Majors can found one; minors need 30% world tension.")
		local name = Kit.textbox(fBox, me.adjective .. " Alliance", "Alliance name")
		Kit.button(fBox, string.format("Found alliance (%d PC)", Config.CREATE_FACTION_COST), function()
			Net.command("createFaction", { name = name.Text })
		end)
	end
	for _, f in Store.factions do
		if not faction or f.id ~= faction.id then
			Kit.small(fBox, string.format("<b>%s</b>: %s", f.name, tagList(f.members)))
		end
	end

	-- nations -----------------------------------------------------------------
	Kit.title(content, "Nations")
	for _, tag in Store.nationOrder do
		local d = me.diplomacy[tag]
		local n = Store.nation(tag)
		if d and n and not d.eliminated then
			local status = {}
			if d.atWar then
				table.insert(status, Kit.colorText("WAR", T.bad))
			elseif d.allied then
				table.insert(status, Kit.colorText("ally", T.good))
			end
			if d.wargoal then
				table.insert(status, Kit.colorText("war goal", T.warn))
			end
			if d.guaranteed then
				table.insert(status, "guaranteed")
			end
			if d.guaranteesUs then
				table.insert(status, "guarantees us")
			end
			if n.isPlayer then
				table.insert(status, Kit.colorText("player", T.blue))
			end
			local open = state.selected == tag
			Kit.item(content, string.format("%s  <b>%s</b>  %s", Kit.colorText("■", Store.color(tag)), n.name,
				table.concat(status, " · ")), string.format("opinion %+d", d.opinion), function()
				state.selected = if open then nil else tag
				refresh()
			end, { color = if open then T.panel2 else T.row, height = 30 })
			if open then
				local box = Kit.box(content)
				Kit.small(box, string.format("%s · led by %s · %d divisions · %d civ / %d mil · they think of us: %+d",
					n.ideology, n.leader or "?", n.divisions or 0, n.civ or 0, n.mil or 0, d.theirOpinion))
				local f = Store.factionOf(tag)
				if f then
					Kit.small(box, "Member of " .. f.name)
				end
				local grid = Kit.make("Frame", {
					BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
					Parent = box,
				})
				Kit.make("UIGridLayout", {
					CellSize = UDim2.new(0.5, -3, 0, 28), CellPadding = UDim2.fromOffset(6, 6), Parent = grid,
				})
				local function action(text, cmd, ok, tip)
					Kit.button(grid, text, function()
						Net.command(cmd, { target = tag })
					end, { enabled = ok == true, why = if ok ~= true then tostring(ok) else nil, tooltip = tip,
						size = UDim2.fromScale(1, 1), textSize = 12 })
				end
				action(string.format("Improve relations (%d)", Config.IMPROVE_RELATIONS_COST), "improveRelations",
					if d.atWar then "You are at war" else true, "+15 opinion for political capital.")
				if d.wargoal then
					action("Declare war", "declareWar", d.canDeclare, "Their alliance and guarantors may join the war.")
				else
					action(string.format("Justify war goal (%d)", d.justifyCost), "justify", d.canJustify,
						"Prepare a reason for war. Raises world tension.")
				end
				action(string.format("Guarantee (%d)", Config.GUARANTEE_COST), "guarantee",
					if d.guaranteed then "Already guaranteed" elseif d.atWar then "At war" else true,
					"You will defend them if they are attacked.")
				action(string.format("Request access (%d)", Config.ACCESS_COST), "requestAccess",
					if d.accessToThem then "You already have access" elseif d.atWar then "At war" else true,
					"Lets your armies move through their territory.")
				if faction and faction.leader == myTag and not Store.factionOf(tag) then
					action("Invite to alliance", "invite", if d.atWar then "At war" else true, nil)
				end
				if not faction and f then
					action("Ask to join their alliance", "requestJoin", if d.atWar then "At war" else true, nil)
				end
			end
		end
	end
end

return {
	id = "diplomacy",
	title = "Diplomacy",
	build = build,
}
