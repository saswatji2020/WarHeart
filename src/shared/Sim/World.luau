--[[
	World: builds a fresh campaign state from the map generator and nation data.

	The world is plain data (tables of numbers, strings and ids) so it can be
	replicated, inspected and tested. Keys starting with "_" are transient caches.
]]

local Config = require(script.Parent.Parent.Config)
local NationsData = require(script.Parent.Parent.Data.Nations)
local Equipment = require(script.Parent.Parent.Data.Equipment)
local Rng = require(script.Parent.Rng)
local MapGen = require(script.Parent.MapGen)
local Modifiers = require(script.Parent.Modifiers)
local Economy = require(script.Parent.Economy)
local Military = require(script.Parent.Military)
local Supply = require(script.Parent.Supply)
local Politics = require(script.Parent.Politics)

local World = {}

local function newNation(data, capital: number)
	local nation = {
		tag = data.tag,
		name = data.name,
		adjective = data.adjective,
		color = data.color,
		ideology = data.ideology,
		leader = data.leader,
		major = data.major,
		capital = capital,
		pc = data.pc,
		stabilityBase = data.stability,
		warSupportBase = data.warSupport,
		stability = data.stability,
		warSupport = data.warSupport,
		armyXP = 30,
		laws = table.clone(data.laws),
		advisors = {},
		spirits = {},
		research = {
			slots = if data.major then 3 else 2,
			active = {},
			done = {},
			partial = {},
		},
		agenda = { current = nil, done = {}, partial = {} },
		doctrine = { school = nil, tier = 0 },
		construction = {},
		production = {},
		stockpile = {},
		producedTotal = {},
		templates = {},
		nextTemplateId = 1,
		recruitQueue = {},
		recruitPriority = "reinforce",
		divisionCounter = {},
		wargoals = {},
		justifying = nil,
		opinion = {},
		guarantees = {},
		accessGiven = {},
		faction = nil,
		pendingInvites = {},
		pendingJoinRequests = {},
		pendingAccessRequests = {},
		decisionCooldowns = {},
		generals = {},
		manpower = 0,
		manpowerUsed = 0,
		recruitable = 0,
		casualties = 0,
		divisionsLost = 0,
		surrender = 0,
		economy = {
			civTotal = 0, milTotal = 0, refineries = 0, consumer = 0, tradeCost = 0, tradeGain = 0,
			availableCivs = 0, unassignedMil = 0,
			produced = { steel = 0, oil = 0, rubber = 0 },
			exported = { steel = 0, oil = 0, rubber = 0 },
			imported = { steel = 0, oil = 0, rubber = 0 },
			available = { steel = 0, oil = 0, rubber = 0 },
			marketable = { steel = 0, oil = 0, rubber = 0 },
			resourceDemand = { steel = 0, oil = 0, rubber = 0 },
			resourceUsed = { steel = 0, oil = 0, rubber = 0 },
		},
		modifiers = {},
		isPlayer = false,
		playerName = nil,
		eliminated = false,
		capitulated = false,
		aiState = {},
	}
	for i = 1, nation.research.slots do
		nation.research.active[i] = false
	end
	for _, t in data.techs do
		nation.research.done[t] = true
	end
	for id, n in data.stockpile do
		nation.stockpile[id] = n
	end
	return nation
end

function World.addTemplate(nation, name: string, line, support)
	local id = nation.nextTemplateId
	nation.nextTemplateId += 1
	nation.templates[id] = { id = id, name = name, line = line, support = support }
	return id
end

local function distributeFactories(world, nation, civ: number, mil: number)
	local states = Economy.ownedStates(world, nation.tag)
	local function place(kind)
		local best, bestScore = nil, -math.huge
		for _, st in states do
			local used = Economy.usedSlots(st)
			if used < st.slots then
				local score = st.pop / (1 + used * 1.5)
				if score > bestScore then
					best, bestScore = st, score
				end
			end
		end
		if not best then
			best = world.map.states[world.map.provinces[nation.capital].state]
			best.slots += 1
		end
		best[kind] += 1
	end
	-- interleave so that civilian and military industry spread similarly
	local c, m = civ, mil
	while c > 0 or m > 0 do
		if c > 0 then
			place("civ")
			c -= 1
		end
		if m > 0 then
			place("mil")
			m -= 1
		end
	end
end

function World.defaultProduction(world, nation)
	local function best(arch)
		for _, e in Equipment.byArchetype[arch] do
			if Economy.isUnlocked(nation, e) then
				return e.id
			end
		end
		return nil
	end
	local mil = nation.economy.milTotal
	local plan = {
		{ best("infantry"), 0.4 },
		{ best("artillery"), 0.18 },
		{ best("support"), 0.08 },
		{ best("light_tank"), 0.14 },
		{ best("fighter"), 0.12 },
		{ best("truck"), 0.08 },
	}
	local assigned = 0
	for _, p in plan do
		if p[1] then
			local n = math.max(1, math.floor(mil * p[2] + 0.5))
			n = math.min(n, mil - assigned)
			if n > 0 then
				World.addLine(world, nation, p[1], n)
				assigned += n
			end
		end
	end
	if assigned < mil and nation.production[1] then
		nation.production[1].factories += mil - assigned
	end
end

function World.addLine(world, nation, eqId: string, factories: number)
	local id = world.nextIds.line
	world.nextIds.line += 1
	local line = {
		id = id,
		equipment = eqId,
		factories = factories,
		efficiency = Config.EFFICIENCY_START + 0.25,
		active = 0,
		output = 0,
		resourceFraction = 1,
	}
	table.insert(nation.production, line)
	return line
