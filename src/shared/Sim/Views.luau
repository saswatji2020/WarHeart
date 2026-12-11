--[[
	Views: turns the world into data that is safe and cheap to send to clients.

	Roblox remotes only carry plain arrays and string-keyed dictionaries, so
	everything here is either a sequential array or a table with string keys.

	  Views.static(world)            - map geometry and nation identities (once per player)
	  Views.newNetState()            - per-server cache used to build deltas
	  Views.delta(world, net, full)  - provinces, states and divisions that changed
	  Views.global(world)            - clock-independent shared picture (nations, wars, ...)
	  Views.nationDetail(world, tag) - everything a player sees about their own nation
]]

local Config = require(script.Parent.Parent.Config)
local Agendas = require(script.Parent.Parent.Data.Agendas)
local Laws = require(script.Parent.Parent.Data.Laws)
local Advisors = require(script.Parent.Parent.Data.Advisors)
local Decisions = require(script.Parent.Parent.Data.Decisions)
local Doctrines = require(script.Parent.Parent.Data.Doctrines)
local Technologies = require(script.Parent.Parent.Data.Technologies)
local Relations = require(script.Parent.Relations)
local Research = require(script.Parent.Research)
local Politics = require(script.Parent.Politics)
local Diplomacy = require(script.Parent.Diplomacy)
local Military = require(script.Parent.Military)
local Movement = require(script.Parent.Movement)
local Supply = require(script.Parent.Supply)
local Modifiers = require(script.Parent.Modifiers)
local MapGen = require(script.Parent.MapGen)

local Views = {}

---------------------------------------------------------------------------
-- Generic sanitising copy
---------------------------------------------------------------------------

-- Deep copy that makes a table remote-safe: arrays stay arrays, any other
-- table gets string keys. Keys starting with "_" and functions are dropped.
local function sanitize(v, depth: number?)
	local t = type(v)
	if t ~= "table" then
		if t == "function" or t == "userdata" or t == "thread" then
			return nil
		end
		if t == "number" and (v ~= v or v == math.huge or v == -math.huge) then
			return 0
		end
		return v
	end
	depth = (depth or 0) + 1
	if depth > 12 then
		return nil
	end
	local n = #v
	local isArray = true
	local count = 0
	for k in v do
		count += 1
		if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then
			isArray = false
			break
		end
	end
	if isArray and count == n then
		local out = table.create(n)
		for i = 1, n do
			local c = sanitize(v[i], depth)
			out[i] = if c == nil then false else c
		end
		return out
	end
	local out = {}
	for k, val in v do
		local ks = tostring(k)
		if string.sub(ks, 1, 1) ~= "_" then
			local c = sanitize(val, depth)
			if c ~= nil then
				out[ks] = c
			end
		end
	end
	return out
end
Views.sanitize = sanitize

local function round(x: number, step: number): number
	return math.floor(x / step + 0.5) * step
end

local function nationIndex(world)
	local idx = {}
	for i, tag in world.nationOrder do
		idx[tag] = i
	end
	return idx
end

---------------------------------------------------------------------------
-- Static map
---------------------------------------------------------------------------

function Views.static(world)
	local map = world.map
	local n = #map.provinces
	local col, row, terrain, state, vp, coastal = table.create(n), table.create(n), table.create(n),
		table.create(n), table.create(n), table.create(n)
	local names = {}
	for i, p in map.provinces do
		col[i], row[i], terrain[i], state[i], vp[i] = p.col, p.row, p.terrain, p.state, p.vp
		coastal[i] = p.coastal == true
		if p.name then
			names[tostring(i)] = p.name
		end
	end
	local states = {}
	for i, st in map.states do
		states[i] = {
			id = st.id, name = st.name, capital = st.capital,
			provinces = table.clone(st.provinces), airZone = st.airZone,
		}
	end
	local zones = {}
	for i, z in map.airZones do
		zones[i] = { id = z.id, name = z.name, states = table.clone(z.states), neighbors = table.clone(z.neighbors) }
	end
	local nations = {}
	for i, tag in world.nationOrder do
		local nat = world.nations[tag]
		nations[i] = {
			tag = tag, name = nat.name, adjective = nat.adjective, color = nat.color,
			ideology = nat.ideology, leader = nat.leader, major = nat.major,
		}
	end
	return {
		seed = world.seed,
		width = map.width,
		height = map.height,
		radius = map.radius,
		startYear = Config.START_YEAR,
		provinces = { col = col, row = row, terrain = terrain, state = state, vp = vp, coastal = coastal, names = names },
		states = states,
		airZones = zones,
		nations = nations,
	}
