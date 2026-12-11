--[[
	AI: decision making for nations without a player. Uses the same Commands
	interface as players, so the AI can never do anything a player cannot.

	A full "think" runs every few days per nation (staggered); fast reactions
	such as army orders run through Orders.tick.
]]

local Config = require(script.Parent.Parent.Config)
local Equipment = require(script.Parent.Parent.Data.Equipment)
local Technologies = require(script.Parent.Parent.Data.Technologies)
local Agendas = require(script.Parent.Parent.Data.Agendas)
local Laws = require(script.Parent.Parent.Data.Laws)
local NationsData = require(script.Parent.Parent.Data.Nations)
local Commands = require(script.Parent.Commands)
local Economy = require(script.Parent.Economy)
local Military = require(script.Parent.Military)
local Research = require(script.Parent.Research)
local Politics = require(script.Parent.Politics)
local Diplomacy = require(script.Parent.Diplomacy)
local Relations = require(script.Parent.Relations)

local AI = {}

local function exec(world, tag, name, args)
	return Commands.execute(world, tag, name, args)
end

local function personality(nation)
	local data = NationsData.byTag[nation.tag]
	return data and data.ai or { aggression = 0.3, focus = "balanced", allies = {}, rivals = {} }
end

---------------------------------------------------------------------------
-- Strength estimates
---------------------------------------------------------------------------

function AI.armyPower(world, tag: string): number
	local p = 0
	for _, d in world.divisions do
		if d.nation == tag then
			p += (d.stats.soft + d.stats.hard + d.stats.defense * 0.5 + d.stats.breakthrough * 0.5) * d.strength
		end
	end
	return p
end

local function sidePower(world, tag: string, cache)
	local total = 0
	for ally in Relations.allySet(world, tag) do
		if not world.nations[ally].eliminated then
			cache[ally] = cache[ally] or AI.armyPower(world, ally)
			total += cache[ally]
		end
	end
	return total
end

local function neighbors(world, tag: string)
	local provinces = world.map.provinces
	local out = {}
	for _, p in provinces do
		if p.owner == tag then
			for _, nb in p.neighbors do
				local o = provinces[nb].owner
				if o ~= tag then
					out[o] = (out[o] or 0) + 1
				end
			end
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Research
---------------------------------------------------------------------------

local FOCUS_WEIGHTS = {
	military = { infantry = 1.2, support = 1.0, artillery = 1.1, armor = 1.3, air = 1.0, industry = 1.0, engineering = 0.7 },
	industry = { infantry = 0.9, support = 0.8, artillery = 0.9, armor = 0.8, air = 0.9, industry = 1.5, engineering = 1.1 },
	balanced = { infantry = 1.0, support = 0.9, artillery = 1.0, armor = 1.0, air = 0.9, industry = 1.3, engineering = 0.9 },
}

local KEY_TECHS = {
	construction_1 = 4, construction_2 = 3, assembly_lines = 4, mass_production = 3, zoning_1 = 3,
	inf_gear_2 = 3, artillery_2 = 2, computing = 2, excavation_1 = 2, motorized = 1, light_tank_1 = 1,
	medium_tank_1 = 2, fighter_1 = 1, antitank_1 = 1, radio = 1, recon = 1, field_hospital = 1,
}

local function chooseResearch(world, nation, pers)
	local weights = FOCUS_WEIGHTS[pers.focus] or FOCUS_WEIGHTS.balanced
	local year = Research.currentYear(world)
	for slot = 1, nation.research.slots do
		if not nation.research.active[slot] then
			local best, bestScore = nil, -math.huge
			for _, tech in Technologies.list do
				if Research.canResearch(nation, tech.id) then
					local ahead = tech.year - year
					local score = 10 * (weights[tech.category] or 1) - math.max(0, ahead) * 6 + (KEY_TECHS[tech.id] or 0) * 3
					score += world.rng:next() * 2
					if score > bestScore then
						best, bestScore = tech, score
					end
				end
			end
			if best then
				exec(world, nation.tag, "research", { slot = slot, tech = best.id })
			end
		end
	end
