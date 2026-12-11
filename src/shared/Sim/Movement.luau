--[[
	Movement: path orders, hourly movement, attacks and province capture.
]]

local Config = require(script.Parent.Parent.Config)
local Terrain = require(script.Parent.Parent.Data.TerrainTypes)
local Pathfinding = require(script.Parent.Pathfinding)
local Relations = require(script.Parent.Relations)
local Military = require(script.Parent.Military)
local Combat = require(script.Parent.Combat)
local Events = require(script.Parent.Events)

local Movement = {}

function Movement.costFn(world, tag: string, strat: boolean)
	local provinces = world.map.provinces
	return function(_from, to)
		local p = provinces[to]
		local c = p.controller
		local cost = Terrain[p.terrain].moveCost
		if c ~= tag then
			if Relations.isFriendly(world, tag, c) then
				-- allied ground is fine
			elseif Relations.isAtWar(world, tag, c) then
				if strat then
					return nil
				end
				cost *= Config.HOSTILE_MOVE_MULT
			else
				return nil
			end
		end
		return cost
	end
end

-- Distance (km of progress) a division needs to enter province `nextId`.
function Movement.moveNeed(world, div, nextId: number): number
	local p = world.map.provinces[nextId]
	local hostile = Relations.isAtWar(world, div.nation, p.controller)
	return Config.PROVINCE_KM * Terrain[p.terrain].moveCost * (if hostile then Config.HOSTILE_MOVE_MULT else 1)
end

function Movement.orderMove(world, div, target: number, strat: boolean?, append: boolean?): (boolean, string?)
	if not world.map.provinces[target] then
		return false, "Invalid province"
	end
	local useStrat = strat == true
	local start = div.location
	if append and #div.path > 0 then
		start = div.path[#div.path]
	end
	if start == target then
		if not append then
			Movement.halt(world, div)
		end
		return true, nil
	end
	local path = Pathfinding.findPath(world.map.provinces, start, target, Movement.costFn(world, div.nation, useStrat))
	if not path then
		return false, "No route to that province"
	end
	if append and #div.path > 0 then
		for _, id in path do
			table.insert(div.path, id)
		end
	else
		local keepProgress = div.path[1] == path[1]
		div.path = path
		if not keepProgress then
			div.moveProgress = 0
		end
	end
	if useStrat and not div.strat then
		div.org = math.min(div.org, div.stats.maxOrg * 0.3)
	end
	div.strat = useStrat
	return true, nil
end

function Movement.halt(world, div)
	div.path = {}
	div.moveProgress = 0
	div.strat = false
	if div.attacking then
		div.attacking = false
		div.battle = nil
	end
end

function Movement.capture(world, tag: string, provId: number)
	local p = world.map.provinces[provId]
	local old = p.controller
	local newController = tag
	if p.owner ~= tag and Relations.areAllied(world, tag, p.owner) then
		newController = p.owner -- liberate an ally's territory
	end
	if old == newController then
		return
	end
	p.controller = newController
	world._provDirty[provId] = true
	world._controlChanged = true
	if p.vp >= 5 and p.name then
		local winner = world.nations[newController]
		local loser = world.nations[old]
		Events.push(world, nil, "war", p.name .. " has fallen",
			string.format("%s forces have taken %s from %s.", winner.adjective, p.name, loser and loser.name or old))
	end
end

function Movement.hourly(world)
	local provinces = world.map.provinces
	local ids = {}
	for id, div in world.divisions do
		if #div.path > 0 then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	for _, id in ids do
		local div = world.divisions[id]
		if not div or #div.path == 0 then
			continue
		end
		local nextId = div.path[1]
		local here = provinces[div.location]
		if not table.find(here.neighbors, nextId) or not Relations.canEnter(world, div.nation, nextId) then
			Movement.halt(world, div)
			continue
		end
		local nextP = provinces[nextId]
		local hostile = Relations.isAtWar(world, div.nation, nextP.controller)
		if div.strat and hostile then
			Movement.halt(world, div)
			continue
		end
		local enemies = Military.enemiesAt(world, div.nation, nextId)
		if #enemies > 0 then
			if div.strat then
				Movement.halt(world, div)
				continue
			end
			if div.battle ~= nextId and div.org < div.stats.maxOrg * 0.25 then
				-- too disorganised to launch an attack; wait
				continue
			end
			-- progress already made is kept: if the defenders leave, the
			-- attackers walk straight in
			Combat.addAttacker(world, div, nextId)
			continue
		end
		if div.attacking then
			div.attacking = false
			div.battle = nil
		end
		-- defenders who walk away leave the battle
		if div.battle and div.battle ~= nextId then
			div.battle = nil
		end
		local st = world.map.states[nextP.state]
		local speed = div.stats.speed
			* (if div.strat then Config.STRAT_REDEPLOY_SPEED else 1)
			* (0.5 + 0.5 * div.supply)
			* (1 + 0.05 * (st.infra - 3))
		div.moveProgress += speed
		local need = Movement.moveNeed(world, div, nextId)
		if div.moveProgress >= need then
			local oldLoc = div.location
			div.location = nextId
			table.remove(div.path, 1)
			div.moveProgress = 0
			if hostile then
				Movement.capture(world, div.nation, nextId)
			end
			if #div.path == 0 then
				div.strat = false
			end
			-- keep the province index current
			local idx = world._provDivs
			if idx then
				local list = idx[oldLoc]
				if list then
					local i = table.find(list, div)
					if i then
						table.remove(list, i)
					end
				end
				idx[nextId] = idx[nextId] or {}
				table.insert(idx[nextId], div)
			end
		end
	end
end

return Movement