end

-- Rebuilds province records (with neighbours and world positions) from the
-- columnar static map; used by clients.
function Views.unpackProvinces(static)
	local P = static.provinces
	local byCell = {}
	local provinces = {}
	for i = 1, #P.col do
		local x, z = MapGen.hexToWorld(P.col[i], P.row[i], static.radius)
		provinces[i] = {
			id = i, col = P.col[i], row = P.row[i], x = x, z = z, terrain = P.terrain[i],
			state = P.state[i], vp = P.vp[i], coastal = P.coastal[i], name = P.names[tostring(i)],
			neighbors = {},
		}
		byCell[P.col[i] * 1000 + P.row[i]] = i
	end
	for _, p in provinces do
		for _, nb in MapGen.cellNeighbors(p.col, p.row, static.width, static.height) do
			local id = byCell[nb[1] * 1000 + nb[2]]
			if id then
				table.insert(p.neighbors, id)
			end
		end
	end
	return provinces
end

---------------------------------------------------------------------------
-- Deltas: provinces, states, divisions
---------------------------------------------------------------------------

function Views.newNetState()
	return { prov = {}, state = {}, div = {} }
end

local function provKey(p, idx)
	return (idx[p.owner] or 0) * 10000 + (idx[p.controller] or 0) * 100 + p.fort
end

local function stateRecord(st, idx)
	local cores = {}
	for tag in st.cores do
		table.insert(cores, tag)
	end
	table.sort(cores)
	return {
		st.id, idx[st.owner] or 0, st.civ, st.mil, st.refinery, st.infra, st.slots,
		st.resources.steel or 0, st.resources.oil or 0, st.resources.rubber or 0,
		table.concat(cores, ","), st.pop,
	}
end

local DIV_ATTACKING, DIV_BATTLE, DIV_STRAT, DIV_MOVING = 1, 2, 4, 8

local function divRecord(world, d, idx)
	local nextLoc = d.path[1] or 0
	local progress = 0
	if nextLoc ~= 0 and d.moveProgress > 0 then
		progress = math.clamp(math.floor(100 * d.moveProgress / Movement.moveNeed(world, d, nextLoc)), 0, 100)
	end
	local flags = 0
	if d.attacking then
		flags += DIV_ATTACKING
	end
	if d.battle then
		flags += DIV_BATTLE
	end
	if d.strat then
		flags += DIV_STRAT
	end
	if #d.path > 0 then
		flags += DIV_MOVING
	end
	local maxOrg = math.max(1, d.stats.maxOrg)
	return {
		d.id, idx[d.nation] or 0, d.location, nextLoc, round(progress, 5),
		math.floor(d.strength * 100 + 0.5), math.floor(100 * d.org / maxOrg + 0.5),
		flags, d.armyId or 0, d.name, d.templateId,
	}
end
Views.DIV_FLAGS = { attacking = DIV_ATTACKING, battle = DIV_BATTLE, strat = DIV_STRAT, moving = DIV_MOVING }

local function sameRecord(a, b): boolean
	if a == nil or #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