end

---------------------------------------------------------------------------
-- Politics
---------------------------------------------------------------------------

local function chooseAgenda(world, nation, pers)
	if nation.agenda.current then
		return
	end
	local best, bestScore = nil, -math.huge
	for _, a in Agendas.forNation(nation.tag) do
		if Politics.agendaAvailable(world, nation, a.id) then
			local score = (a.ai or 5) + world.rng:next() * 2
			if a.owner then
				score += 2
			end
			local suits = (pers.focus == "military" and string.sub(a.id, 1, 4) == "army")
				or (pers.focus == "industry" and string.sub(a.id, 1, 3) == "ind")
			if suits then
				score += 2
			end
			if score > bestScore then
				best, bestScore = a, score
			end
		end
	end
	if best then
		exec(world, nation.tag, "agenda", { id = best.id })
	end
end

local ADVISOR_PRIORITY = {
	military = { "arms_minister", "chief_offense", "industrialist", "drillmaster", "propagandist", "chief_staff" },
	industry = { "industrialist", "academic", "arms_minister", "unifier", "chief_defense", "quartermaster" },
	balanced = { "industrialist", "arms_minister", "academic", "chief_defense", "strategist", "chief_staff" },
}

local function managePolitics(world, nation, pers)
	local atWar = Relations.atWar(world, nation.tag)
	-- economy law: mobilise as tension rises
	local ecoLaws = Laws.byCategory.economy
	local current = Laws.byId[nation.laws.economy]
	local nextLaw = ecoLaws[current.order + 1]
	local wantMobilise = atWar or world.tension > 20 or pers.aggression > 0.5
	if nextLaw and nextLaw.id ~= "total_war" and wantMobilise and nation.pc >= Config.LAW_CHANGE_COST + 20 then
		if Politics.canChangeLaw(world, nation, nextLaw.id) then
			exec(world, nation.tag, "law", { id = nextLaw.id })
			return
		end
	end
	-- conscription when manpower runs low
	local conLaws = Laws.byCategory.conscription
	local con = Laws.byId[nation.laws.conscription]
	local nextCon = conLaws[con.order + 1]
	local lowManpower = nation.manpower < 40000 or (atWar and nation.manpower < 100000)
	if nextCon and lowManpower and nation.pc >= Config.LAW_CHANGE_COST then
		if Politics.canChangeLaw(world, nation, nextCon.id) then
			exec(world, nation.tag, "law", { id = nextCon.id })
			return
		end
	end
	-- advisors
	if nation.pc >= Config.ADVISOR_COST + 60 then
		for _, id in ADVISOR_PRIORITY[pers.focus] or ADVISOR_PRIORITY.balanced do
			if Politics.canHire(nation, id) then
				exec(world, nation.tag, "hire", { id = id })
				return
			end
		end
	end
	-- decisions
	if atWar and nation.warSupport < 0.5 then
		exec(world, nation.tag, "decision", { id = "war_bonds" })
	end
	if nation.stability < 0.45 then
		exec(world, nation.tag, "decision", { id = "propaganda" })
	end
	if atWar and nation.economy.civTotal > 8 then
		exec(world, nation.tag, "decision", { id = "emergency_conversion" })
	end
	if nation.pc > 400 then
		exec(world, nation.tag, "decision", { id = "army_drills" })
	end
	-- doctrine
	local school = nation.doctrine.school or (if pers.focus == "military" then "lightning_drive"
		elseif nation.major then "thunder_barrage" else "iron_wall")
	local cost = Politics.nextDoctrineCost(nation, school)
	if cost and nation.armyXP >= cost + 10 then
		exec(world, nation.tag, "doctrine", { school = school })
	end
end

---------------------------------------------------------------------------
-- Economy
---------------------------------------------------------------------------

