--[[
	Economy: resources, trade, consumer goods, construction and production.
]]

local Config = require(script.Parent.Parent.Config)
local Equipment = require(script.Parent.Parent.Data.Equipment)
local Buildings = require(script.Parent.Parent.Data.Buildings)
local Laws = require(script.Parent.Parent.Data.Laws)
local Modifiers = require(script.Parent.Modifiers)
local Relations = require(script.Parent.Relations)
local Events = require(script.Parent.Events)

local Economy = {}

local RESOURCES = Equipment.RESOURCES

---------------------------------------------------------------------------
-- State ownership helpers
---------------------------------------------------------------------------

function Economy.invalidateOwnership(world)
	world._statesByOwner = nil
end

function Economy.ownedStates(world, tag: string)
	if not world._statesByOwner then
		local by = {}
		for _, st in world.map.states do
			by[st.owner] = by[st.owner] or {}
			table.insert(by[st.owner], st)
		end
		world._statesByOwner = by
	end
	return world._statesByOwner[tag] or {}
end

-- A state works for its owner only while the owner holds its capital.
function Economy.stateActive(world, st): boolean
	return world.map.provinces[st.capital].controller == st.owner
end

function Economy.isCore(st, tag: string): boolean
	return st.cores[tag] == true
end

function Economy.maxSlots(world, st): number
	local owner = world.nations[st.owner]
	local bonus = owner and Modifiers.get(owner, "building_slots") or 0
	return math.min(Config.BASE_BUILDING_SLOTS_MAX, st.slots + bonus)
end

function Economy.usedSlots(st): number
	return st.civ + st.mil + st.refinery
end

function Economy.queuedSlots(nation, stateId: number): number
	local n = 0
	for _, e in nation.construction do
		if e.target == stateId and Buildings[e.building].slot then
			n += 1
		end
	end
	return n
end

function Economy.queuedLevels(nation, building: string, target: number): number
	local n = 0
	for _, e in nation.construction do
		if e.target == target and e.building == building then
			n += 1
		end
	end
	return n
end

---------------------------------------------------------------------------
-- Equipment helpers
---------------------------------------------------------------------------

function Economy.isUnlocked(nation, eq): boolean
	return eq.unlock == nil or nation.research.done[eq.unlock] == true
end

function Economy.stockOf(nation, archetype: string): number
	local n = 0
	for _, eq in Equipment.byArchetype[archetype] or {} do
		n += math.floor(nation.stockpile[eq.id] or 0)
	end
	return n
end

-- Removes up to `amount` whole units of an archetype from the stockpile,
-- best tier first. Returns { [eqId] = count } and the total taken.
function Economy.takeEquipment(nation, archetype: string, amount: number)
	local taken, total = {}, 0
	if amount <= 0 then
		return taken, 0
	end
	for _, eq in Equipment.byArchetype[archetype] or {} do
		local have = math.floor(nation.stockpile[eq.id] or 0)
		if have > 0 then
			local t = math.min(have, amount - total)
			if t > 0 then
				nation.stockpile[eq.id] -= t
				taken[eq.id] = t
				total += t
			end
		end
		if total >= amount then
			break
		end
	end
	return taken, total
end

function Economy.returnEquipment(nation, items)
	for id, count in items do
		nation.stockpile[id] = (nation.stockpile[id] or 0) + count
	end
end

---------------------------------------------------------------------------
-- Output modifiers
---------------------------------------------------------------------------

function Economy.stabilityFactor(nation): number
	local s = nation.stability
	if s < 0.5 then
		return -(0.5 - s) * 0.6
	end
	return (s - 0.5) * 0.2
end

local function exportRate(nation): number
	local law = Laws.byId[nation.laws.trade]
	return law and law.export or 0
end

---------------------------------------------------------------------------
-- Daily world economy
---------------------------------------------------------------------------

