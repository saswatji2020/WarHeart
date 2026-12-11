--[[
	Commands: the single, validated entry point for every action a nation can
	take. Players reach it through a RemoteEvent; the AI calls it directly.

	Commands.execute(world, tag, name, args) -> (ok: boolean, message: string?)

	Every argument coming from a client is untrusted, so each handler checks
	types, ownership and game rules before changing anything.
]]

local Config = require(script.Parent.Parent.Config)
local Buildings = require(script.Parent.Parent.Data.Buildings)
local Equipment = require(script.Parent.Parent.Data.Equipment)
local Technologies = require(script.Parent.Parent.Data.Technologies)
local Air = require(script.Parent.Air)
local Economy = require(script.Parent.Economy)
local Military = require(script.Parent.Military)
local Movement = require(script.Parent.Movement)
local Research = require(script.Parent.Research)
local Politics = require(script.Parent.Politics)
local Diplomacy = require(script.Parent.Diplomacy)
local Relations = require(script.Parent.Relations)
local World = require(script.Parent.World)

local Commands = {}
local handlers = {}

local function isInt(v): boolean
	return type(v) == "number" and v == v and math.floor(v) == v and math.abs(v) < 1e9
end

local function isStr(v, maxLen: number?): boolean
	return type(v) == "string" and #v <= (maxLen or 64)
end

local function idList(v, max: number?)
	if type(v) ~= "table" then
		return nil
	end
	local out = {}
	for i, id in v do
		if type(i) ~= "number" or not isInt(id) then
			return nil
		end
		table.insert(out, id)
		if #out > (max or 200) then
			return nil
		end
	end
	return out
end

local function ownDivisions(world, tag, ids)
	local out = {}
	for _, id in ids do
		local d = world.divisions[id]
		if d and d.nation == tag then
			table.insert(out, d)
		end
	end
	return out
end

local function otherNation(world, tag, target)
	if not isStr(target, 8) or target == tag then
		return nil
	end
	local n = world.nations[target]
	if not n or n.eliminated then
		return nil
	end
	return n
end

---------------------------------------------------------------------------
-- Research & agendas & politics
---------------------------------------------------------------------------

handlers.research = function(world, nation, a)
	if not isInt(a.slot) or not isStr(a.tech) or not Technologies.byId[a.tech] then
		return false, "Invalid research"
	end
	return Research.start(nation, a.slot, a.tech)
end

handlers.cancelResearch = function(world, nation, a)
	if not isInt(a.slot) then
		return false, "Invalid slot"
	end
	Research.cancel(nation, a.slot)
	return true
end

handlers.agenda = function(world, nation, a)
	if not isStr(a.id) then
		return false, "Invalid agenda"
	end
	return Politics.startAgenda(world, nation, a.id)
end

handlers.cancelAgenda = function(world, nation)
	Politics.cancelAgenda(nation)
	return true
end

handlers.law = function(world, nation, a)
	if not isStr(a.id) then
		return false, "Invalid law"
	end
	local ok, err = Politics.canChangeLaw(world, nation, a.id)
	if not ok then
		return false, err
	end
	Politics.changeLaw(world, nation, a.id)
	return true
end

handlers.hire = function(world, nation, a)
	if not isStr(a.id) then
		return false, "Invalid advisor"
	end
	local ok, err = Politics.canHire(nation, a.id)
	if not ok then
		return false, err
	end
	Politics.hire(nation, a.id)
	return true
end

handlers.fire = function(world, nation, a)
	if not isStr(a.id) then
		return false, "Invalid advisor"
	end
	Politics.fire(nation, a.id)
	return true
end

handlers.decision = function(world, nation, a)
	if not isStr(a.id) then
		return false, "Invalid decision"
	end
	local ok, err = Politics.canTakeDecision(world, nation, a.id)
	if not ok then
		return false, err
	end
	Politics.takeDecision(world, nation, a.id)
	return true
end

handlers.doctrine = function(world, nation, a)
	if not isStr(a.school) then
		return false, "Invalid doctrine"
	end
	return Politics.buyDoctrine(world, nation, a.school)
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------