local function chooseBuildState(world, nation, building)
	local best, bestScore = nil, -math.huge
	for _, st in Economy.ownedStates(world, nation.tag) do
		if Economy.isCore(st, nation.tag) and Commands.canBuild(world, nation, building, st.id) then
			local free = Economy.maxSlots(world, st) - Economy.usedSlots(st) - Economy.queuedSlots(nation, st.id)
			local score = st.infra * 10 + free + st.pop / 1e6
			if score > bestScore then
				best, bestScore = st, score
			end
		end
	end
	return best
end

local function manageConstruction(world, nation, pers)
	local eco = nation.economy
	local wanted = math.ceil(eco.availableCivs / Config.MAX_FACTORIES_PER_PROJECT) + 1
	local atWar = Relations.atWar(world, nation.tag)
	local tries = 0
	while #nation.construction < wanted and tries < 6 do
		tries += 1
		local civPhaseEnd = if pers.aggression > 0.6 then 365 else (if nation.major then 365 * 2 else 365 * 1.5)
		local building
		if atWar or world.day > civPhaseEnd or world.tension > 45 then
			building = "military_factory"
			if eco.availableCivs < 10 and world.rng:chance(0.3) then
				building = "civilian_factory"
			end
		else
			building = if world.rng:chance(0.85) then "civilian_factory" else "military_factory"
		end
		-- fuel shortages: refineries
		if nation.research.done.synthetics and (eco.resourceDemand.oil or 0) > (eco.available.oil or 0) + 2
			and world.rng:chance(0.4) then
			building = "refinery"
		end
		local st = chooseBuildState(world, nation, building)
		if not st then
			-- no slots: improve infrastructure instead
			local best = nil
			for _, s in Economy.ownedStates(world, nation.tag) do
				if Economy.isCore(s, nation.tag) and Commands.canBuild(world, nation, "infrastructure", s.id) then
					if best == nil or s.slots > best.slots then
						best = s
					end
				end
			end
			if best then
				exec(world, nation.tag, "build", { building = "infrastructure", target = best.id })
			else
				break
			end
		else
			exec(world, nation.tag, "build", { building = building, target = st.id })
		end
	end
	-- forts against a threatening neighbour
	if not atWar and nation.pc > 0 and #nation.construction < wanted + 2 then
		for tag, other in world.nations do
			if not other.eliminated and (other.wargoals[nation.tag] or (other.justifying and other.justifying.target == nation.tag)) then
				local border = Economy.borderProvinces(world, nation.tag, tag)
				table.sort(border, function(a, b)
					return a.fort < b.fort
				end)
				if border[1] and border[1].fort < 3 then
					exec(world, nation.tag, "build", { building = "fort", target = border[1].id })
				end
				break
			end
		end
	end
end

local function bestUnlocked(nation, archetype)
	for _, e in Equipment.byArchetype[archetype] or {} do
		if Economy.isUnlocked(nation, e) then
			return e
		end
	end
	return nil
end

local function productionPlan(world, nation, pers)
	local atWar = Relations.atWar(world, nation.tag)
	local plan = {
		infantry = 0.34,
		support = 0.07,
		artillery = 0.15,
		antitank = 0.04,
		truck = 0.05,
		light_tank = 0.0,
		medium_tank = 0.0,
		fighter = 0.12,
		cas = 0.05,
		antiair = 0.03,
	}
	if bestUnlocked(nation, "medium_tank") then
		plan.medium_tank = 0.15
	elseif bestUnlocked(nation, "light_tank") then
		plan.light_tank = 0.12
	end
	if pers.focus == "military" then
		plan.medium_tank *= 1.3
		plan.light_tank *= 1.3
	end
	if atWar then
		plan.infantry += 0.06
	end
	-- avoid overproducing small arms
	if Economy.stockOf(nation, "infantry") > 6000 then
		plan.infantry *= 0.4
	end
	local out, total = {}, 0
	for arch, w in plan do
		if w > 0 and bestUnlocked(nation, arch) then
			out[arch] = w
			total += w
		end
	end
	for arch, w in out do
		out[arch] = w / total
	end
	return out