local function computeProduction(world, nation)
	local produced = { steel = 0, oil = 0, rubber = 0 }
	local civ, mil, ref = 0, 0, 0
	local resMult = 1 + Modifiers.get(nation, "resource_output")
	local recruitable = 0
	local lawRate = (Laws.byId[nation.laws.conscription] or {}).recruitable or 0.02
	local rate = lawRate + Modifiers.get(nation, "recruitable_pop")
	-- factories in occupied (non-core) states only half work for the occupier
	local ncCiv, ncMil, ncRef = 0, 0, 0
	for _, st in Economy.ownedStates(world, nation.tag) do
		local core = Economy.isCore(st, nation.tag)
		if Economy.stateActive(world, st) then
			if core then
				civ += st.civ
				mil += st.mil
				ref += st.refinery
			else
				ncCiv += st.civ
				ncMil += st.mil
				ncRef += st.refinery
			end
			local infraMult = 0.7 + 0.1 * st.infra
			local coreMult = if core then 1 else 0.5
			for _, r in RESOURCES do
				produced[r] += st.resources[r] * infraMult * resMult * coreMult
			end
		end
		recruitable += st.pop * rate * (if core then 1 else 0.2)
	end
	local share = Config.NON_CORE_FACTORY_SHARE
	civ += math.floor(ncCiv * share)
	mil += math.floor(ncMil * share)
	ref += math.floor(ncRef * share)
	local refOut = Buildings.refinery.output
	produced.oil += ref * refOut.oil
	produced.rubber += ref * refOut.rubber
	local eco = nation.economy
	eco.civTotal, eco.milTotal, eco.refineries = civ, mil, ref
	eco.produced = produced
	nation.recruitable = math.floor(recruitable)
	nation.manpower = math.max(0, nation.recruitable - nation.manpowerUsed)
end

local function validateTrades(world)
	-- marketable resources per seller
	local sold = {}
	for id, tr in world.trades do
		local seller, buyer = world.nations[tr.seller], world.nations[tr.buyer]
		local valid = seller and buyer and not seller.eliminated and not buyer.eliminated
			and not Relations.isAtWar(world, tr.seller, tr.buyer)
		if valid then
			local key = tr.seller .. ":" .. tr.resource
			local market = seller.economy.produced[tr.resource] * exportRate(seller)
			local already = sold[key] or 0
			if already + tr.amount > market + 0.001 then
				local allowed = math.floor(market - already)
				if allowed <= 0 then
					valid = false
				else
					tr.amount = allowed
				end
			end
			if valid then
				sold[key] = already + tr.amount
			end
		end
		if not valid then
			world.trades[id] = nil
			if buyer then
				Events.push(world, tr.buyer, "warning", "Trade cancelled",
					string.format("Your import of %s from %s was cancelled.", tr.resource, seller and seller.name or tr.seller))
			end
		end
	end
end

local function settleNation(world, nation)
	local eco = nation.economy
	local exported = { steel = 0, oil = 0, rubber = 0 }
	local imported = { steel = 0, oil = 0, rubber = 0 }
	local tradeCost, soldTotal = 0, 0
	for _, tr in world.trades do
		if tr.buyer == nation.tag then
			imported[tr.resource] += tr.amount
			tradeCost += math.ceil(tr.amount / Config.RESOURCES_PER_TRADE_FACTORY)
		elseif tr.seller == nation.tag then
			exported[tr.resource] += tr.amount
			soldTotal += tr.amount
		end
	end
	local available = {}
	for _, r in RESOURCES do
		available[r] = math.max(0, eco.produced[r] - exported[r] + imported[r])
	end
	eco.exported, eco.imported, eco.available = exported, imported, available
	eco.marketable = {}
	for _, r in RESOURCES do
		eco.marketable[r] = math.max(0, math.floor(eco.produced[r] * exportRate(nation)) - exported[r])
	end
	local law = Laws.byId[nation.laws.economy]
	local rate = math.clamp((law and law.consumer or 0.3) + Modifiers.get(nation, "consumer_goods"), 0, 0.9)
	eco.consumer = math.floor((eco.civTotal + eco.milTotal) * rate + 0.5)
	eco.tradeCost = tradeCost
	eco.tradeGain = math.floor(soldTotal / (Config.RESOURCES_PER_TRADE_FACTORY * 2))
	eco.availableCivs = math.max(0, eco.civTotal - eco.consumer - tradeCost + eco.tradeGain)
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------

