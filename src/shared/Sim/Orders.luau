--[[
	Orders: automated army behaviour shared by players and the AI.

	  hold    - spread the army along the border/front facing a nation
	  advance - push into hostile provinces of a nation, attacking where the
	            odds are good and holding where they are not
	  exercise - stay put and train (handled in Military.daily)
]]

local Config = require(script.Parent.Parent.Config)
local Terrain = require(script.Parent.Parent.Data.TerrainTypes)
local Relations = require(script.Parent.Relations)
local Military = require(script.Parent.Military)
local Movement = require(script.Parent.Movement)

local Orders = {}

-- Provinces held by `tag` (or allies) that touch territory controlled by `target`
-- (or by any enemy when target is nil).
function Orders.frontProvinces(world, tag: string, target: string?)
	local provinces = world.map.provinces
	local front = {}
	local enemies = Relations.enemySet(world, tag)
	for _, p in provinces do
		if p.controller == tag then
			local weight, threat = 0, 0
			for _, nb in p.neighbors do
				local c = provinces[nb].controller
				if (target and c == target) or (target == nil and enemies[c]) then
					weight += 1
					threat += #Military.enemiesAt(world, tag, nb)
				end
			end
			if weight > 0 then
				table.insert(front, { id = p.id, weight = weight + p.vp * 0.2 + math.min(threat, 4) * 1.5 })
			end
		end
	end
	return front
end

local function dist2(world, a: number, b: number): number
	local pa, pb = world.map.provinces[a], world.map.provinces[b]
	local dx, dz = pa.x - pb.x, pa.z - pb.z
	return dx * dx + dz * dz
end

local function armyDivisions(world, army)
	local out = {}
	for _, id in army.divisions do
		local d = world.divisions[id]
		if d then
			table.insert(out, d)
		end
	end
	return out
end