end

local function manageProduction(world, nation, pers)
	local mil = nation.economy.milTotal
	if mil <= 0 then
		return
	end
	-- upgrade lines to the best design
	for _, line in nation.production do
		local eq = Equipment.byId[line.equipment]
		local best = bestUnlocked(nation, eq.archetype)
		if best and best.tier > eq.tier then
			exec(world, nation.tag, "changeLine", { id = line.id, equipment = best.id })
		end
	end
	local plan = productionPlan(world, nation, pers)
	local current = {}
	for _, line in nation.production do
		local arch = Equipment.byId[line.equipment].archetype
		current[arch] = (current[arch] or 0) + line.factories
	end
	-- trim archetypes well above their share
	for _, line in nation.production do
		local arch = Equipment.byId[line.equipment].archetype
		local want = math.floor(mil * (plan[arch] or 0) + 0.5)
		if current[arch] - want >= 2 then
			local cut = math.min(line.factories, current[arch] - want)
			exec(world, nation.tag, "setLine", { id = line.id, factories = line.factories - cut })
			current[arch] -= cut
		end
	end
	for i = #nation.production, 1, -1 do
		local line = nation.production[i]
		if line.factories == 0 then
			exec(world, nation.tag, "removeLine", { id = line.id })
		end
	end
	-- fill free factories where the plan is short
	local free = mil - Economy.assignedFactories(nation)
	local guard = 0
	while free > 0 and guard < 20 do
		guard += 1
		local bestArch, bestGap = nil, -math.huge
		for arch, share in plan do
			local gap = mil * share - (current[arch] or 0)
			if gap > bestGap then
				bestArch, bestGap = arch, gap
			end
		end
		if not bestArch then
			break
		end
		local eq = bestUnlocked(nation, bestArch)
		local add = math.max(1, math.min(free, math.ceil(math.max(1, bestGap))))
		local line = nil
		for _, l in nation.production do
			if l.equipment == eq.id and l.factories < Config.MAX_FACTORIES_PER_LINE then
				line = l
				break
			end
		end
		if line then
			add = math.min(add, Config.MAX_FACTORIES_PER_LINE - line.factories)
			exec(world, nation.tag, "setLine", { id = line.id, factories = line.factories + add })
		else
			exec(world, nation.tag, "addLine", { equipment = eq.id, factories = add })
		end
		current[bestArch] = (current[bestArch] or 0) + add
		free = mil - Economy.assignedFactories(nation)
	end
end

local function manageTrade(world, nation, pers)
	local eco = nation.economy
	for _, r in Equipment.RESOURCES do
		local deficit = (eco.resourceDemand[r] or 0) - (eco.available[r] or 0)
		if deficit > 1 and eco.availableCivs > 3 then
			local want = math.ceil(deficit + 1)
			local best, bestScore = nil, -math.huge
			for tag, other in world.nations do
				if tag ~= nation.tag and not other.eliminated and not Relations.isAtWar(world, nation.tag, tag) then
					local market = other.economy.marketable[r] or 0
					if market >= 2 then
						local score = market + Diplomacy.opinion(world, nation.tag, tag) * 0.2
						if table.find(pers.rivals or {}, tag) then
							score -= 30
						end
						if score > bestScore then
							best, bestScore = other, score
						end
					end
				end
			end
			if best then
				local amount = math.min(want, best.economy.marketable[r])
				exec(world, nation.tag, "buy", { seller = best.tag, resource = r, amount = amount })
			end
		elseif deficit < -12 then
			-- cancel an import we no longer need
			for id, tr in world.trades do
				if tr.buyer == nation.tag and tr.resource == r and tr.amount <= -deficit - 4 then
					exec(world, nation.tag, "cancelTrade", { id = id })
					break
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Army
---------------------------------------------------------------------------