local function completeBuilding(world, nation, entry): boolean
	local b = Buildings[entry.building]
	if b.scope == "province" then
		local p = world.map.provinces[entry.target]
		if p.owner ~= nation.tag or p.controller ~= nation.tag then
			return false
		end
		p.fort = math.min(Config.MAX_FORT, p.fort + 1)
		world._provDirty[p.id] = true
		return true
	end
	local st = world.map.states[entry.target]
	if st.owner ~= nation.tag or not Economy.stateActive(world, st) then
		return false
	end
	if entry.building == "infrastructure" then
		st.infra = math.min(Config.MAX_INFRA, st.infra + 1)
	elseif b.slot then
		if Economy.usedSlots(st) >= Economy.maxSlots(world, st) then
			return false
		end
		if entry.building == "civilian_factory" then
			st.civ += 1
		elseif entry.building == "military_factory" then
			st.mil += 1
		elseif entry.building == "refinery" then
			st.refinery += 1
		end
	end
	world._stateDirty[st.id] = true
	return true
end

local function targetName(world, entry): string
	local b = Buildings[entry.building]
	if b.scope == "province" then
		local p = world.map.provinces[entry.target]
		return world.map.states[p.state].name
	end
	return world.map.states[entry.target].name
end

local function runConstruction(world, nation)
	local eco = nation.economy
	local remaining = eco.availableCivs
	local speedBase = 1 + Modifiers.get(nation, "construction_speed") + Economy.stabilityFactor(nation)
	local milBonus = Modifiers.get(nation, "mil_construction")
	local i = 1
	while i <= #nation.construction do
		local entry = nation.construction[i]
		local assigned = math.min(Config.MAX_FACTORIES_PER_PROJECT, remaining)
		remaining -= assigned
		entry.factories = assigned
		local removed = false
		if assigned > 0 then
			local b = Buildings[entry.building]
			local stId = if b.scope == "province" then world.map.provinces[entry.target].state else entry.target
			local st = world.map.states[stId]
			local infraMult = 1 + 0.05 * (st.infra - 3)
			local speed = speedBase + (if entry.building == "military_factory" then milBonus else 0)
			entry.progress += assigned * Config.CONSTRUCTION_PER_FACTORY * math.max(0.1, speed) * infraMult
			if entry.progress >= entry.cost then
				local ok = completeBuilding(world, nation, entry)
				table.remove(nation.construction, i)
				removed = true
				if ok then
					Events.push(world, nation.tag, "construction", b.name .. " completed",
						"Construction finished in " .. targetName(world, entry) .. ".")
				else
					Events.push(world, nation.tag, "warning", b.name .. " cancelled",
						"The site in " .. targetName(world, entry) .. " is no longer available.")
				end
			end
		end
		if not removed then
			i += 1
		end
	end
end

---------------------------------------------------------------------------
-- Production
---------------------------------------------------------------------------

function Economy.efficiencyCap(nation): number
	return math.min(1, Config.EFFICIENCY_BASE_CAP + Modifiers.get(nation, "efficiency_cap"))
end

local function runProduction(world, nation)
	local eco = nation.economy
	local remainingFactories = eco.milTotal
	local avail = table.clone(eco.available)
	local used = { steel = 0, oil = 0, rubber = 0 }
	local cap = Economy.efficiencyCap(nation)
	local growth = Config.EFFICIENCY_GROWTH * (1 + Modifiers.get(nation, "efficiency_growth"))
	local outMult = math.max(0.1, 1 + Modifiers.get(nation, "production_output") + Economy.stabilityFactor(nation))
	local demand = { steel = 0, oil = 0, rubber = 0 }
	for _, line in nation.production do
		local f = math.min(line.factories, remainingFactories)
		remainingFactories -= f
		line.active = f
		local eq = Equipment.byId[line.equipment]
		for r, per in eq.resources do
			demand[r] += per * f
		end
	end
	for _, line in nation.production do
		local eq = Equipment.byId[line.equipment]
		local f = line.active
		local fraction = 1
		if f > 0 then
			for r, per in eq.resources do
				local need = per * f
				local got = math.min(need, avail[r])
				avail[r] -= got
				used[r] += got
				if need > 0 then
					fraction = math.min(fraction, got / need)
				end
			end
		end
		line.resourceFraction = fraction
		local resMult = 1 - Config.RESOURCE_SHORTAGE_PENALTY * (1 - fraction)
		local ic = f * Config.PRODUCTION_PER_FACTORY * line.efficiency * outMult * resMult
		local units = ic / eq.cost
		nation.stockpile[eq.id] = (nation.stockpile[eq.id] or 0) + units
		line.output = units
		nation.producedTotal[eq.id] = (nation.producedTotal[eq.id] or 0) + units
		if f > 0 then
			line.efficiency = math.min(cap, line.efficiency + growth * (cap - line.efficiency) + 0.0015)
		else
			line.efficiency = math.max(Config.EFFICIENCY_START, line.efficiency - 0.01)
		end
	end
	eco.resourceDemand = demand
	eco.resourceUsed = used
	eco.unassignedMil = math.max(0, eco.milTotal - Economy.assignedFactories(nation))
