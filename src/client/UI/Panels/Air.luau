--[[
	Air: air wings, their bases and missions over air zones.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Equipment = require(Shared.Data.Equipment)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local MISSION_NAMES = { idle = "Idle", superiority = "Air superiority", cas = "Close air support" }

local function zoneName(id: number): string
	local z = Store.airZones[id]
	return z and z.name or ("Zone " .. id)
end

local function supText(zoneId: number): string
	for _, a in Store.air do
		if a.zone == zoneId then
			local mine = a.sup[Store.myTag]
			if mine then
				return string.format("our superiority %s", Kit.pct(mine))
			end
		end
	end
	return "contested: none"
end

local function build(content, state, refresh)
	local me = Store.me

	-- create ------------------------------------------------------------------
	Kit.title(content, "New air wing")
	local cap = Store.provinces[Store.nation(me.tag).capital or 0]
	local selProv = Store.selection.province and Store.provinces[Store.selection.province]
	local baseState = if selProv and Store.states[selProv.state] and Store.states[selProv.state].owner == me.tag
		then selProv.state
		else (cap and cap.state)
	local box = Kit.box(content)
	Kit.small(box, string.format("Wings form from up to %d aircraft in the stockpile (at least 10) and are based in <b>%s</b>. Click one of your provinces to choose another base.",
		Config.AIR_WING_SIZE, baseState and Store.states[baseState].name or "?"))
	local row = Kit.row(box, 28)
	for _, arch in { "fighter", "cas" } do
		for _, eq in Equipment.byArchetype[arch] or {} do
			local have = math.floor(me.stockpile[eq.id] or 0)
			if have > 0 then
				Kit.button(row, string.format("%s (%d)", eq.name, have), function()
					Net.command("createWing", { equipment = eq.id, state = baseState })
				end, { enabled = have >= 10 and baseState ~= nil, why = "Need at least 10 aircraft", textSize = 11 })
			end
		end
	end
	if #row:GetChildren() <= 1 then
		Kit.small(box, Kit.colorText("No aircraft in the stockpile. Produce fighters or ground attack planes first.", T.warn))
	end

	-- wings -------------------------------------------------------------------
	Kit.title(content, string.format("Air wings (%d)", #me.airWings))
	for _, w in me.airWings do
		local eq = Equipment.byId[w.equipment]
		local wbox = Kit.box(content)
		local st = Store.states[w.baseState]
		Kit.label(wbox, string.format("<b>%s</b> · %d planes · based in %s", eq and eq.name or w.equipment, w.planes,
			st and st.name or "?"))
		Kit.small(wbox, string.format("%s over %s (%s) · kills %d", MISSION_NAMES[w.mission] or w.mission,
			zoneName(w.zone), supText(w.zone), w.kills or 0))
		local mrow = Kit.row(wbox, 26)
		for _, m in { "idle", "superiority", "cas" } do
			Kit.button(mrow, MISSION_NAMES[m], function()
				Net.command("wingMission", { wing = w.id, mission = m, zone = w.zone })
			end, {
				textSize = 11, color = if w.mission == m then T.accent else T.button,
				enabled = not (m == "cas" and eq and eq.archetype == "fighter"),
				why = "Fighters cannot fly ground support",
			})
		end
		-- zones in range: the base zone and its neighbours
		local baseZone = st and Store.airZones[st.airZone]
		if baseZone then
			local zones = { baseZone.id }
			for _, z in baseZone.neighbors do
				table.insert(zones, z)
			end
			local zgrid = Kit.make("Frame", {
				BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = wbox,
			})
			Kit.make("UIGridLayout", { CellSize = UDim2.new(0.5, -3, 0, 24), CellPadding = UDim2.fromOffset(4, 4), Parent = zgrid })
			for _, z in zones do
				Kit.button(zgrid, zoneName(z), function()
					Net.command("wingMission", { wing = w.id, mission = w.mission, zone = z })
				end, { size = UDim2.fromScale(1, 1), textSize = 10, color = if w.zone == z then T.accent else T.button })
			end
		end
		local arow = Kit.row(wbox, 26)
		Kit.button(arow, "Rebase to selected", function()
			Net.command("rebaseWing", { wing = w.id, state = baseState })
		end, { textSize = 11, enabled = baseState ~= nil and baseState ~= w.baseState, why = "Select one of your provinces" })
		Kit.button(arow, "Disband", function()
			Net.command("disbandWing", { wing = w.id })
		end, { textSize = 11, color = Color3.fromRGB(110, 50, 45), tooltip = "Planes return to the stockpile." })
	end
	local _ = state
	local _ = refresh
end

return {
	id = "air",
	title = "Air Force",
	build = build,
	watchSelection = true,
}