local function ensureTemplates(world, nation)
	local hasArmor, hasMedium = false, false
	local armorTpl = nil
	for id, tpl in nation.templates do
		if tpl.name == "Armoured Division" then
			armorTpl = id
			hasArmor = true
			for _, b in tpl.line do
				if b == "medium_armor" then
					hasMedium = true
				end
			end
		end
	end
	local motor = if nation.research.done.motorized then "motorized" else "infantry"
	if not hasArmor and nation.research.done.light_tank_1 then
		local line = { "light_armor", "light_armor", "light_armor", motor, motor, motor }
		nation.armyXP += Military.templateEditCost(nil, line, { "engineers" })
		exec(world, nation.tag, "createTemplate", { name = "Armoured Division", line = line, support = { "engineers" } })
	elseif hasArmor and not hasMedium and nation.research.done.medium_tank_1 then
		local line = { "medium_armor", "medium_armor", "medium_armor", "medium_armor", motor, motor, motor }
		local support = { "engineers" }
		if nation.research.done.recon then
			table.insert(support, "recon")
		end
		nation.armyXP += Military.templateEditCost(nation.templates[armorTpl], line, support)
		exec(world, nation.tag, "editTemplate", { id = armorTpl, name = "Armoured Division", line = line, support = support })
	end
end

local function manageRecruitment(world, nation, pers)
	local divCount = 0
	for _, d in world.divisions do
		if d.nation == nation.tag then
			divCount += 1
		end
	end
	local atWar = Relations.atWar(world, nation.tag)
	local mil = nation.economy.milTotal
	local target = (if nation.major then 22 else 9) + mil * (if atWar then 1.3 else 0.9)
	if #nation.recruitQueue >= 4 or divCount + #nation.recruitQueue >= target then
		return
	end
	if nation.manpower < 12000 then
		return
	end
	if Economy.stockOf(nation, "infantry") < 300 and #nation.recruitQueue > 0 then
		return
	end
	local templates = {}
	for id, tpl in nation.templates do
		templates[tpl.name] = id
	end
	local choice = templates["Assault Division"] or templates["Infantry Division"]
	local roll = world.rng:next()
	if templates["Armoured Division"] and roll < 0.25 then
		choice = templates["Armoured Division"]
	elseif roll < 0.55 and templates["Infantry Division"] then
		choice = templates["Infantry Division"]
	end
	if not choice then
		choice = next(nation.templates)
	end
	if choice then
		exec(world, nation.tag, "recruit", { template = choice, count = if atWar then 2 else 1 })
	end
end

