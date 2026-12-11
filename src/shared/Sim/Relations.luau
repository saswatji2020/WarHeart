--[[
	Relations: read-only diplomatic queries (war, alliance, access).
	Kept dependency-free so every other system can use it.
]]

local Relations = {}

-- Cached enemy sets are rebuilt whenever wars / factions change.
function Relations.invalidate(world)
	world._enemyCache = nil
	world._allyCache = nil
end

local function buildCaches(world)
	local enemies, allies = {}, {}
	for tag in world.nations do
		enemies[tag] = {}
		allies[tag] = { [tag] = true }
	end
	for _, war in world.wars do
		for _, a in war.attackers do
			for _, d in war.defenders do
				enemies[a][d] = war.id
				enemies[d][a] = war.id
			end
			for _, a2 in war.attackers do
				allies[a][a2] = true
			end
		end
		for _, d in war.defenders do
			for _, d2 in war.defenders do
				allies[d][d2] = true
			end
		end
	end
	for _, f in world.factions do
		for _, m in f.members do
			for _, m2 in f.members do
				allies[m][m2] = true
			end
		end
	end
	world._enemyCache = enemies
	world._allyCache = allies
end

function Relations.enemySet(world, tag: string)
	if not world._enemyCache then
		buildCaches(world)
	end
	return world._enemyCache[tag] or {}
end

function Relations.allySet(world, tag: string)
	if not world._allyCache then
		buildCaches(world)
	end
	return world._allyCache[tag] or {}
end

function Relations.isAtWar(world, a: string, b: string): boolean
	if a == b then
		return false
	end
	return Relations.enemySet(world, a)[b] ~= nil
end

function Relations.warBetween(world, a: string, b: string)
	local id = Relations.enemySet(world, a)[b]
	return id and world.wars[id] or nil
end

function Relations.atWar(world, tag: string): boolean
	return next(Relations.enemySet(world, tag)) ~= nil
end

function Relations.areAllied(world, a: string, b: string): boolean
	return Relations.allySet(world, a)[b] == true
end

function Relations.sameFaction(world, a: string, b: string): boolean
	local na, nb = world.nations[a], world.nations[b]
	return na ~= nil and nb ~= nil and na.faction ~= nil and na.faction == nb.faction
end

-- Friendly: may stand in the other's territory and draw supply there.
function Relations.isFriendly(world, tag: string, other: string): boolean
	if tag == other then
		return true
	end
	if Relations.areAllied(world, tag, other) then
		return true
	end
	local o = world.nations[other]
	return o ~= nil and o.accessGiven[tag] == true
end

-- May a division of `tag` enter this province at all?
function Relations.canEnter(world, tag: string, provinceId: number): boolean
	local controller = world.map.provinces[provinceId].controller
	if controller == tag then
		return true
	end
	return Relations.isFriendly(world, tag, controller) or Relations.isAtWar(world, tag, controller)
end

function Relations.isHostileProvince(world, tag: string, provinceId: number): boolean
	return Relations.isAtWar(world, tag, world.map.provinces[provinceId].controller)
end

function Relations.warsOf(world, tag: string)
	local out = {}
	for _, war in world.wars do
		if table.find(war.attackers, tag) or table.find(war.defenders, tag) then
			table.insert(out, war)
		end
	end
	return out
end

function Relations.sideOf(war, tag: string): string?
	if table.find(war.attackers, tag) then
		return "attackers"
	elseif table.find(war.defenders, tag) then
		return "defenders"
	end
	return nil
end

-- Is `tag` fighting a war it started (or joined as an attacker)?
function Relations.isOffensiveWar(world, tag: string): boolean
	for _, war in world.wars do
		if war.attackers[1] == tag then
			return true
		end
	end
	return false
end

function Relations.isDefensiveWar(world, tag: string): boolean
	for _, war in world.wars do
		if table.find(war.defenders, tag) then
			return true
		end
	end
	return false
end

return Relations
