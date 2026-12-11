--[[
	Combat: hourly land battles.

	A battle takes place in the defender's province. Each hour every division in
	the frontline (limited by combat width) fires at a random enemy. Attacks above
	the target's defence (or breakthrough, when the target is attacking) are far
	more likely to hit. Hits drain organisation and strength. Defenders at zero
	organisation retreat; with nowhere to go they are destroyed.
]]

local Config = require(script.Parent.Parent.Config)
local Terrain = require(script.Parent.Parent.Data.TerrainTypes)
local Modifiers = require(script.Parent.Modifiers)
local Relations = require(script.Parent.Relations)
local Military = require(script.Parent.Military)
local Events = require(script.Parent.Events)

local Combat = {}

function Combat.addAttacker(world, div, provId: number)
	local battle = world.battles[provId]
	if not battle then
		battle = {
			prov = provId,
			attackers = {},
			defenders = {},
			hours = 0,
			progress = 0.5,
			startDay = world.day,
		}
		world.battles[provId] = battle
	end
	if not table.find(battle.attackers, div.id) then
		table.insert(battle.attackers, div.id)
	end
	div.battle = provId
	div.attacking = true
end

local function airSup(world, prov, tag)
	local st = world.map.states[prov.state]
	local zone = world.airSup[st.airZone]
	if not zone then
		return 0.5
	end
	return zone[tag] or 0.5
end

local function divMods(world, div, isAttacker: boolean, prov, dirs: number)
	local nation = world.nations[div.nation]
	local general = Military.generalOf(world, div)
	local base = (0.5 + 0.5 * div.supply) * (0.85 + 0.35 * div.xp)
	local atk, def = base, base
	if general then
		atk *= 1 + Config.GENERAL_SKILL_BONUS * general.attack
		def *= 1 + Config.GENERAL_SKILL_BONUS * general.defense
	end
	local terr = Terrain[prov.terrain]
	local tb = div.stats.terrainBonus[prov.terrain] or 0
	if isAttacker then
		local pen = if div.stats.hardness >= 0.5 then terr.armorAttack else terr.attack
		atk *= math.max(0.2, 1 + pen + tb)
		if prov.fort > 0 then
			local defNation = world.nations[prov.controller]
			local fortBonus = if defNation then Modifiers.get(defNation, "fort_bonus") else 0
			local p = Config.FORT_PENALTY * prov.fort * (1 + fortBonus)
				* (1 - math.min(0.8, div.stats.special.fortIgnore))
				* math.max(0.4, 1 - 0.2 * (dirs - 1))
			atk *= math.max(0.15, 1 - p)
		end
		def = atk -- breakthrough uses the attack multiplier
	else
		def *= 1 + tb
		atk *= 1 + tb
	end
	local sup = airSup(world, prov, div.nation)
	local airF = 1 + (sup - 0.5) * 0.2
	return atk * airF, def * airF
end

local function selectFront(divs, width: number)
	table.sort(divs, function(a, b)
		local oa, ob = a.org / math.max(1, a.stats.maxOrg), b.org / math.max(1, b.stats.maxOrg)
		if oa ~= ob then
			return oa > ob
		end
		return a.id < b.id
	end)
	local front, used = {}, 0
	for _, d in divs do
		if used >= width then
			break
		end
		table.insert(front, d)
		used += math.max(1, d.stats.width)
	end
	return front
end