local function organiseArmies(world, nation)
	local armies = {}
	for _, army in world.armies do
		if army.nation == nation.tag then
			table.insert(armies, army)
		end
	end
	table.sort(armies, function(a, b)
		return a.id < b.id
	end)
	local loose = {}
	for _, d in Military.divisionsOf(world, nation.tag) do
		if not d.armyId or not world.armies[d.armyId] then
			table.insert(loose, d.id)
		end
	end
	for _, id in loose do
		local placed = false
		for _, army in armies do
			if #army.divisions < Config.MAX_DIVISIONS_PER_ARMY then
				Military.assignToArmy(world, army, world.divisions[id])
				placed = true
				break
			end
		end
		if not placed then
			local army = Military.createArmy(world, nation, string.format("%d. Army", #armies + 1), { id })
			table.insert(armies, army)
		end
	end
	-- remove empty armies, staff generals
	local used = {}
	for _, army in armies do
		if #army.divisions == 0 then
			world.armies[army.id] = nil
		elseif army.general then
			used[army.general] = true
		end
	end
	for _, army in armies do
		if world.armies[army.id] and not army.general then
			for _, g in nation.generals do
				if not used[g.id] then
					army.general = g.id
					used[g.id] = true
					break
				end
			end
		end
	end
	local out = {}
	for _, army in armies do
		if world.armies[army.id] then
			table.insert(out, army)
		end
	end
	return out
end

local function assignArmyOrders(world, nation, pers, armies)
	if #armies == 0 then
		return
	end
	local cache = {}
	local myPower = sidePower(world, nation.tag, cache)
	local enemies = {}
	local nbs = neighbors(world, nation.tag)
	for e in Relations.enemySet(world, nation.tag) do
		if not world.nations[e].eliminated then
			-- only enemies we can actually reach (sharing a front)
			local front = 0
			for _, p in world.map.provinces do
				if p.controller == nation.tag then
					for _, nb in p.neighbors do
						if world.map.provinces[nb].controller == e then
							front += 1
							break
						end
					end
				end
			end
			if front > 0 then
				table.insert(enemies, { tag = e, front = front, power = cache[e] or AI.armyPower(world, e) })
			end
		end
	end
	table.sort(enemies, function(a, b)
		return a.front > b.front
	end)

	if #enemies > 0 then
		local totalFront = 0
		for _, e in enemies do
			totalFront += e.front
		end
		local idx = 1
		for i, e in enemies do
			local share = math.max(1, math.floor(#armies * e.front / totalFront + 0.5))
			if i == #enemies then
				share = #armies - idx + 1
			end
			-- allies count for less than the nations actually facing each other
			local enemySide = sidePower(world, e.tag, cache)
			local mine = cache[nation.tag] or AI.armyPower(world, nation.tag)
			local theirs = cache[e.tag] or AI.armyPower(world, e.tag)
			local ratio = (mine + 0.35 * (myPower - mine)) / math.max(1, theirs + 0.35 * (enemySide - theirs))
			for k = 1, share do
				local army = armies[idx]
				if not army then
					break
				end
				idx += 1
				local attack = ratio >= (1.3 - pers.aggression * 0.4) or (k > 1 and ratio >= 0.9)
				local order = if attack then "advance" else "hold"
				if army.order.type ~= order or army.order.target ~= e.tag then
					army.order = { type = order, target = e.tag }
				end
			end
		end
		-- any unassigned armies hold against everything
		for i = idx, #armies do
			if armies[i].order.type ~= "hold" or armies[i].order.target ~= nil then
				armies[i].order = { type = "hold", target = nil }
			end
		end
		return
	end

	-- peace: guard the most threatening borders
	local threats = {}
	for tag, count in nbs do
		local other = world.nations[tag]
		if other and not other.eliminated and not Relations.areAllied(world, nation.tag, tag) then
			local threat = count * 0.2 + (cache[tag] or AI.armyPower(world, tag)) / 100
			threat *= 1 - Diplomacy.opinion(world, nation.tag, tag) / 200
			if other.wargoals[nation.tag] or (other.justifying and other.justifying.target == nation.tag) then
				threat *= 3
			end
			if nation.wargoals[tag] then
				threat *= 2
			end
			table.insert(threats, { tag = tag, threat = threat })
		end
	end
	table.sort(threats, function(a, b)
		return a.threat > b.threat
	end)
	for i, army in ipairs(armies) do
		local t = threats[((i - 1) % math.max(1, math.min(#threats, 3))) + 1]
		local target = t and t.tag or nil
		if army.order.type ~= "hold" or army.order.target ~= target then
			army.order = { type = "hold", target = target }
		end
	end
end

local function manageAir(world, nation)
	-- deploy idle aircraft
	for _, eq in Equipment.list do
		if eq.air and math.floor(nation.stockpile[eq.id] or 0) >= Config.AIR_WING_SIZE then
			local cap = world.map.provinces[nation.capital]
			if cap.controller == nation.tag then
				exec(world, nation.tag, "createWing", { equipment = eq.id, state = cap.state })
			end
		end
	end
	-- missions: cover the busiest battle zone in range
	local battleZones = {}
	for provId in world.battles do
		local st = world.map.states[world.map.provinces[provId].state]
		local involved = false
		for _, d in Military.divisionsAt(world, provId) do
			if d.nation == nation.tag then
				involved = true
			end
		end
		local b = world.battles[provId]
		for _, id in b.attackers do
			local d = world.divisions[id]
			if d and d.nation == nation.tag then
				involved = true
			end
		end
		if involved then
			battleZones[st.airZone] = (battleZones[st.airZone] or 0) + 1
		end
	end
	for _, wing in world.airWings do
		if wing.nation == nation.tag then
			local eq = Equipment.byId[wing.equipment]
			local mission = if eq.archetype == "cas" then "cas" else "superiority"
			local bestZone, bestN = nil, 0
			for zone, n in battleZones do
				local st = world.map.states[wing.baseState]
				local z = world.map.airZones[st.airZone]
				if (zone == z.id or table.find(z.neighbors, zone)) and n > bestN then
					bestZone, bestN = zone, n
				end
			end
			if bestZone then
				if wing.zone ~= bestZone or wing.mission ~= mission then
					exec(world, nation.tag, "wingMission", { wing = wing.id, mission = mission, zone = bestZone })
				end
			elseif Relations.atWar(world, nation.tag) and wing.mission == "idle" and mission == "superiority" then
				exec(world, nation.tag, "wingMission", { wing = wing.id, mission = "superiority", zone = wing.zone })
			end
			-- move the base toward the fighting if out of range
			if not bestZone and next(battleZones) then
				for zone in battleZones do
					for _, st in Economy.ownedStates(world, nation.tag) do
						if st.airZone == zone and Economy.stateActive(world, st) then
							exec(world, nation.tag, "rebaseWing", { wing = wing.id, state = st.id })
							break
						end
					end
					break
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Diplomacy
---------------------------------------------------------------------------

local function manageDiplomacy(world, nation, pers)
	local cache = {}
	local atWar = Relations.atWar(world, nation.tag)
	-- long peace breeds ambition: after the third year the bar for war drops
	local restless = math.clamp((world.day - 3 * 365) / 365 * 0.12, 0, 0.5)
	-- declare wars we have goals for when strong enough
	for target in nation.wargoals do
		local t = world.nations[target]
		if t and not t.eliminated and not atWar then
			local mine = sidePower(world, nation.tag, cache)
			local theirs = sidePower(world, target, cache)
			for otherTag, other in world.nations do
				if not other.eliminated and other.guarantees[target] then
					theirs += (cache[otherTag] or AI.armyPower(world, otherTag)) * 0.5
				end
			end
			local need = math.max(0.95, 1.6 - pers.aggression * 0.5 - restless)
			local earliest = 365 * (1.5 - pers.aggression)
			if mine >= theirs * need and world.day > earliest and world.tension >= 15 then
				exec(world, nation.tag, "declareWar", { target = target })
				return
			end
		end
	end
	-- aggressive nations look for new prey
	if not atWar and not nation.justifying and next(nation.wargoals) == nil
		and pers.aggression + restless >= 0.5
		and world.day > 200 and world.rng:chance((pers.aggression + restless) * 0.15) then
		local best, bestScore = nil, -math.huge
		for tag in neighbors(world, nation.tag) do
			local t = world.nations[tag]
			if t and not t.eliminated and not Relations.areAllied(world, nation.tag, tag) then
				local ratio = sidePower(world, nation.tag, cache) / math.max(1, sidePower(world, tag, cache))
				local score = ratio - Diplomacy.opinion(world, nation.tag, tag) / 50
				if table.find(pers.rivals or {}, tag) then
					score += 0.5
				end
				if ratio > 1.2 - restless * 0.6 and score > bestScore then
					best, bestScore = tag, score
				end
			end
		end
		if best then
			exec(world, nation.tag, "justify", { target = best })
		end
	end
	-- rally against a runaway aggressor that borders us
	if nation.pc >= Config.INTERVENE_COST + 20 and world.tension >= Config.INTERVENE_TENSION
		and world.rng:chance(0.25) then
		local nbs = neighbors(world, nation.tag)
		for _, war in world.wars do
			local threat, aggressorPower = false, 0
			for _, a in war.attackers do
				local an = world.nations[a]
				if an and not an.eliminated then
					local pw = cache[a] or AI.armyPower(world, a)
					cache[a] = pw
					aggressorPower += pw
					if nbs[a] and Diplomacy.blocShare(world, a) >= Config.AI_INTERVENE_SHARE
						and Diplomacy.opinion(world, nation.tag, a) < 25 then
						threat = true
					end
				end
			end
			if threat and Diplomacy.canIntervene(world, nation.tag, war) then
				local defenders = 0
				for _, d in war.defenders do
					local dn = world.nations[d]
					if dn and not dn.eliminated then
						defenders += AI.armyPower(world, d)
					end
				end
				local mine = AI.armyPower(world, nation.tag)
				if mine + defenders >= aggressorPower * (0.9 - pers.aggression * 0.3) then
					exec(world, nation.tag, "intervene", { war = war.id })
					return
				end
			end
		end
	end
	-- factions
	if nation.major and not nation.faction and world.tension > 25 and nation.pc > 60 then
		exec(world, nation.tag, "createFaction", { name = nation.adjective .. " Alliance" })
	end
	local faction = nation.faction and world.factions[nation.faction]
	if faction and faction.leader == nation.tag then
		for _, ally in pers.allies or {} do
			local t = world.nations[ally]
			if t and not t.eliminated and not t.faction and world.rng:chance(0.2) then
				exec(world, nation.tag, "invite", { target = ally })
			end
		end
	end
	if not nation.faction then
		for _, ally in pers.allies or {} do
			local t = world.nations[ally]
			if t and not t.eliminated and t.faction and world.rng:chance(0.1) then
				exec(world, nation.tag, "requestJoin", { target = ally })
			end
		end
	end
	-- republics protect threatened minors
	local guaranteed = 0
	for _ in nation.guarantees do
		guaranteed += 1
	end
	if nation.ideology == "Republic" and nation.major and nation.pc > 80 and not atWar and guaranteed < 2 then
		for tag, t in world.nations do
			if not t.eliminated and not t.major and not nation.guarantees[tag] and not Relations.atWar(world, tag) then
				for _, other in world.nations do
					if other.wargoals[tag] and other.ideology ~= "Republic" then
						exec(world, nation.tag, "guarantee", { target = tag })
						break
					end
				end
			end
		end
	end
	-- warm relations with friends
	if nation.pc > 250 then
		for _, ally in pers.allies or {} do
			if world.nations[ally] and not world.nations[ally].eliminated and (nation.opinion[ally] or 0) < 40 then
				exec(world, nation.tag, "improveRelations", { target = ally })
				break
			end
		end
	end
end

---------------------------------------------------------------------------

function AI.think(world, nation)
	local pers = personality(nation)
	chooseResearch(world, nation, pers)
	chooseAgenda(world, nation, pers)
	managePolitics(world, nation, pers)
	manageConstruction(world, nation, pers)
	manageProduction(world, nation, pers)
	manageTrade(world, nation, pers)
	ensureTemplates(world, nation)
	manageRecruitment(world, nation, pers)
	local armies = organiseArmies(world, nation)
	assignArmyOrders(world, nation, pers, armies)
	manageAir(world, nation)
	manageDiplomacy(world, nation, pers)
end

function AI.daily(world)
	for i, tag in world.nationOrder do
		local nation = world.nations[tag]
		if not nation.eliminated and not nation.isPlayer then
			local interval = if Relations.atWar(world, tag) then 2 else 3
			if (world.day + i) % interval == 0 then
				AI.think(world, nation)
			end
		end
	end
end

-- Respond to pending diplomatic requests aimed at AI nations (players may have
-- left a request open when they handed a nation back to the AI).
function AI.handlePending(world, nation)
	for key in nation.pendingInvites do
		nation.pendingInvites[key] = nil
	end
	for tag in nation.pendingJoinRequests do
		nation.pendingJoinRequests[tag] = nil
	end
	for tag in nation.pendingAccessRequests do
		nation.pendingAccessRequests[tag] = nil
	end
end

return AI
