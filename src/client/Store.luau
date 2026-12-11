--[[
	Store: the client's picture of the campaign, rebuilt from server updates.

	Everything the UI and the map read lives here. Topics fire when the
	matching part changes:
	  static, provinces, states, divisions, global, clock, session, nation,
	  events, selection, mapMode, supply, reset
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Views = require(Shared.Sim.Views)
local Signal = require(script.Parent.Signal)

local Store = {
	ready = false,
	static = nil,
	provinces = {}, -- id -> { id, col, row, x, z, terrain, state, vp, name, neighbors, owner, controller, fort }
	states = {}, -- id -> static + dynamic fields
	airZones = {},
	nations = {}, -- tag -> static identity + latest summary
	nationOrder = {},
	divisions = {}, -- id -> { id, nation, location, next, progress, strength, org, flags, army, name, template }
	battles = {}, -- province id -> battle summary
	wars = {},
	factions = {},
	air = {},
	news = {},
	tension = 0,
	gameOver = false,
	clock = { day = 0, hour = 0, speed = 2, paused = true, phase = "lobby" },
	session = { phase = "lobby", hostId = 0, players = {} },
	userId = 0,
	me = nil, -- own nation detail
	myTag = nil,
	selection = { divisions = {}, province = nil },
	mapMode = "political",
	supply = nil,
	deltaSeq = 0,
}

local topics = {}
function Store.on(topic: string, fn)
	topics[topic] = topics[topic] or Signal.new()
	return topics[topic]:Connect(fn)
end

function Store.fire(topic: string, ...)
	local s = topics[topic]
	if s then
		s:Fire(...)
	end
end

---------------------------------------------------------------------------
-- Applying server data
---------------------------------------------------------------------------

function Store.applyStatic(static)
	Store.static = static
	Store.provinces = Views.unpackProvinces(static)
	Store.states = {}
	for i, st in static.states do
		Store.states[i] = {
			id = st.id, name = st.name, capital = st.capital, provinces = st.provinces, airZone = st.airZone,
			owner = nil, civ = 0, mil = 0, refinery = 0, infra = 0, slots = 0,
			resources = { steel = 0, oil = 0, rubber = 0 }, cores = {}, pop = 0,
		}
	end
	Store.airZones = static.airZones
	Store.nations = {}
	Store.nationOrder = {}
	for i, n in static.nations do
		local entry = table.clone(n)
		entry.index = i
		Store.nations[n.tag] = entry
		Store.nationOrder[i] = n.tag
	end
	Store.divisions = {}
	Store.fire("static")
end

local function tagAt(index: number): string?
	return Store.nationOrder[index]
end

function Store.applyDelta(delta)
	if delta.seq and not delta.full and delta.seq <= Store.deltaSeq then
		return -- older than what we already have
	end
	if delta.seq then
		Store.deltaSeq = delta.seq
	end
	if delta.full then
		Store.divisions = {}
	end
	local changedProv = {}
	for _, rec in delta.provinces do
		local p = Store.provinces[rec[1]]
		if p then
			p.owner = tagAt(rec[2])
			p.controller = tagAt(rec[3])
			p.fort = rec[4]
			table.insert(changedProv, p.id)
		end
	end
	local changedStates = {}
	for _, rec in delta.states do
		local st = Store.states[rec[1]]
		if st then
			st.owner = tagAt(rec[2])
			st.civ, st.mil, st.refinery, st.infra, st.slots = rec[3], rec[4], rec[5], rec[6], rec[7]
			st.resources = { steel = rec[8], oil = rec[9], rubber = rec[10] }
			st.cores = {}
			for tag in string.gmatch(rec[11], "[^,]+") do
				st.cores[tag] = true
			end
			st.pop = rec[12]
			table.insert(changedStates, st.id)
		end
	end
	for _, rec in delta.divisions do
		Store.divisions[rec[1]] = {
			id = rec[1], nation = tagAt(rec[2]), location = rec[3], next = rec[4], progress = rec[5],
			strength = rec[6], org = rec[7], flags = rec[8], army = rec[9], name = rec[10], template = rec[11],
		}
	end
	local removedSelected = false
	for _, id in delta.removed do
		Store.divisions[id] = nil
		local i = table.find(Store.selection.divisions, id)
		if i then
			table.remove(Store.selection.divisions, i)
			removedSelected = true
		end
	end
	if #changedProv > 0 then
		Store.fire("provinces", changedProv)
	end
	if #changedStates > 0 then
		Store.fire("states", changedStates)
	end
	if #delta.divisions > 0 or #delta.removed > 0 or delta.full then
		Store.fire("divisions")
	end
	if removedSelected then
		Store.fire("selection")
	end
end

function Store.applyGlobal(g)
	for _, n in g.nations do
		local entry = Store.nations[n.tag]
		if entry then
			for k, v in n do
				entry[k] = v
			end
		end
	end
	Store.wars = g.wars
	Store.factions = g.factions
	Store.battles = {}
	for _, b in g.battles do
		Store.battles[b.prov] = b
	end
	Store.air = g.air
	Store.news = g.news
	Store.tension = g.tension
	Store.gameOver = g.gameOver
	Store.fire("global")
end

function Store.applyNation(detail)
	Store.me = detail or nil
	Store.myTag = if detail then detail.tag else nil
	Store.fire("nation")
end

function Store.applySession(session)
	Store.session = session
	Store.myTag = nil
	for _, p in session.players do
		if p.userId == Store.userId and p.tag then
			Store.myTag = p.tag
		end
	end
	Store.fire("session")
end

function Store.applyClock(clock)
	Store.clock = clock
	Store.fire("clock")
end

---------------------------------------------------------------------------
-- Helpers used across the UI
---------------------------------------------------------------------------

function Store.isHost(): boolean
	return Store.session.hostId == Store.userId
end

function Store.nation(tag: string?)
	return tag and Store.nations[tag] or nil
end

function Store.nationName(tag: string?): string
	local n = Store.nation(tag)
	return n and n.name or (tag or "?")
end

function Store.color(tag: string?): Color3
	local n = Store.nation(tag)
	if not n then
		return Color3.fromRGB(90, 90, 90)
	end
	return Color3.fromRGB(n.color[1], n.color[2], n.color[3])
end

function Store.factionOf(tag: string?)
	local n = Store.nation(tag)
	if not n or not n.faction or n.faction == 0 then
		return nil
	end
	for _, f in Store.factions do
		if f.id == n.faction then
			return f
		end
	end
	return nil
end

function Store.atWarWith(a: string?, b: string?): boolean
	if not a or not b or a == b then
		return false
	end
	for _, w in Store.wars do
		local aAtt, aDef = table.find(w.attackers, a), table.find(w.defenders, a)
		local bAtt, bDef = table.find(w.attackers, b), table.find(w.defenders, b)
		if (aAtt and bDef) or (aDef and bAtt) then
			return true
		end
	end
	return false
end

function Store.alliedWith(a: string?, b: string?): boolean
	if not a or not b then
		return false
	end
	if a == b then
		return true
	end
	local fa, fb = Store.factionOf(a), Store.factionOf(b)
	if fa and fb and fa.id == fb.id then
		return true
	end
	for _, w in Store.wars do
		if (table.find(w.attackers, a) and table.find(w.attackers, b))
			or (table.find(w.defenders, a) and table.find(w.defenders, b)) then
			return true
		end
	end
	return false
end

function Store.divisionsAt(provId: number)
	local out = {}
	for _, d in Store.divisions do
		if d.location == provId then
			table.insert(out, d)
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

function Store.myDivisions()
	local out = {}
	for _, d in Store.divisions do
		if d.nation == Store.myTag then
			table.insert(out, d)
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

function Store.setSelection(divisions, province: number?)
	Store.selection = { divisions = divisions or {}, province = province }
	Store.fire("selection")
end

function Store.setMapMode(mode: string)
	if Store.mapMode ~= mode then
		Store.mapMode = mode
		Store.fire("mapMode")
	end
end

return Store
