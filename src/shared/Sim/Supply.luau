--[[
	Supply: each nation's supply network flows out from its capital through
	friendly-controlled provinces. Capacity depends on infrastructure, terrain
	and distance; divisions in a province share its capacity.
]]

local Config = require(script.Parent.Parent.Config)
local Terrain = require(script.Parent.Parent.Data.TerrainTypes)
local Pathfinding = require(script.Parent.Pathfinding)
local Relations = require(script.Parent.Relations)
local Military = require(script.Parent.Military)
local Economy = require(script.Parent.Economy)

local Supply = {}

local function supplySources(world, nation)
	local provinces = world.map.provinces
	local cap = provinces[nation.capital]
	if cap and Relations.isFriendly(world, nation.tag, cap.controller) then
		return { cap.id }, 1
	end
	-- capital lost: fall back to any held state capital at reduced capacity
	for _, st in Economy.ownedStates(world, nation.tag) do
		if provinces[st.capital].controller == nation.tag then
			return { st.capital }, 0.5
		end
	end
	return {}, 0
end

function Supply.computeReach(world)
	local provinces = world.map.provinces
	local reach = {}
	for tag, nation in world.nations do
		if not nation.eliminated then
			local sources, mult = supplySources(world, nation)
			local dist = Pathfinding.bfs(provinces, sources, function(id)
				return Relations.isFriendly(world, tag, provinces[id].controller)
			end)
			reach[tag] = { dist = dist, mult = mult }
		end
	end
	world._reach = reach
	return reach
end

function Supply.capacity(world, tag: string, provId: number): number
	local reach = world._reach and world._reach[tag]
	if not reach then
		return 0
	end
	local d = reach.dist[provId]
	if d == nil then
		return 0
	end
	local p = world.map.provinces[provId]
	local st = world.map.states[p.state]
	local base = Config.SUPPLY_BASE + Config.SUPPLY_PER_INFRA * st.infra
	return base * Terrain[p.terrain].supply * math.max(0.25, 1 - d * Config.SUPPLY_DISTANCE_FALLOFF) * reach.mult
end

function Supply.daily(world)
	Supply.computeReach(world)
	local byProv = Military.index(world)
	for provId, divs in byProv do
		local demand = 0
		for _, d in divs do
			demand += d.stats.supplyUse
		end
		local capCache = {}
		for _, d in divs do
			local cap = capCache[d.nation]
			if cap == nil then
				cap = Supply.capacity(world, d.nation, provId)
				capCache[d.nation] = cap
			end
			if demand <= 0 then
				d.supply = if cap > 0 then 1 else 0
			else
				d.supply = math.min(1, cap / demand)
			end
		end
	end
end

return Supply
