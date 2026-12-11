--[[
	Air: air wings based in a state operate over an air zone (their base zone or
	an adjacent one). Fighters on "superiority" fight for control of the sky;
	ground-attack wings on "cas" strike enemy divisions in battles below.
]]

local Config = require(script.Parent.Parent.Config)
local Equipment = require(script.Parent.Parent.Data.Equipment)
local Modifiers = require(script.Parent.Modifiers)
local Relations = require(script.Parent.Relations)
local Military = require(script.Parent.Military)
local Economy = require(script.Parent.Economy)
local Events = require(script.Parent.Events)

local Air = {}

Air.MISSIONS = {
	idle = "Idle",
	superiority = "Air Superiority",
	cas = "Close Air Support",
}

function Air.inRange(world, wing, zoneId: number): boolean
	local st = world.map.states[wing.baseState]
	local baseZone = world.map.airZones[st.airZone]
	if baseZone.id == zoneId then
		return true
	end
	return table.find(baseZone.neighbors, zoneId) ~= nil
end

function Air.createWing(world, nation, eqId: string, stateId: number): (any, string?)
	local eq = Equipment.byId[eqId]
	if not eq or not eq.air then
		return nil, "Not an aircraft"
	end
	local st = world.map.states[stateId]
	if not st or st.owner ~= nation.tag or not Economy.stateActive(world, st) then
		return nil, "You must base aircraft in a state you control"
	end
	local have = math.floor(nation.stockpile[eqId] or 0)
	if have < 10 then
		return nil, "Need at least 10 " .. eq.name .. " in the stockpile"
	end
	local planes = math.min(Config.AIR_WING_SIZE, have)
	nation.stockpile[eqId] -= planes
	local id = world.nextIds.wing
	world.nextIds.wing += 1
	local wing = {
		id = id,
		nation = nation.tag,
		equipment = eqId,
		planes = planes,
		baseState = stateId,
		zone = st.airZone,
		mission = "idle",
		kills = 0,
	}
	world.airWings[id] = wing
	return wing, nil
end

function Air.disband(world, wing)
	local nation = world.nations[wing.nation]
	if nation then
		nation.stockpile[wing.equipment] = (nation.stockpile[wing.equipment] or 0) + wing.planes
	end
	world.airWings[wing.id] = nil
end

local function power(wing, nation)
	local eq = Equipment.byId[wing.equipment]
	return wing.planes * (eq.airAttack + eq.agility * 0.1) * (1 + Modifiers.get(nation, "air_attack"))
end

function Air.daily(world)
	local provinces = world.map.provinces
	-- rebase wings whose base was lost; reinforce
	for _, wing in world.airWings do
		local nation = world.nations[wing.nation]
		local st = world.map.states[wing.baseState]
		if st.owner ~= wing.nation or not Economy.stateActive(world, st) then
			local cap = Military.deployProvince(world, nation)
			if cap then
				wing.baseState = provinces[cap].state
				if not Air.inRange(world, wing, wing.zone) then
					wing.zone = world.map.states[wing.baseState].airZone
				end
			end
		end
		if wing.planes < Config.AIR_WING_SIZE then
			local eq = Equipment.byId[wing.equipment]
			local need = Config.AIR_WING_SIZE - wing.planes
			local got = math.min(need, math.floor(nation.stockpile[eq.id] or 0), 5)
			if got > 0 then
				nation.stockpile[eq.id] -= got
				wing.planes += got
			end
		end
	end

	-- group active wings by zone
	local zones = {}
	for _, wing in world.airWings do
		if wing.mission ~= "idle" and wing.planes > 0 then
			zones[wing.zone] = zones[wing.zone] or {}
			table.insert(zones[wing.zone], wing)
		end
	end

	world.airSup = {}
	for zoneId, wings in zones do
		-- fighter power by nation
		local fighterPower, nations = {}, {}
		for _, w in wings do
			nations[w.nation] = true
			if w.mission == "superiority" and Equipment.byId[w.equipment].archetype == "fighter" then
				fighterPower[w.nation] = (fighterPower[w.nation] or 0) + power(w, world.nations[w.nation])
			end
		end
		-- superiority: own side's fighters vs. enemy fighters
		local sup = {}
		for tag in nations do
			local mine, theirs = 0, 0
			for other, p in fighterPower do
				if other == tag or Relations.areAllied(world, tag, other) then
					mine += p
				elseif Relations.isAtWar(world, tag, other) then
					theirs += p
				end
			end
			if mine + theirs > 0 then
				sup[tag] = mine / (mine + theirs)
			else
				sup[tag] = 0.5
			end
		end
		-- enemies of wings without their own aircraft see the inverse
		for tag in nations do
			for other in world.nations do
				if sup[other] == nil and Relations.isAtWar(world, tag, other) then
					sup[other] = 1 - sup[tag]
				end
			end
		end
		world.airSup[zoneId] = sup

		-- air combat losses
		for _, w in wings do
			local nation = world.nations[w.nation]
			local eq = Equipment.byId[w.equipment]
			local enemyP = 0
			for other, p in fighterPower do
				if Relations.isAtWar(world, w.nation, other) then
					enemyP += p
				end
			end
			if enemyP > 0 then
				local defense = eq.airDefense * (1 + Modifiers.get(nation, "air_defense"))
				local losses = enemyP / math.max(1, defense) * 0.004
				if eq.archetype ~= "fighter" then
					losses *= 1.5
				end
				losses = math.min(w.planes, math.floor(losses + world.rng:next()))
				w.planes -= losses
			end
		end

		-- close air support against enemy divisions in battle in this zone
		for _, w in wings do
			local eq = Equipment.byId[w.equipment]
			if w.mission == "cas" and eq.groundAttack > 2 and w.planes > 0 then
				local nation = world.nations[w.nation]
				local mySup = sup[w.nation] or 0.5
				local targets = {}
				for provId, battle in world.battles do
					local st = world.map.states[provinces[provId].state]
					if st.airZone == zoneId then
						for _, d in Military.divisionsAt(world, provId) do
							if Relations.isAtWar(world, w.nation, d.nation) then
								table.insert(targets, d)
							end
						end
						for _, id in battle.attackers do
							local d = world.divisions[id]
							if d and Relations.isAtWar(world, w.nation, d.nation) then
								table.insert(targets, d)
							end
						end
					end
				end
				if #targets > 0 then
					local strikePower = w.planes * eq.groundAttack * (0.4 + mySup) * (1 + Modifiers.get(nation, "air_attack"))
					local perTarget = strikePower / #targets
					local aaLoss = 0
					for _, d in targets do
						d.org = math.max(0, d.org - perTarget * 0.012)
						Military.applyHpDamage(world, d, perTarget * 0.004)
						aaLoss += d.stats.special.airDefense * 0.6
					end
					w.planes = math.max(0, w.planes - math.floor(aaLoss + world.rng:next() * 0.5))
				end
			end
		end
	end

	for id, wing in world.airWings do
		if wing.planes <= 0 then
			world.airWings[id] = nil
			Events.push(world, wing.nation, "military", "Air wing lost", "An air wing has been wiped out.")
		end
	end
end

return Air