end

function World.new(seed: number?)
	seed = seed or Config.MAP_SEED
	local map = MapGen.generate(seed)
	local world = {
		version = 1,
		seed = seed,
		day = 0,
		hour = 0,
		tension = Config.START_TENSION,
		rng = Rng.new(seed + 999),
		map = map,
		nations = {},
		nationOrder = {},
		divisions = {},
		armies = {},
		battles = {},
		wars = {},
		factions = {},
		airWings = {},
		trades = {},
		airSup = {},
		nextIds = {
			division = 1, army = 1, war = 1, faction = 1, wing = 1, recruit = 1,
			line = 1, construction = 1, trade = 1,
		},
		events = {},
		newsLog = {},
		gameOver = nil,
		_provDirty = {},
		_stateDirty = {},
	}

	for _, p in map.provinces do
		p.owner = p.initialOwner
		p.controller = p.initialOwner
		p.fort = 0
	end
	for _, st in map.states do
		st.owner = st.initialOwner
		st.cores = { [st.initialOwner] = true }
		st.civ, st.mil, st.refinery = 0, 0, 0
	end

	for _, data in NationsData.list do
		local nation = newNation(data, map.capitals[data.tag])
		world.nations[data.tag] = nation
		table.insert(world.nationOrder, data.tag)
		Modifiers.recompute(nation)
	end

	-- starting fortifications: every capital, plus the state capitals of minors
	for _, data in NationsData.list do
		local cap = map.provinces[map.capitals[data.tag]]
		if cap then
			cap.fort = Config.START_CAPITAL_FORT
		end
		if not data.major then
			for _, st in map.states do
				local sc = map.provinces[st.capital]
				if st.initialOwner == data.tag and sc.fort == 0 then
					sc.fort = Config.START_MINOR_FORT
				end
			end
		end
	end

	local rng = Rng.new(seed + 4242)
	for _, data in NationsData.list do
		local nation = world.nations[data.tag]
		distributeFactories(world, nation, data.civ, data.mil)
		for i, gname in data.generals do
			table.insert(nation.generals, {
				id = i,
				name = gname,
				level = if i == 1 then 3 else rng:int(1, 2),
				attack = rng:int(1, 3),
				defense = rng:int(1, 3),
				logistics = rng:int(1, 3),
				xp = 0,
			})
		end
	end

	for _, data in NationsData.list do
		local nation = world.nations[data.tag]
		Economy.refresh(world, nation)
		World.defaultProduction(world, nation)
		local infTpl = World.addTemplate(nation, "Infantry Division",
			{ "infantry", "infantry", "infantry", "infantry", "infantry", "infantry" }, { "engineers" })
		local artTpl = World.addTemplate(nation, "Assault Division",
			{ "infantry", "infantry", "infantry", "infantry", "infantry", "infantry", "artillery", "artillery" },
			{ "engineers" })
		if nation.research.done.light_tank_1 then
			World.addTemplate(nation, "Armoured Division",
				{ "light_armor", "light_armor", "light_armor", "infantry", "infantry", "infantry" }, { "engineers" })
		end

		-- starting army along the borders and at the capital
		local border = Economy.borderProvinces(world, nation.tag, nil)
		table.sort(border, function(a, b)
			if a.vp ~= b.vp then
				return a.vp > b.vp
			end
			return a.id < b.id
		end)
		local spots = {}
		local step = math.max(1, math.floor(#border / 12))
		for i = 1, #border, step do
			table.insert(spots, border[i].id)
		end
		local created = {}
		local function spawn(tplId)
			local idx = #created + 1
			local loc
			if idx % 3 == 0 or #spots == 0 then
				loc = nation.capital
			else
				loc = spots[((idx - 1) % #spots) + 1]
			end
			local tpl = nation.templates[tplId]
			local _, manpower = Military.templateNeeds(tpl)
			local div = Military.createDivision(world, nation, tplId, loc, Military.freeEquipment(nation, tpl), manpower, 0.3)
			nation.manpowerUsed += manpower
			table.insert(created, div.id)
		end
		for _ = 1, data.divisions.infantry do
			spawn(infTpl)
		end
		for _ = 1, data.divisions.artillery do
			spawn(artTpl)
		end
		-- armies of up to 24 divisions, each led by a general
		local armyNo = 0
		for i = 1, #created, Config.MAX_DIVISIONS_PER_ARMY do
			armyNo += 1
			local chunk = {}
			for j = i, math.min(#created, i + Config.MAX_DIVISIONS_PER_ARMY - 1) do
				table.insert(chunk, created[j])
			end
			local army = Military.createArmy(world, nation, armyNo .. (if armyNo == 1 then "st" elseif armyNo == 2 then "nd" else "th") .. " Army", chunk)
			local g = nation.generals[armyNo]
			army.general = g and g.id or nil
		end

		for eqId, count in data.airWings do
			for _ = 1, count do
				local id = world.nextIds.wing
				world.nextIds.wing += 1
				world.airWings[id] = {
					id = id,
					nation = nation.tag,
					equipment = eqId,
					planes = Config.AIR_WING_SIZE,
					baseState = map.provinces[nation.capital].state,
					zone = map.states[map.provinces[nation.capital].state].airZone,
					mission = "idle",
					kills = 0,
				}
			end
		end
	end

	for _, nation in world.nations do
		Economy.refresh(world, nation)
		Politics.recomputeMorale(world, nation)
	end
	Military.index(world)
	Supply.daily(world)
	return world
end

return World