function Commands.canBuild(world, nation, building: string, target: number): (boolean, string?)
	local b = Buildings[building]
	if not b then
		return false, "Unknown building"
	end
	if b.unlock and not nation.research.done[b.unlock] then
		return false, "Requires " .. Technologies.byId[b.unlock].name
	end
	if b.scope == "province" then
		local p = world.map.provinces[target]
		if not p or p.owner ~= nation.tag or p.controller ~= nation.tag then
			return false, "You must own and control the province"
		end
		if p.fort + Economy.queuedLevels(nation, building, target) >= (b.max or Config.MAX_FORT) then
			return false, "Fort level is at maximum"
		end
		return true, nil
	end
	local st = world.map.states[target]
	if not st or st.owner ~= nation.tag or not Economy.stateActive(world, st) then
		return false, "You must own and control the state"
	end
	if building == "infrastructure" then
		if st.infra + Economy.queuedLevels(nation, building, target) >= Config.MAX_INFRA then
			return false, "Infrastructure is at maximum"
		end
	elseif b.slot then
		local free = Economy.maxSlots(world, st) - Economy.usedSlots(st) - Economy.queuedSlots(nation, target)
		if free <= 0 then
			return false, "No free building slots in " .. st.name
		end
	end
	return true, nil
end

handlers.build = function(world, nation, a)
	if not isStr(a.building) or not isInt(a.target) then
		return false, "Invalid construction"
	end
	local count = if isInt(a.count) then math.clamp(a.count, 1, 10) else 1
	local built = 0
	local lastErr
	for _ = 1, count do
		if #nation.construction >= 60 then
			lastErr = "Construction queue is full"
			break
		end
		local ok, err = Commands.canBuild(world, nation, a.building, a.target)
		if not ok then
			lastErr = err
			break
		end
		local id = world.nextIds.construction
		world.nextIds.construction += 1
		table.insert(nation.construction, {
			id = id,
			building = a.building,
			target = a.target,
			progress = 0,
			cost = Buildings[a.building].cost,
			factories = 0,
		})
		built += 1
	end
	if built == 0 then
		return false, lastErr
	end
	return true, nil
end

handlers.cancelBuild = function(world, nation, a)
	if not isInt(a.id) then
		return false, "Invalid entry"
	end
	for i, e in nation.construction do
		if e.id == a.id then
			table.remove(nation.construction, i)
			return true
		end
	end
	return false, "Not found"
end