local function moveIfNeeded(world, div, target: number)
	if div.location == target then
		if #div.path > 0 and not div.attacking then
			Movement.halt(world, div)
		end
		return
	end
	if div.path[#div.path] == target then
		return
	end
	if div.battle and not div.attacking then
		return -- don't abandon a defensive battle
	end
	local far = dist2(world, div.location, target) > (world.map.radius * 30) ^ 2
	local ok = Movement.orderMove(world, div, target, far and not Relations.atWar(world, div.nation), false)
	if not ok then
		Movement.orderMove(world, div, target, false, false)
	end
end

function Orders.hold(world, army, target: string?)
	local divs = armyDivisions(world, army)
	if #divs == 0 then
		return
	end
	local front = Orders.frontProvinces(world, army.nation, target)
	if #front == 0 then
		-- nothing to face: gather at the capital
		local nation = world.nations[army.nation]
		local cap = Military.deployProvince(world, nation)
		if cap then
			for _, d in divs do
				d.holdTarget = nil
				if not d.battle then
					moveIfNeeded(world, d, cap)
				end
			end
		end
		return
	end
	local frontSet, counts = {}, {}
	for _, f in front do
		frontSet[f.id] = f
		counts[f.id] = 0
	end
	local unassigned = {}
	for _, d in divs do
		if d.holdTarget and frontSet[d.holdTarget] then
			counts[d.holdTarget] += 1
		else
			d.holdTarget = nil
			table.insert(unassigned, d)
		end
	end
	local function pick(d)
		local best, bestScore = nil, math.huge
		for _, f in front do
			local score = (counts[f.id] + 1) / f.weight + math.sqrt(dist2(world, d.location, f.id)) * 0.004
			if score < bestScore then
				best, bestScore = f.id, score
			end
		end
		return best
	end
	for _, d in unassigned do
		local t = pick(d)
		d.holdTarget = t
		counts[t] += 1
	end
	-- rebalance: fill empty front provinces from crowded ones
	for _ = 1, 6 do
		local empty, crowded, crowdN = nil, nil, 1
		for _, f in front do
			if counts[f.id] == 0 and (empty == nil or f.weight > frontSet[empty].weight) then
				empty = f.id
			end
			if counts[f.id] > crowdN then
				crowded, crowdN = f.id, counts[f.id]
			end
		end
		if not empty or not crowded then
			break
		end
		local mover, moverD = nil, math.huge
		for _, d in divs do
			if d.holdTarget == crowded and not d.battle then
				local dd = dist2(world, d.location, empty)
				if dd < moverD then
					mover, moverD = d, dd
				end
			end
		end
		if not mover then
			break
		end
		counts[crowded] -= 1
		counts[empty] += 1
		mover.holdTarget = empty
	end
	local enemies = Relations.enemySet(world, army.nation)
	for _, d in divs do
		local r = d.reactTarget
		if r and (d.location == r or #d.path == 0 or d.path[#d.path] ~= r
			or not enemies[world.map.provinces[r].controller]) then
			d.reactTarget = nil
			r = nil
		end
		if not r and d.holdTarget and not d.attacking then
			moveIfNeeded(world, d, d.holdTarget)
		end
	end
	Orders.counterattack(world, army, divs)
end

-- Rough outcome estimate mirroring Combat: returns the ratio of how long the
-- attackers last to how long the defenders last (> 1 favours the attacker).
function Orders.estimateOdds(world, attackers, defenders, prov): number
	if #defenders == 0 then
		return math.huge
	end
	if #attackers == 0 then
		return 0
	end
	local terr = Terrain[prov.terrain]
	local function damageRate(shooters, targets, targetsDefending: boolean, attackerShooting: boolean): number
		local avgDef, avgHard = 0, 0
		for _, t in targets do
			avgDef += if targetsDefending then t.stats.defense else t.stats.breakthrough
			avgHard += t.stats.hardness
		end
		avgDef /= #targets
		avgHard /= #targets
		local total = 0
		for _, s in shooters do
			local a = s.stats.soft * (1 - avgHard) + s.stats.hard * avgHard
			if attackerShooting then
				local pen = if s.stats.hardness >= 0.5 then terr.armorAttack else terr.attack
				a *= math.max(0.2, 1 + pen + (s.stats.terrainBonus[prov.terrain] or 0))
				if prov.fort > 0 then
					a *= math.max(0.15, 1 - Config.FORT_PENALTY * prov.fort * (1 - math.min(0.8, s.stats.special.fortIgnore)))
				end
			end
			a *= (0.5 + 0.5 * s.supply) * (0.85 + 0.35 * s.xp)
			total += math.min(a, avgDef) * Config.HIT_CHANCE_DEFENDED + math.max(0, a - avgDef) * Config.HIT_CHANCE_UNDEFENDED
		end
		return total
	end
	local entrench, orgD, orgA = 0, 0, 0
	for _, d in defenders do
		entrench += d.entrench
		orgD += d.org
	end
	entrench /= #defenders
	for _, d in attackers do
		orgA += d.org
	end
	local toDef = damageRate(attackers, defenders, true, true) * (1 - Config.ENTRENCH_DAMAGE_REDUCTION * entrench)
	local toAtt = damageRate(defenders, attackers, false, false)
	local tD = orgD / math.max(0.01, toDef)
	local tA = orgA / math.max(0.01, toAtt)
	return tA / math.max(0.01, tD)
end

local function divPower(d): number
	return (d.stats.soft + d.stats.hard + d.stats.breakthrough) * (d.org / math.max(1, d.stats.maxOrg)) * d.strength
end

local function byPower(a, b)
	return divPower(a) > divPower(b)
end

-- Own divisions already attacking, keyed by the province they attack.
local function attacksUnderway(world, tag: string)
	local out = {}
	for _, d in world.divisions do
		if d.nation == tag and d.attacking and d.path[1] then
			out[d.path[1]] = out[d.path[1]] or {}
			table.insert(out[d.path[1]], d)
		end
	end
	return out
end

-- Adds divisions from `adj` (strongest first) to any attack already under way
-- into province `t` until the estimated odds reach `threshold`, within 1.5x the
-- terrain's combat width. Returns the divisions to send, or nil when the attack
-- is not worth making. `canUse(d, picked)` can veto a division.
local function planAttack(world, tag: string, t: number, adj, attackingInto, threshold: number, canUse)
	local prov = world.map.provinces[t]
	local defenders = Military.enemiesAt(world, tag, t)
	local chosen = table.clone(attackingInto[t] or {})
	local picked = {}
	local width = Terrain[prov.terrain].width * 1.5
	local usedWidth = 0
	for _, d in chosen do
		usedWidth += d.stats.width
	end
	for _, d in adj do
		if usedWidth >= width then
			break
		end
		if canUse == nil or canUse(d, picked) then
			table.insert(chosen, d)
			table.insert(picked, d)
			usedWidth += d.stats.width
			if Orders.estimateOdds(world, chosen, defenders, prov) >= threshold then
				return picked
			end
		end
	end
	return nil
end

local function sortTargets(world, targets, enemyCount)
	local provinces = world.map.provinces
	table.sort(targets, function(a, b)
		local ea, eb = enemyCount[a] == 0, enemyCount[b] == 0
		if ea ~= eb then
			return ea
		end
		if provinces[a].vp ~= provinces[b].vp then
			return provinces[a].vp > provinces[b].vp
		end
		return a < b
	end)
end

-- Defensive reactions for holding armies: retake our own (or allied) provinces
-- the enemy has walked into while they are empty, and strike intruders when the
-- odds are clearly good. A division only leaves its post if that does not open
-- a gap next to enemy troops.
function Orders.counterattack(world, army, divs)
	local tag = army.nation
	local provinces = world.map.provinces
	local enemies = Relations.enemySet(world, tag)
	if next(enemies) == nil then
		return
	end
	local function isLostGround(p)
		return enemies[p.controller] ~= nil and (p.owner == tag or Relations.areAllied(world, tag, p.owner))
	end
	local candidates, targets = {}, {}
	for _, d in divs do
		if not d.battle and not d.attacking and not d.reactTarget and #d.path == 0
			and d.org >= d.stats.maxOrg * 0.5 and d.strength >= 0.4 then
			for _, nb in provinces[d.location].neighbors do
				if isLostGround(provinces[nb]) then
					if not candidates[nb] then
						candidates[nb] = {}
						table.insert(targets, nb)
					end
					table.insert(candidates[nb], d)
				end
			end
		end
	end
	if #targets == 0 then
		return
	end
	local function canLeave(d, t: number, picked): boolean
		local staying = 0
		for _, o in Military.divisionsAt(world, d.location) do
			if o.nation == tag and o ~= d and not o.reactTarget and not (picked and table.find(picked, o)) then
				staying += 1
			end
		end
		if staying >= 1 then
			return true
		end
		for _, nb in provinces[d.location].neighbors do
			if nb ~= t and #Military.enemiesAt(world, tag, nb) > 0 then
				return false
			end
		end
		return true
	end
	local enemyCount = {}
	for _, t in targets do
		enemyCount[t] = #Military.enemiesAt(world, tag, t)
	end
	sortTargets(world, targets, enemyCount)
	local attackingInto = nil
	local used = {}
	for _, t in targets do
		local adj = {}
		for _, d in candidates[t] do
			if not used[d] then
				table.insert(adj, d)
			end
		end
		if #adj > 0 then
			local send = nil
			if enemyCount[t] == 0 then
				for _, d in adj do
					if canLeave(d, t, nil) then
						send = { d }
						break
					end
				end
			else
				attackingInto = attackingInto or attacksUnderway(world, tag)
				table.sort(adj, byPower)
				send = planAttack(world, tag, t, adj, attackingInto, 1.4, function(d, picked)
					return canLeave(d, t, picked)
				end)
			end
			if send then
				for _, d in send do
					used[d] = true
					if Movement.orderMove(world, d, t, false, false) then
						d.reactTarget = t
					end
				end
			end
		end
	end
end

function Orders.advance(world, army, target: string?)
	local provinces = world.map.provinces
	local divs = armyDivisions(world, army)
	if #divs == 0 then
		return
	end
	local enemies = Relations.enemySet(world, army.nation)
	local function isTargetProv(id)
		local c = provinces[id].controller
		if target then
			return c == target and enemies[c] ~= nil
		end
		return enemies[c] ~= nil
	end
	-- not at war with the target: behave like hold
	if target and not enemies[target] then
		Orders.hold(world, army, target)
		return
	end

	-- who is free to attack, and which hostile provinces can each one reach?
	local attackingInto = attacksUnderway(world, army.nation)
	local available, candidates, targets = {}, {}, {}
	for _, d in divs do
		local busy = d.attacking or (d.battle and not d.attacking)
			or (#d.path > 0 and isTargetProv(d.path[#d.path]))
		if not busy and d.org >= d.stats.maxOrg * 0.6 and d.strength >= 0.5 then
			table.insert(available, d)
			for _, nb in provinces[d.location].neighbors do
				if isTargetProv(nb) then
					if not candidates[nb] then
						candidates[nb] = {}
						table.insert(targets, nb)
					end
					table.insert(candidates[nb], d)
				end
			end
		end
	end
	local enemyCount = {}
	for _, t in targets do
		enemyCount[t] = #Military.enemiesAt(world, army.nation, t)
	end
	sortTargets(world, targets, enemyCount)

	-- a stalled army gradually accepts worse odds: attacking in rotation wears
	-- down defenders who cannot rest
	local stallDays = (army.stall or 0) / 24
	local threshold = math.max(Config.ATTACK_ODDS_MIN, Config.ATTACK_ODDS - stallDays * Config.ATTACK_ODDS_STALL_DROP)
	local used = {}
	local launched = next(attackingInto) ~= nil
	for _, t in targets do
		local adj = {}
		for _, d in candidates[t] do
			if not used[d] then
				table.insert(adj, d)
			end
		end
		if #adj > 0 then
			local send = nil
			if enemyCount[t] == 0 then
				send = { adj[1] }
			else
				table.sort(adj, byPower)
				send = planAttack(world, army.nation, t, adj, attackingInto, threshold, nil)
			end
			if send then
				launched = true
				for _, d in send do
					used[d] = true
					Movement.orderMove(world, d, t, false, false)
				end
			end
		end
	end
	army.stall = if launched then 0 else (army.stall or 0) + 6

	-- divisions not touching the enemy move up to the front
	local front = nil
	for _, d in available do
		if not used[d] then
			local touching = false
			for _, nb in provinces[d.location].neighbors do
				if isTargetProv(nb) then
					touching = true
					break
				end
			end
			if not touching then
				front = front or Orders.frontProvinces(world, army.nation, target)
				local best, bestD = nil, math.huge
				for _, f in front do
					local dd = dist2(world, d.location, f.id) / f.weight
					if dd < bestD then
						best, bestD = f.id, dd
					end
				end
				if best then
					moveIfNeeded(world, d, best)
				end
			end
		end
	end
end

function Orders.update(world, army)
	local order = army.order
	if order.type == "hold" then
		Orders.hold(world, army, order.target)
	elseif order.type == "advance" then
		Orders.advance(world, army, order.target)
	end
end

-- Run every few hours; armies are staggered by id to spread the cost.
function Orders.tick(world)
	local slot = world.hour % 6
	for id, army in world.armies do
		if id % 6 == slot then
			Orders.update(world, army)
		end
	end
end

return Orders