end

function Economy.assignedFactories(nation): number
	local n = 0
	for _, line in nation.production do
		n += line.factories
	end
	return n
end

function Economy.dailyWorld(world)
	for _, nation in world.nations do
		if not nation.eliminated then
			computeProduction(world, nation)
		end
	end
	validateTrades(world)
	for _, nation in world.nations do
		if not nation.eliminated then
			settleNation(world, nation)
			runConstruction(world, nation)
			runProduction(world, nation)
		end
	end
end

-- Refresh derived numbers without advancing time (used after commands).
function Economy.refresh(world, nation)
	computeProduction(world, nation)
	settleNation(world, nation)
end

---------------------------------------------------------------------------
-- Effects used by agendas and decisions
---------------------------------------------------------------------------

local function coreStates(world, nation)
	local out = {}
	for _, st in Economy.ownedStates(world, nation.tag) do
		if Economy.isCore(st, nation.tag) and Economy.stateActive(world, st) then
			table.insert(out, st)
		end
	end
	return out
end

function Economy.addFactories(world, nation, building: string, count: number): number
	local added = 0
	for _ = 1, count do
		local best, bestScore = nil, -math.huge
		for _, st in coreStates(world, nation) do
			local free = Economy.maxSlots(world, st) - Economy.usedSlots(st) - Economy.queuedSlots(nation, st.id)
			if free > 0 then
				local score = free * 1e6 + st.pop
				if score > bestScore then
					best, bestScore = st, score
				end
			end
		end
		if not best then
			-- expand the capital state's slots rather than wasting the bonus
			local cap = world.map.provinces[nation.capital]
			best = world.map.states[cap.state]
			if best.owner ~= nation.tag then
				break
			end
			best.slots += 1
		end
		if building == "civilian_factory" then
			best.civ += 1
		elseif building == "military_factory" then
			best.mil += 1
		elseif building == "refinery" then
			best.refinery += 1
		end
		world._stateDirty[best.id] = true
		added += 1
	end
	return added
end

function Economy.addInfra(world, nation, count: number)
	local states = coreStates(world, nation)
	table.sort(states, function(a, b)
		if a.infra ~= b.infra then
			return a.infra < b.infra
		end
		return a.pop > b.pop
	end)
	for i = 1, math.min(count, #states) do
		states[i].infra = math.min(Config.MAX_INFRA, states[i].infra + 1)
		world._stateDirty[states[i].id] = true
	end
end

function Economy.addResource(world, nation, resource: string, amount: number)
	local states = coreStates(world, nation)
	local best = nil
	for _, st in states do
		if best == nil or st.resources[resource] > best.resources[resource] then
			best = st
		end
	end
	if best then
		best.resources[resource] += amount
		world._stateDirty[best.id] = true
	end
end

function Economy.borderProvinces(world, tag: string, facing: string?)
	local out = {}
	local provinces = world.map.provinces
	for _, p in provinces do
		if p.owner == tag and p.controller == tag then
			for _, nb in p.neighbors do
				local o = provinces[nb].owner
				if o ~= tag and (facing == nil or o == facing) then
					table.insert(out, p)
					break
				end
			end
		end
	end
	return out
end

function Economy.addForts(world, nation, level: number, facing: string?)
	for _, p in Economy.borderProvinces(world, nation.tag, facing) do
		p.fort = math.min(Config.MAX_FORT, p.fort + level)
		world._provDirty[p.id] = true
	end
end

return Economy