local function shoot(world, shooters, targets, targetIsDefender: boolean, mods, dmgOrg, dmgHp)
	local rng = world.rng
	for _, s in shooters do
		local t = targets[rng:int(1, #targets)]
		local hardness = t.stats.hardness
		local attacks = (s.stats.soft * (1 - hardness) + s.stats.hard * hardness) * mods[s.id].atk
		local defStat
		if targetIsDefender then
			defStat = t.stats.defense * mods[t.id].def
		else
			defStat = t.stats.breakthrough * mods[t.id].def
		end
		local hits = math.min(attacks, defStat) * Config.HIT_CHANCE_DEFENDED
			+ math.max(0, attacks - defStat) * Config.HIT_CHANCE_UNDEFENDED
		if t.stats.armor > s.stats.piercing then
			hits *= 0.5
		end
		dmgOrg[t.id] = (dmgOrg[t.id] or 0) + hits * Config.DAMAGE_ORG_PER_HIT * rng:range(0.75, 1.25)
		dmgHp[t.id] = (dmgHp[t.id] or 0) + hits * Config.DAMAGE_HP_PER_HIT * rng:range(0.75, 1.25)
	end
end

-- Move a broken defender to a safe neighbouring province, or destroy it.
function Combat.retreat(world, div, provId: number, blocked)
	local provinces = world.map.provinces
	local prov = provinces[provId]
	local nation = world.nations[div.nation]
	local capital = provinces[nation.capital]
	local best, bestScore = nil, math.huge
	for _, nb in prov.neighbors do
		local np = provinces[nb]
		if not blocked[nb] and Relations.isFriendly(world, div.nation, np.controller)
			and #Military.enemiesAt(world, div.nation, nb) == 0 then
			local dx, dz = np.x - capital.x, np.z - capital.z
			local score = math.sqrt(dx * dx + dz * dz)
			if world.battles[nb] then
				score += 1000
			end
			if score < bestScore then
				best, bestScore = nb, score
			end
		end
	end
	div.battle = nil
	div.attacking = false
	div.path = {}
	div.moveProgress = 0
	div.entrench = 0
	-- a division with almost nothing left shatters instead of falling back
	if best and div.strength >= Config.SHATTER_STRENGTH then
		div.location = best
		div.org = 0
		world._provDivs = nil
		return true
	end
	Events.push(world, div.nation, "battle", "Division destroyed",
		div.name .. (if best then " was shattered." else " was encircled and destroyed."))
	nation.divisionsLost += 1
	nation.casualties += div.manpower
	Military.disband(world, div, false)
	world._provDivs = nil
	return false
end

local function endBattle(world, battle)
	for _, id in battle.attackers do
		local d = world.divisions[id]
		if d and d.battle == battle.prov then
			d.battle = nil
			d.attacking = false
		end
	end
	for _, d in Military.divisionsAt(world, battle.prov) do
		if d.battle == battle.prov then
			d.battle = nil
		end
	end
	world.battles[battle.prov] = nil
end

local function resolve(world, battle)
	local provinces = world.map.provinces
	local prov = provinces[battle.prov]

	-- valid attackers: still adjacent, still ordered into the province, with org
	local attackers, attackerNations, sources = {}, {}, {}
	local kept = {}
	for _, id in battle.attackers do
		local d = world.divisions[id]
		local valid = d ~= nil and d.path[1] == battle.prov and d.org > 0.01
			and table.find(provinces[d.location].neighbors, battle.prov) ~= nil
		if valid then
			table.insert(attackers, d)
			table.insert(kept, id)
			attackerNations[d.nation] = true
			sources[d.location] = true
		elseif d and d.battle == battle.prov then
			d.battle = nil
			d.attacking = false
		end
	end
	battle.attackers = kept

	local defenders = {}
	for _, d in Military.divisionsAt(world, battle.prov) do
		for an in attackerNations do
			if Relations.isAtWar(world, d.nation, an) then
				table.insert(defenders, d)
				break
			end
		end
	end

	if #attackers == 0 or #defenders == 0 then
		endBattle(world, battle)
		return
	end

	local dirs = 0
	for _ in sources do
		dirs += 1
	end
	local width = Terrain[prov.terrain].width * math.min(2, 1 + 0.33 * (dirs - 1))
	local frontA = selectFront(attackers, width)
	local frontD = selectFront(defenders, width)

	local mods = {}
	for _, d in frontA do
		local a, df = divMods(world, d, true, prov, dirs)
		mods[d.id] = { atk = a, def = df }
	end
	for _, d in frontD do
		d.battle = battle.prov
		local a, df = divMods(world, d, false, prov, dirs)
		mods[d.id] = { atk = a, def = df }
	end

	local dmgOrg, dmgHp = {}, {}
	shoot(world, frontA, frontD, true, mods, dmgOrg, dmgHp)
	shoot(world, frontD, frontA, false, mods, dmgOrg, dmgHp)

	local function apply(list)
		for _, d in list do
			local o = dmgOrg[d.id]
			if o then
				if not d.attacking then
					o *= 1 - Config.ENTRENCH_DAMAGE_REDUCTION * d.entrench
				end
				d.org = math.max(0, d.org - o)
				Military.applyHpDamage(world, d, dmgHp[d.id] or 0)
			end
			d.xp = math.min(1, d.xp + 0.0015)
		end
	end
	apply(frontA)
	apply(frontD)

	-- experience for nations and generals
	local seen = {}
	for _, list in { frontA, frontD } do
		for _, d in list do
			if not seen[d.nation] then
				seen[d.nation] = true
				local n = world.nations[d.nation]
				n.armyXP += 0.01 * (1 + Modifiers.get(n, "army_xp_gain"))
			end
			local g = Military.generalOf(world, d)
			if g and not seen[g] then
				seen[g] = true
				Military.gainGeneralXP(world, g, 1)
			end
		end
	end

	-- broken units
	for _, d in frontD do
		if world.divisions[d.id] and (d.org <= 0.01 or d.strength <= 0.02) then
			Combat.retreat(world, d, battle.prov, sources)
		end
	end
	for _, d in frontA do
		if world.divisions[d.id] and (d.org <= 0.01 or d.strength <= 0.02) then
			d.path = {}
			d.moveProgress = 0
			d.battle = nil
			d.attacking = false
			local i = table.find(battle.attackers, d.id)
			if i then
				table.remove(battle.attackers, i)
			end
		end
	end

	battle.hours += 1
	local function avgOrg(list)
		local s, n = 0, 0
		for _, d in list do
			if world.divisions[d.id] then
				s += d.org / math.max(1, d.stats.maxOrg)
				n += 1
			end
		end
		return if n > 0 then s / n else 0
	end
	local a, d = avgOrg(frontA), avgOrg(frontD)
	battle.progress = if a + d > 0 then a / (a + d) else 0.5
	battle.attackerTag = frontA[1] and frontA[1].nation
	battle.defenderTag = frontD[1] and frontD[1].nation
	battle.attackerCount = #attackers
	battle.defenderCount = #defenders
end

function Combat.hourly(world)
	local ids = {}
	for provId in world.battles do
		table.insert(ids, provId)
	end
	table.sort(ids)
	for _, provId in ids do
		local battle = world.battles[provId]
		if battle then
			resolve(world, battle)
		end
	end
end

return Combat