-- Returns what changed since the last call (or everything when `full`), and
-- updates `net`. The same delta can be broadcast to every client.
function Views.delta(world, net, full: boolean?)
	local idx = nationIndex(world)
	local out = { provinces = {}, states = {}, divisions = {}, removed = {} }
	for _, p in world.map.provinces do
		local k = provKey(p, idx)
		if full or net.prov[p.id] ~= k then
			net.prov[p.id] = k
			table.insert(out.provinces, { p.id, idx[p.owner] or 0, idx[p.controller] or 0, p.fort })
		end
	end
	for _, st in world.map.states do
		local rec = stateRecord(st, idx)
		if full or not sameRecord(net.state[st.id], rec) then
			net.state[st.id] = rec
			table.insert(out.states, rec)
		end
	end
	local seen = {}
	for id, d in world.divisions do
		seen[id] = true
		local rec = divRecord(world, d, idx)
		if full or not sameRecord(net.div[id], rec) then
			net.div[id] = rec
			table.insert(out.divisions, rec)
		end
	end
	for id in net.div do
		if not seen[id] then
			net.div[id] = nil
			table.insert(out.removed, id)
		end
	end
	if full then
		out.full = true
		out.removed = {}
	end
	return out
end

-- Like delta(world, net, true) but without touching the shared cache: used to
-- bring a newly joined player up to date.
function Views.fullSnapshot(world)
	return Views.delta(world, Views.newNetState(), true)
end

function Views.isEmptyDelta(d): boolean
	return #d.provinces == 0 and #d.states == 0 and #d.divisions == 0 and #d.removed == 0
end

---------------------------------------------------------------------------
-- Shared picture: nations, wars, factions, battles, air superiority
---------------------------------------------------------------------------

function Views.global(world)
	local nations = {}
	local divCount = {}
	for _, d in world.divisions do
		divCount[d.nation] = (divCount[d.nation] or 0) + 1
	end
	local provCount = {}
	for _, p in world.map.provinces do
		provCount[p.controller] = (provCount[p.controller] or 0) + 1
	end
	for i, tag in world.nationOrder do
		local n = world.nations[tag]
		nations[i] = {
			tag = tag,
			isPlayer = n.isPlayer == true,
			playerName = n.playerName or false,
			eliminated = n.eliminated == true,
			faction = n.faction or 0,
			civ = n.economy.civTotal,
			mil = n.economy.milTotal,
			divisions = divCount[tag] or 0,
			provinces = provCount[tag] or 0,
			stability = n.stability,
			warSupport = n.warSupport,
			surrender = Diplomacy.surrenderProgress(world, tag),
			surrenderLimit = Diplomacy.surrenderLimit(n),
			atWar = Relations.atWar(world, tag),
			capital = n.capital,
			ideology = n.ideology,
			leader = n.leader,
			blocShare = Diplomacy.blocShare(world, tag),
			justifying = if n.justifying then n.justifying.target else false,
			market = {
				steel = math.floor(n.economy.marketable.steel or 0),
				oil = math.floor(n.economy.marketable.oil or 0),
				rubber = math.floor(n.economy.marketable.rubber or 0),
			},
		}
	end
	local wars = {}
	for _, w in world.wars do
		table.insert(wars, {
			id = w.id, name = w.name, startDay = w.startDay,
			attackers = table.clone(w.attackers), defenders = table.clone(w.defenders),
		})
	end
	table.sort(wars, function(a, b)
		return a.id < b.id
	end)
	local factions = {}
	for _, f in world.factions do
		table.insert(factions, { id = f.id, name = f.name, leader = f.leader, members = table.clone(f.members) })
	end
	table.sort(factions, function(a, b)
		return a.id < b.id
	end)
	local battles = {}
	for provId, b in world.battles do
		table.insert(battles, {
			prov = provId,
			attacker = b.attackerTag or false,
			defender = b.defenderTag or false,
			progress = math.floor((b.progress or 0.5) * 100 + 0.5),
			attackers = b.attackerCount or #b.attackers,
			defenders = b.defenderCount or 0,
			hours = b.hours,
		})
	end
	table.sort(battles, function(a, b)
		return a.prov < b.prov
	end)
	local air = {}
	for zone, sup in world.airSup do
		local vals = {}
		for tag, v in sup do
			vals[tag] = math.floor(v * 100 + 0.5) / 100
		end
		table.insert(air, { zone = zone, sup = vals })
	end
	local news = {}
	for i, e in world.newsLog do
		news[i] = { kind = e.kind, title = e.title, text = e.text, day = e.day }
	end
	return {
		tension = world.tension,
		nations = nations,
		wars = wars,
		factions = factions,
		battles = battles,
		air = air,
		news = news,
		gameOver = if world.gameOver then sanitize(world.gameOver) else false,
	}