handlers.moveBuild = function(world, nation, a)
	if not isInt(a.id) or not isInt(a.dir) then
		return false, "Invalid entry"
	end
	for i, e in nation.construction do
		if e.id == a.id then
			local j = math.clamp(i + a.dir, 1, #nation.construction)
			table.remove(nation.construction, i)
			table.insert(nation.construction, j, e)
			return true
		end
	end
	return false, "Not found"
end

---------------------------------------------------------------------------
-- Production
---------------------------------------------------------------------------

local function findLine(nation, id)
	for i, line in nation.production do
		if line.id == id then
			return line, i
		end
	end
	return nil, nil
end

handlers.addLine = function(world, nation, a)
	local eq = isStr(a.equipment) and Equipment.byId[a.equipment]
	if not eq then
		return false, "Unknown equipment"
	end
	if not Economy.isUnlocked(nation, eq) then
		return false, eq.name .. " has not been researched"
	end
	if #nation.production >= 30 then
		return false, "Too many production lines"
	end
	local free = nation.economy.milTotal - Economy.assignedFactories(nation)
	local n = if isInt(a.factories) then a.factories else 1
	n = math.clamp(n, 0, math.max(0, math.min(Config.MAX_FACTORIES_PER_LINE, free)))
	local line = World.addLine(world, nation, eq.id, n)
	line.efficiency = Config.EFFICIENCY_START
	return true
end

handlers.setLine = function(world, nation, a)
	if not isInt(a.id) or not isInt(a.factories) then
		return false, "Invalid line"
	end
	local line = findLine(nation, a.id)
	if not line then
		return false, "Line not found"
	end
	local free = nation.economy.milTotal - (Economy.assignedFactories(nation) - line.factories)
	local n = math.clamp(a.factories, 0, math.max(0, math.min(Config.MAX_FACTORIES_PER_LINE, free)))
	if n > line.factories and line.factories > 0 then
		-- new factories start inefficient
		line.efficiency = (line.efficiency * line.factories + Config.EFFICIENCY_START * (n - line.factories)) / n
	elseif n > 0 and line.factories == 0 then
		line.efficiency = math.min(line.efficiency, Config.EFFICIENCY_START)
	end
	line.factories = n
	return true
end

handlers.changeLine = function(world, nation, a)
	local eq = isStr(a.equipment) and Equipment.byId[a.equipment]
	if not isInt(a.id) or not eq then
		return false, "Invalid line"
	end
	if not Economy.isUnlocked(nation, eq) then
		return false, eq.name .. " has not been researched"
	end
	local line = findLine(nation, a.id)
	if not line then
		return false, "Line not found"
	end
	local old = Equipment.byId[line.equipment]
	if old.id == eq.id then
		return true
	end
	-- converting within the same family keeps some efficiency
	if old.archetype == eq.archetype then
		line.efficiency = math.max(Config.EFFICIENCY_START, line.efficiency * 0.6)
	else
		line.efficiency = Config.EFFICIENCY_START
	end
	line.equipment = eq.id
	return true
end

handlers.removeLine = function(world, nation, a)
	if not isInt(a.id) then
		return false, "Invalid line"
	end
	local _, i = findLine(nation, a.id)
	if not i then
		return false, "Line not found"
	end
	table.remove(nation.production, i)
	return true
end

handlers.moveLine = function(world, nation, a)
	if not isInt(a.id) or not isInt(a.dir) then
		return false, "Invalid line"
	end
	local line, i = findLine(nation, a.id)
	if not line then
		return false, "Line not found"
	end
	local j = math.clamp(i + (if a.dir < 0 then -1 else 1), 1, #nation.production)
	table.remove(nation.production, i)
	table.insert(nation.production, j, line)
	return true
end

---------------------------------------------------------------------------
-- Trade
---------------------------------------------------------------------------

handlers.buy = function(world, nation, a)
	local seller = otherNation(world, nation.tag, a.seller)
	if not seller or not isStr(a.resource) or not isInt(a.amount) or a.amount < 1 or a.amount > 200 then
		return false, "Invalid trade"
	end
	if nation.economy.produced[a.resource] == nil then
		return false, "Unknown resource"
	end
	if Relations.isAtWar(world, nation.tag, seller.tag) then
		return false, "Cannot trade with an enemy"
	end
	Economy.refresh(world, seller)
	local market = seller.economy.marketable[a.resource] or 0
	if a.amount > market then
		return false, string.format("%s only has %d %s for sale", seller.name, market, a.resource)
	end
	local id = world.nextIds.trade
	world.nextIds.trade += 1
	world.trades[id] = { id = id, buyer = nation.tag, seller = seller.tag, resource = a.resource, amount = a.amount }
	Economy.refresh(world, nation)
	Economy.refresh(world, seller)
	return true
end

handlers.cancelTrade = function(world, nation, a)
	if not isInt(a.id) then
		return false, "Invalid trade"
	end
	local tr = world.trades[a.id]
	if not tr or tr.buyer ~= nation.tag then
		return false, "Trade not found"
	end
	world.trades[a.id] = nil
	Economy.refresh(world, nation)
	return true
end

---------------------------------------------------------------------------
-- Templates & recruitment
---------------------------------------------------------------------------

local function cleanList(v)
	if type(v) ~= "table" then
		return nil
	end
	local out = {}
	for i, id in v do
		if type(i) ~= "number" or not isStr(id, 32) then
			return nil
		end
		table.insert(out, id)
		if #out > 20 then
			return nil
		end
	end
	return out
end

handlers.createTemplate = function(world, nation, a)
	local line, support = cleanList(a.line), cleanList(a.support or {})
	if not line or not support or not isStr(a.name, 32) then
		return false, "Invalid template"
	end
	local ok, err = Military.validateTemplate(nation, a.name, line, support)
	if not ok then
		return false, err
	end
	local templateCount = 0
	for _ in nation.templates do
		templateCount += 1
	end
	if templateCount >= 20 then
		return false, "Too many templates"
	end
	local cost = Military.templateEditCost(nil, line, support)
	if nation.armyXP < cost then
		return false, string.format("Needs %d army experience", cost)
	end
	nation.armyXP -= cost
	World.addTemplate(nation, a.name, line, support)
	return true
end

handlers.editTemplate = function(world, nation, a)
	local tpl = isInt(a.id) and nation.templates[a.id]
	local line, support = cleanList(a.line), cleanList(a.support or {})
	if not tpl or not line or not support or not isStr(a.name, 32) then
		return false, "Invalid template"
	end
	local ok, err = Military.validateTemplate(nation, a.name, line, support)
	if not ok then
		return false, err
	end
	local cost = Military.templateEditCost(tpl, line, support)
	if nation.armyXP < cost then
		return false, string.format("Needs %d army experience", cost)
	end
	nation.armyXP -= cost
	tpl.name, tpl.line, tpl.support = a.name, line, support
	for _, div in Military.divisionsOf(world, nation.tag) do
		if div.templateId == tpl.id then
			Military.refreshStats(world, div)
		end
	end
	return true
end

handlers.deleteTemplate = function(world, nation, a)
	if not isInt(a.id) or not nation.templates[a.id] then
		return false, "Invalid template"
	end
	for _, div in world.divisions do
		if div.nation == nation.tag and div.templateId == a.id then
			return false, "Divisions still use this template"
		end
	end
	for _, e in nation.recruitQueue do
		if e.templateId == a.id then
			return false, "Divisions are training with this template"
		end
	end
	nation.templates[a.id] = nil
	return true
end

handlers.recruit = function(world, nation, a)
	if not isInt(a.template) or not nation.templates[a.template] then
		return false, "Invalid template"
	end
	local count = if isInt(a.count) then math.clamp(a.count, 1, 10) else 1
	if #nation.recruitQueue + count > 60 then
		return false, "Recruitment queue is full"
	end
	Military.queueRecruit(world, nation, a.template, count)
	return true
end

handlers.cancelRecruit = function(world, nation, a)
	if not isInt(a.id) then
		return false, "Invalid entry"
	end
	if Military.cancelRecruit(world, nation, a.id) then
		return true
	end
	return false, "Not found"
end

handlers.recruitPriority = function(world, nation, a)
	if a.mode ~= "recruit" and a.mode ~= "reinforce" then
		return false, "Invalid mode"
	end
	nation.recruitPriority = a.mode
	return true
end

---------------------------------------------------------------------------
-- Divisions & armies
---------------------------------------------------------------------------

handlers.move = function(world, nation, a)
	local ids = idList(a.divisions)
	if not ids or not isInt(a.target) or not world.map.provinces[a.target] then
		return false, "Invalid move order"
	end
	local moved, lastErr = 0, nil
	for _, d in ownDivisions(world, nation.tag, ids) do
		local ok, err = Movement.orderMove(world, d, a.target, a.strat == true, a.append == true)
		if ok then
			moved += 1
			d.holdTarget = nil
		else
			lastErr = err
		end
	end
	if moved == 0 then
		return false, lastErr or "No divisions selected"
	end
	return true
end

handlers.halt = function(world, nation, a)
	local ids = idList(a.divisions)
	if not ids then
		return false, "Invalid order"
	end
	for _, d in ownDivisions(world, nation.tag, ids) do
		Movement.halt(world, d)
	end
	return true
end

handlers.disband = function(world, nation, a)
	local ids = idList(a.divisions)
	if not ids then
		return false, "Invalid order"
	end
	for _, d in ownDivisions(world, nation.tag, ids) do
		if not d.battle then
			Military.disband(world, d, true)
		end
	end
	world._provDivs = nil
	return true
end

handlers.createArmy = function(world, nation, a)
	local ids = idList(a.divisions, Config.MAX_DIVISIONS_PER_ARMY)
	if not ids then
		return false, "Invalid army"
	end
	local divs = ownDivisions(world, nation.tag, ids)
	if #divs == 0 then
		return false, "Select divisions first"
	end
	local count = 0
	for _, army in world.armies do
		if army.nation == nation.tag then
			count += 1
		end
	end
	local name = if isStr(a.name, 32) and #a.name > 0 then a.name else ("Army Group " .. (count + 1))
	local divIds = {}
	for _, d in divs do
		table.insert(divIds, d.id)
	end
	Military.createArmy(world, nation, name, divIds)
	return true
end

handlers.addToArmy = function(world, nation, a)
	local army = isInt(a.army) and world.armies[a.army]
	local ids = idList(a.divisions)
	if not army or army.nation ~= nation.tag or not ids then
		return false, "Invalid army"
	end
	for _, d in ownDivisions(world, nation.tag, ids) do
		if not Military.assignToArmy(world, army, d) then
			return false, "Army is full"
		end
	end
	return true
end

handlers.removeFromArmy = function(world, nation, a)
	local ids = idList(a.divisions)
	if not ids then
		return false, "Invalid order"
	end
	for _, d in ownDivisions(world, nation.tag, ids) do
		local army = d.armyId and world.armies[d.armyId]
		if army then
			local i = table.find(army.divisions, d.id)
			if i then
				table.remove(army.divisions, i)
			end
		end
		d.armyId = nil
		d.holdTarget = nil
	end
	return true
end

handlers.disbandArmy = function(world, nation, a)
	local army = isInt(a.army) and world.armies[a.army]
	if not army or army.nation ~= nation.tag then
		return false, "Invalid army"
	end
	Military.disbandArmy(world, army)
	return true
end

handlers.armyGeneral = function(world, nation, a)
	local army = isInt(a.army) and world.armies[a.army]
	if not army or army.nation ~= nation.tag then
		return false, "Invalid army"
	end
	if a.general == nil then
		army.general = nil
		return true
	end
	if not isInt(a.general) then
		return false, "Invalid general"
	end
	local found = false
	for _, g in nation.generals do
		if g.id == a.general then
			found = true
		end
	end
	if not found then
		return false, "Unknown general"
	end
	for _, other in world.armies do
		if other.nation == nation.tag and other.general == a.general then
			other.general = nil
		end
	end
	army.general = a.general
	return true
end

handlers.armyOrder = function(world, nation, a)
	local army = isInt(a.army) and world.armies[a.army]
	if not army or army.nation ~= nation.tag then
		return false, "Invalid army"
	end
	local t = a.order
	if t ~= "none" and t ~= "hold" and t ~= "advance" and t ~= "exercise" then
		return false, "Invalid order"
	end
	local target = nil
	if a.target ~= nil then
		local n = otherNation(world, nation.tag, a.target)
		if not n then
			return false, "Invalid target"
		end
		target = n.tag
	end
	army.order = { type = t, target = target }
	for _, id in army.divisions do
		local d = world.divisions[id]
		if d then
			d.holdTarget = nil
		end
	end
	return true
end

---------------------------------------------------------------------------
-- Air
---------------------------------------------------------------------------

handlers.createWing = function(world, nation, a)
	if not isStr(a.equipment) or not isInt(a.state) then
		return false, "Invalid air wing"
	end
	local eq = Equipment.byId[a.equipment]
	if not eq or not eq.air then
		return false, "Not an aircraft"
	end
	local _, err = Air.createWing(world, nation, a.equipment, a.state)
	if err then
		return false, err
	end
	return true
end

handlers.wingMission = function(world, nation, a)
	local wing = isInt(a.wing) and world.airWings[a.wing]
	if not wing or wing.nation ~= nation.tag then
		return false, "Invalid air wing"
	end
	if not Air.MISSIONS[a.mission] then
		return false, "Invalid mission"
	end
	local zone = if isInt(a.zone) then a.zone else wing.zone
	if not world.map.airZones[zone] then
		return false, "Invalid zone"
	end
	if not Air.inRange(world, wing, zone) then
		return false, "That zone is out of range of the air base"
	end
	if a.mission == "cas" and Equipment.byId[wing.equipment].groundAttack <= 2 then
		return false, "Fighters cannot fly ground support"
	end
	wing.mission = a.mission
	wing.zone = zone
	return true
end

handlers.rebaseWing = function(world, nation, a)
	local wing = isInt(a.wing) and world.airWings[a.wing]
	if not wing or wing.nation ~= nation.tag or not isInt(a.state) then
		return false, "Invalid air wing"
	end
	local st = world.map.states[a.state]
	if not st or not Relations.isFriendly(world, nation.tag, st.owner) or not Economy.stateActive(world, st) then
		return false, "Must base in friendly territory"
	end
	wing.baseState = a.state
	if not Air.inRange(world, wing, wing.zone) then
		wing.zone = st.airZone
		wing.mission = "idle"
	end
	return true
end

handlers.disbandWing = function(world, nation, a)
	local wing = isInt(a.wing) and world.airWings[a.wing]
	if not wing or wing.nation ~= nation.tag then
		return false, "Invalid air wing"
	end
	Air.disband(world, wing)
	return true
end

---------------------------------------------------------------------------
-- Diplomacy
---------------------------------------------------------------------------

handlers.justify = function(world, nation, a)
	local target = otherNation(world, nation.tag, a.target)
	if not target then
		return false, "Invalid target"
	end
	local ok, err = Diplomacy.canJustify(world, nation.tag, target.tag)
	if not ok then
		return false, err
	end
	Diplomacy.startJustify(world, nation, target.tag)
	return true
end

handlers.cancelJustify = function(world, nation)
	nation.justifying = nil
	return true
end

handlers.declareWar = function(world, nation, a)
	local target = otherNation(world, nation.tag, a.target)
	if not target then
		return false, "Invalid target"
	end
	local ok, err = Diplomacy.canDeclareWar(world, nation.tag, target.tag)
	if not ok then
		return false, err
	end
	Diplomacy.declareWar(world, nation.tag, target.tag)
	return true
end

handlers.intervene = function(world, nation, a)
	local war = type(a.war) == "number" and world.wars[a.war] or nil
	local ok, err = Diplomacy.canIntervene(world, nation.tag, war)
	if not ok then
		return false, err
	end
	Diplomacy.intervene(world, nation.tag, war)
	return true
end

handlers.createFaction = function(world, nation, a)
	if nation.faction then
		return false, "Already in a faction"
	end
	if nation.pc < Config.CREATE_FACTION_COST then
		return false, "Not enough political capital"
	end
	if not nation.major and world.tension < 30 then
		return false, "Minor nations need 30% world tension to found a faction"
	end
	local name = if isStr(a.name, 32) and #a.name >= 3 then a.name else (nation.adjective .. " Alliance")
	nation.pc -= Config.CREATE_FACTION_COST
	Diplomacy.createFaction(world, nation, name)
	return true
end

handlers.invite = function(world, nation, a)
	local target = otherNation(world, nation.tag, a.target)
	if not target then
		return false, "Invalid target"
	end
	local result, err = Diplomacy.invite(world, nation.tag, target.tag)
	if not result then
		return false, err
	end
	return true, if result == "pending" then "Invitation sent" else target.name .. " joined your faction"
end

handlers.requestJoin = function(world, nation, a)
	local target = otherNation(world, nation.tag, a.target)
	if not target then
		return false, "Invalid target"
	end
	local result, err = Diplomacy.requestJoin(world, nation.tag, target.tag)
	if not result then
		return false, err
	end
	return true, if result == "pending" then "Request sent" else "Joined the faction"
end

handlers.respondInvite = function(world, nation, a)
	if not isInt(a.faction) then
		return false, "Invalid invitation"
	end
	local key = tostring(a.faction)
	local inv = nation.pendingInvites[key]
	if not inv then
		return false, "Invitation not found"
	end
	nation.pendingInvites[key] = nil
	if a.accept == true then
		local faction = world.factions[a.faction]
		if not faction or nation.faction then
			return false, "Cannot join"
		end
		Diplomacy.addToFaction(world, faction, nation.tag)
	end
	return true
end

handlers.respondJoin = function(world, nation, a)
	if not isStr(a.tag, 8) or not nation.pendingJoinRequests[a.tag] then
		return false, "Request not found"
	end
	nation.pendingJoinRequests[a.tag] = nil
	if a.accept == true then
		local faction = nation.faction and world.factions[nation.faction]
		local requester = world.nations[a.tag]
		if not faction or faction.leader ~= nation.tag or not requester or requester.faction or requester.eliminated then
			return false, "Cannot accept"
		end
		Diplomacy.addToFaction(world, faction, a.tag)
	end
	return true
end

handlers.respondAccess = function(world, nation, a)
	if not isStr(a.tag, 8) or not nation.pendingAccessRequests[a.tag] then
		return false, "Request not found"
	end
	nation.pendingAccessRequests[a.tag] = nil
	if a.accept == true and not Relations.isAtWar(world, nation.tag, a.tag) then
		nation.accessGiven[a.tag] = true
		Relations.invalidate(world)
	end
	return true
end

handlers.leaveFaction = function(world, nation)
	if not nation.faction then
		return false, "Not in a faction"
	end
	Diplomacy.leaveFaction(world, nation.tag)
	return true
end

handlers.guarantee = function(world, nation, a)
	local target = otherNation(world, nation.tag, a.target)
	if not target then
		return false, "Invalid target"
	end
	if nation.guarantees[target.tag] then
		return false, "Already guaranteed"
	end
	if Relations.isAtWar(world, nation.tag, target.tag) then
		return false, "You are at war with them"
	end
	if nation.pc < Config.GUARANTEE_COST then
		return false, "Not enough political capital"
	end
	nation.pc -= Config.GUARANTEE_COST
	Diplomacy.guarantee(world, nation.tag, target.tag)
	return true
end

handlers.requestAccess = function(world, nation, a)
	local target = otherNation(world, nation.tag, a.target)
	if not target then
		return false, "Invalid target"
	end
	if target.accessGiven[nation.tag] then
		return false, "You already have access"
	end
	if Relations.isAtWar(world, nation.tag, target.tag) then
		return false, "You are at war with them"
	end
	if nation.pc < Config.ACCESS_COST then
		return false, "Not enough political capital"
	end
	nation.pc -= Config.ACCESS_COST
	local result, err = Diplomacy.requestAccess(world, nation.tag, target.tag)
	if not result then
		return false, err
	end
	Relations.invalidate(world)
	return true, if result == "pending" then "Request sent" else "Access granted"
end

handlers.improveRelations = function(world, nation, a)
	local target = otherNation(world, nation.tag, a.target)
	if not target then
		return false, "Invalid target"
	end
	if nation.pc < Config.IMPROVE_RELATIONS_COST then
		return false, "Not enough political capital"
	end
	nation.pc -= Config.IMPROVE_RELATIONS_COST
	Diplomacy.addOpinion(world, nation.tag, target.tag, 10)
	Diplomacy.addOpinion(world, target.tag, nation.tag, 15)
	return true
end

---------------------------------------------------------------------------

function Commands.execute(world, tag: string, name: string, args): (boolean, string?)
	local handler = type(name) == "string" and handlers[name]
	if not handler then
		return false, "Unknown command"
	end
	local nation = world.nations[tag]
	if not nation or nation.eliminated then
		return false, "Your nation no longer exists"
	end
	if world.gameOver then
		return false, "The campaign is over"
	end
	if type(args) ~= "table" then
		args = {}
	end
	local ok, result, msg = pcall(handler, world, nation, args)
	if not ok then
		warn("[WarHeart] command " .. name .. " failed: " .. tostring(result))
		return false, "Command failed"
	end
	return result == true, msg
end

Commands.handlers = handlers

return Commands