end

---------------------------------------------------------------------------
-- Own nation
---------------------------------------------------------------------------

local function availabilityList(list, check)
	local out = {}
	for _, item in list do
		local ok, why = check(item)
		out[item.id] = if ok then true else (why or "Unavailable")
	end
	return out
end

function Views.nationDetail(world, tag: string)
	local nation = world.nations[tag]
	if not nation then
		return nil
	end
	local raw = {}
	for k, v in nation do
		if k ~= "aiState" and k ~= "templates" and string.sub(k, 1, 1) ~= "_" then
			raw[k] = v
		end
	end
	local view = sanitize(raw)

	-- templates as a list, with costs for the designer
	local templates = {}
	for id, tpl in nation.templates do
		local needs, manpower, training = Military.templateNeeds(tpl)
		table.insert(templates, {
			id = id, name = tpl.name, line = table.clone(tpl.line), support = table.clone(tpl.support),
			needs = sanitize(needs), manpower = manpower, training = training,
		})
	end
	table.sort(templates, function(a, b)
		return a.id < b.id
	end)
	view.templates = templates

	local armies = {}
	for _, a in world.armies do
		if a.nation == tag then
			table.insert(armies, {
				id = a.id, name = a.name, general = a.general or 0,
				order = { type = a.order.type, target = a.order.target or false },
				divisions = table.clone(a.divisions),
			})
		end
	end
	table.sort(armies, function(a, b)
		return a.id < b.id
	end)
	view.armies = armies

	local wings = {}
	for _, w in world.airWings do
		if w.nation == tag then
			table.insert(wings, sanitize(w))
		end
	end
	table.sort(wings, function(a, b)
		return a.id < b.id
	end)
	view.airWings = wings

	local trades = {}
	for _, tr in world.trades do
		if tr.buyer == tag or tr.seller == tag then
			table.insert(trades, sanitize(tr))
		end
	end
	view.trades = trades

	-- derived numbers the UI shows
	view.pcGain = Politics.pcGain(nation)
	view.researchSpeed = 1 + Modifiers.get(nation, "research_speed")
	view.year = Research.currentYear(world)
	view.surrender = Diplomacy.surrenderProgress(world, tag)
	view.surrenderLimit = Diplomacy.surrenderLimit(nation)
	view.atWar = Relations.atWar(world, tag)

	-- what can be done right now (true or the reason it cannot)
	local techs = {}
	for _, tech in Technologies.list do
		local ok, why = Research.canResearch(nation, tech.id)
		techs[tech.id] = {
			ok = if ok then true else (why or "Unavailable"),
			cost = math.floor(Research.cost(world, tech) / math.max(0.01, Research.speed(nation, tech)) + 0.5),
		}
	end
	view.techAvailability = techs
	view.agendaAvailability = availabilityList(Agendas.forNation(tag), function(a)
		return Politics.agendaAvailable(world, nation, a.id)
	end)
	local laws = {}
	for _, law in Laws.byId do
		local ok, why = Politics.canChangeLaw(world, nation, law.id)
		laws[law.id] = if ok then true else (why or "Unavailable")
	end
	view.lawAvailability = laws
	view.advisorAvailability = availabilityList(Advisors.list, function(a)
		return Politics.canHire(nation, a.id)
	end)
	view.decisionAvailability = availabilityList(Decisions.list, function(d)
		return Politics.canTakeDecision(world, nation, d.id)
	end)
	local doctrineCosts = {}
	for _, school in Doctrines.schools do
		local cost, why = Politics.nextDoctrineCost(nation, school.id)
		doctrineCosts[school.id] = cost or why or "Unavailable"
	end
	view.doctrineCosts = doctrineCosts

	-- diplomacy with every other nation
	local diplo = {}
	for _, other in world.nationOrder do
		if other ~= tag then
			local o = world.nations[other]
			local canJ, whyJ = Diplomacy.canJustify(world, tag, other)
			local canW, whyW = Diplomacy.canDeclareWar(world, tag, other)
			diplo[other] = {
				opinion = math.floor(Diplomacy.opinion(world, tag, other) + 0.5),
				theirOpinion = math.floor(Diplomacy.opinion(world, other, tag) + 0.5),
				atWar = Relations.isAtWar(world, tag, other),
				allied = Relations.areAllied(world, tag, other),
				wargoal = nation.wargoals[other] == true,
				guaranteed = nation.guarantees[other] == true,
				guaranteesUs = o.guarantees[tag] == true,
				accessToThem = o.accessGiven[tag] == true,
				accessToUs = nation.accessGiven[other] == true,
				canJustify = if canJ then true else (whyJ or "Unavailable"),
				canDeclare = if canW then true else (whyW or "Unavailable"),
				justifyCost = Diplomacy.justifyCost(nation),
				eliminated = o.eliminated == true,
			}
		end
	end
	view.diplomacy = diplo
	local interventions = {}
	for _, w in world.wars do
		local ok, why = Diplomacy.canIntervene(world, tag, w)
		interventions[tostring(w.id)] = if ok then true else (why or "Unavailable")
	end
	view.interventions = interventions
	return view
end

-- Full information about one division, for the selection panel. Players see
-- everything about their own and allied units, and a summary of others.
function Views.divisionDetail(world, tag: string, id: number)
	local d = world.divisions[id]
	if not d then
		return nil
	end
	local s = d.stats
	local friendly = d.nation == tag or Relations.areAllied(world, tag, d.nation)
	local out = {
		id = d.id, name = d.name, nation = d.nation, location = d.location,
		strength = d.strength, org = d.org, maxOrg = s.maxOrg, friendly = friendly,
	}
	if friendly then
		local tpl = world.nations[d.nation].templates[d.templateId]
		out.template = tpl and tpl.name or "?"
		out.templateId = d.templateId
		out.armyId = d.armyId or 0
		out.manpower = d.manpower
		out.xp = d.xp
		out.supply = d.supply
		out.entrench = d.entrench
		out.path = table.clone(d.path)
		out.strat = d.strat
		out.equipmentFill = Military.equipmentFill(d)
		out.stats = {
			soft = s.soft, hard = s.hard, defense = s.defense, breakthrough = s.breakthrough,
			armor = s.armor, piercing = s.piercing, hardness = s.hardness, speed = s.speed,
			width = s.width, maxHp = s.maxHp, maxOrg = s.maxOrg,
		}
		local general = Military.generalOf(world, d)
		out.general = general and general.name or false
	end
	return out
end

-- Supply capacity of every province for a nation (0 where unsupplied), for
-- the supply map mode. Sent on request only.
function Views.supplyMap(world, tag: string)
	local out = table.create(#world.map.provinces, 0)
	if not world._reach then
		Supply.computeReach(world)
	end
	for i in world.map.provinces do
		out[i] = math.floor(Supply.capacity(world, tag, i) * 10 + 0.5) / 10
	end
	return out
end

return Views
