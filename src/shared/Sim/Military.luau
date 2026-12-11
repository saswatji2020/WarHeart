--[[
	Military: division templates, division stats, equipment & manpower,
	recruitment, reinforcement and per-hour organisation recovery.

	Strength (HP) is derived from how much equipment and manpower a division
	holds, so combat damage removes real equipment and soldiers.
]]

local Config = require(script.Parent.Parent.Config)
local Battalions = require(script.Parent.Parent.Data.Battalions)
local Equipment = require(script.Parent.Parent.Data.Equipment)
local Modifiers = require(script.Parent.Modifiers)
local Economy = require(script.Parent.Economy)
local Relations = require(script.Parent.Relations)
local Events = require(script.Parent.Events)

local Military = {}

---------------------------------------------------------------------------
-- Templates
---------------------------------------------------------------------------

function Military.isBattalionUnlocked(nation, bt): boolean
	return bt.unlock == nil or nation.research.done[bt.unlock] == true
end

function Military.validateTemplate(nation, name: string, line, support): (boolean, string?)
	if type(name) ~= "string" or #name < 1 or #name > 32 then
		return false, "Template names must be 1-32 characters"
	end
	if type(line) ~= "table" or #line < 1 then
		return false, "A division needs at least one line battalion"
	end
	if #line > Config.MAX_LINE_BATTALIONS then
		return false, "Too many line battalions (max " .. Config.MAX_LINE_BATTALIONS .. ")"
	end
	if type(support) ~= "table" or #support > Config.MAX_SUPPORT_COMPANIES then
		return false, "Too many support companies (max " .. Config.MAX_SUPPORT_COMPANIES .. ")"
	end
	local seen = {}
	for _, id in line do
		local bt = Battalions.byId[id]
		if not bt or bt.kind ~= "line" then
			return false, "Invalid line battalion"
		end
		if not Military.isBattalionUnlocked(nation, bt) then
			return false, bt.name .. " has not been researched"
		end
	end
	for _, id in support do
		local bt = Battalions.byId[id]
		if not bt or bt.kind ~= "support" then
			return false, "Invalid support company"
		end
		if seen[id] then
			return false, "Each support company can only be added once"
		end
		seen[id] = true
		if not Military.isBattalionUnlocked(nation, bt) then
			return false, bt.name .. " has not been researched"
		end
	end
	return true, nil
end

-- Army experience needed to turn template `old` into (line, support).
function Military.templateEditCost(old, line, support): number
	local function counts(list)
		local c = {}
		for _, id in list do
			c[id] = (c[id] or 0) + 1
		end
		return c
	end
	local diff = 0
	local function compare(a, b)
		local ca, cb = counts(a), counts(b)
		local keys = {}
		for k in ca do
			keys[k] = true
		end
		for k in cb do
			keys[k] = true
		end
		for k in keys do
			diff += math.abs((ca[k] or 0) - (cb[k] or 0))
		end
	end
	if old then
		compare(old.line, line)
		compare(old.support, support)
	else
		diff = #line + #support
	end
	return math.min(Config.TEMPLATE_EDIT_MAX_XP, diff * Config.TEMPLATE_EDIT_XP)
end

function Military.templateNeeds(template)
	local needs, manpower, training, width = {}, 0, 0, 0
	local function add(id)
		local bt = Battalions.byId[id]
		for arch, n in bt.needs do
			needs[arch] = (needs[arch] or 0) + n
		end
		manpower += bt.manpower
		training = math.max(training, bt.training)
		width += bt.width
	end
	for _, id in template.line do
		add(id)
	end
	for _, id in template.support do
		add(id)
	end
	return needs, manpower, training, width
end

---------------------------------------------------------------------------
-- Stats
---------------------------------------------------------------------------

local function archetypeQuality(items)
	local total, multSum, armorSum, pierceSum, n = 0, 0, 0, 0, 0
	for id, count in items do
		if count > 0 then
			local eq = Equipment.byId[id]
			total += count
			multSum += eq.mult * count
			if eq.armor then
				armorSum += eq.armor * count
			end
			if eq.piercing then
				pierceSum += eq.piercing * count
				n += count
			end
		end
	end
	if total == 0 then
		return 0, 1, nil, nil
	end
	return total, multSum / total, (if armorSum > 0 then armorSum / total else nil), (if n > 0 then pierceSum / n else nil)
end

-- Computes division stats from template + held equipment + national modifiers.
function Military.computeStats(nation, template, equipment)
	local needs, manpower = Military.templateNeeds(template)
	local fill, quality, eqArmor, eqPierce = {}, {}, {}, {}
	for arch, need in needs do
		local have, q, a, p = archetypeQuality(equipment[arch] or {})
		fill[arch] = math.min(1, have / need)
		quality[arch] = q
		eqArmor[arch] = a
		eqPierce[arch] = p
	end

	local s = {
		maxHp = 0, maxOrg = 0, soft = 0, hard = 0, defense = 0, breakthrough = 0,
		armor = 0, piercing = 0, hardness = 0, speed = math.huge, width = 0,
		supplyUse = 0, maxManpower = manpower, needs = needs,
		special = { entrenchRate = 0, fortIgnore = 0, attack = 0, casualties = 0, orgRecovery = 0,
			supplyUse = 0, airDefense = 0 },
		terrainBonus = {},
	}
	local orgSum, orgCount = 0, 0
	local armorMax, armorSum, pierceMax, pierceSum, hardSum, lineCount = 0, 0, 0, 0, 0, 0
	local armorUnits = 0
	local terrainCounts = {}

	local function addBattalion(id)
		local bt = Battalions.byId[id]
		local f = fill[bt.primary] or 0
		local q = quality[bt.primary] or 1
		local scale = f * q
		s.maxHp += bt.hp
		orgSum += bt.org
		orgCount += 1
		s.soft += bt.soft * scale
		s.hard += bt.hard * scale
		s.defense += bt.defense * (0.4 + 0.6 * f) * q
		s.breakthrough += bt.breakthrough * scale
		s.width += bt.width
		s.supplyUse += bt.supply
		local speed = bt.speed
		if bt.needs.truck and bt.kind == "line" then
			speed = 4 + (bt.speed - 4) * (fill.truck or 0)
		end
		s.speed = math.min(s.speed, speed)
		if bt.special then
			for k, v in bt.special do
				s.special[k] = (s.special[k] or 0) + v
			end
		end
		if bt.kind == "line" then
			local armor = eqArmor[bt.primary] or bt.armor
			local pierce = eqPierce[bt.primary] or bt.piercing
			if bt.hardness >= 0.5 then
				armorUnits += 1
			end
			armorMax = math.max(armorMax, armor)
			armorSum += armor
			pierceMax = math.max(pierceMax, pierce)
			pierceSum += pierce
			hardSum += bt.hardness
			lineCount += 1
			if bt.terrainBonus then
				for t, v in bt.terrainBonus do
					terrainCounts[t] = (terrainCounts[t] or 0) + v
				end
			end
		end
	end
	for _, id in template.line do
		addBattalion(id)
	end
	for _, id in template.support do
		addBattalion(id)
	end

	if lineCount > 0 then
		s.armor = armorMax * 0.3 + (armorSum / lineCount) * 0.7
		s.piercing = pierceMax * 0.4 + (pierceSum / lineCount) * 0.6
		s.hardness = hardSum / lineCount
		for t, v in terrainCounts do
			s.terrainBonus[t] = v / lineCount
		end
	end
	s.maxOrg = if orgCount > 0 then orgSum / orgCount else 0
	if s.speed == math.huge then
		s.speed = 4
	end

	local m = function(k)
		return Modifiers.get(nation, k)
	end
	local armorShare = if lineCount > 0 then armorUnits / lineCount else 0
	local atk = 1 + m("army_attack") + m("armor_attack") * armorShare + s.special.attack
	s.soft *= atk + m("soft_attack")
	s.hard *= atk + m("hard_attack")
	s.defense *= 1 + m("army_defense")
	s.breakthrough *= 1 + m("army_breakthrough") + m("armor_attack") * armorShare
	s.maxOrg *= 1 + m("army_org")
	s.speed *= 1 + m("army_speed")
	s.supplyUse *= math.max(0.2, 1 + m("supply_use") + s.special.supplyUse)
	s.eqFill = fill
	return s
end

function Military.equipmentFill(div): number
	local need, have = 0, 0
	for arch, n in div.stats.needs do
		local weight = Equipment.byArchetype[arch][#Equipment.byArchetype[arch]].cost
		local held = 0
		for _, c in div.equipment[arch] or {} do
			held += c
		end
		need += n * weight
		have += math.min(n, held) * weight
	end
	if need <= 0 then
		return 1
	end
	return have / need
end

function Military.updateStrength(div)
	local eqFill = Military.equipmentFill(div)
	local mpFill = if div.stats.maxManpower > 0 then div.manpower / div.stats.maxManpower else 1
	div.strength = math.clamp(0.5 * eqFill + 0.5 * mpFill, 0, 1)
	div.hp = div.stats.maxHp * div.strength
end

function Military.refreshStats(world, div)
	local nation = world.nations[div.nation]
	local template = nation.templates[div.templateId]
	local oldMax = div.stats and div.stats.maxOrg or nil
	div.stats = Military.computeStats(nation, template, div.equipment)
	if oldMax and oldMax > 0 then
		div.org = math.min(div.org, div.stats.maxOrg)
	end
	Military.updateStrength(div)
end

---------------------------------------------------------------------------
-- Division lifecycle
---------------------------------------------------------------------------

local function ordinal(n: number): string
	local suffix = "th"
	local m100 = n % 100
	if m100 < 11 or m100 > 13 then
		local m10 = n % 10
		if m10 == 1 then
			suffix = "st"
		elseif m10 == 2 then
			suffix = "nd"
		elseif m10 == 3 then
			suffix = "rd"
		end
	end
	return tostring(n) .. suffix
end

function Military.createDivision(world, nation, templateId: number, location: number, equipment, manpower: number, xp: number?)
	local template = nation.templates[templateId]
	local id = world.nextIds.division
	world.nextIds.division += 1
	nation.divisionCounter[template.name] = (nation.divisionCounter[template.name] or 0) + 1
	local div = {
		id = id,
		nation = nation.tag,
		templateId = templateId,
		name = ordinal(nation.divisionCounter[template.name]) .. " " .. template.name,
		location = location,
		path = {},
		moveProgress = 0,
		strat = false,
		equipment = equipment,
		manpower = manpower,
		org = 0,
		entrench = 0,
		battle = nil,
		armyId = nil,
		xp = xp or 0.1,
		supply = 1,
	}
	Military.refreshStats(world, div)
	div.org = div.stats.maxOrg
	world.divisions[id] = div
	return div
end

-- Full equipment for a template drawn from nothing (starting armies).
function Military.freeEquipment(nation, template)
	local needs = Military.templateNeeds(template)
	local eq = {}
	for arch, n in needs do
		local best = nil
		for _, e in Equipment.byArchetype[arch] do
			if Economy.isUnlocked(nation, e) then
				best = e
				break
			end
		end
		best = best or Equipment.byArchetype[arch][#Equipment.byArchetype[arch]]
		eq[arch] = { [best.id] = n }
	end
	return eq
end

function Military.disband(world, div, returnEquipment: boolean)
	local nation = world.nations[div.nation]
	if returnEquipment and nation then
		for _, items in div.equipment do
			Economy.returnEquipment(nation, items)
		end
		nation.manpowerUsed = math.max(0, nation.manpowerUsed - div.manpower)
	end
	if div.armyId and world.armies[div.armyId] then
		local army = world.armies[div.armyId]
		local i = table.find(army.divisions, div.id)
		if i then
			table.remove(army.divisions, i)
		end
	end
	world.divisions[div.id] = nil
	world._divDirty = true
end

-- Remove strength from a division: destroys equipment and kills soldiers.
function Military.applyHpDamage(world, div, dmg: number)
	if dmg <= 0 or div.stats.maxHp <= 0 then
		return
	end
	local nation = world.nations[div.nation]
	local frac = math.min(1, dmg / div.stats.maxHp)
	for arch, need in div.stats.needs do
		local loss = need * frac
		local items = div.equipment[arch]
		if items then
			-- lose worst equipment first
			local arr = Equipment.byArchetype[arch]
			for i = #arr, 1, -1 do
				if loss <= 0 then
					break
				end
				local id = arr[i].id
				local have = items[id] or 0
				if have > 0 then
					local l = math.min(have, loss)
					items[id] = have - l
					loss -= l
				end
			end
		end
	end
	local cas = math.max(0.2, 1 + Modifiers.get(nation, "casualties") + div.stats.special.casualties)
	local mpLoss = math.min(div.manpower, div.stats.maxManpower * frac * cas)
	div.manpower -= mpLoss
	nation.casualties += mpLoss
	Military.updateStrength(div)
end

---------------------------------------------------------------------------
-- Location index (rebuilt each hour)
---------------------------------------------------------------------------

function Military.index(world)
	local byProv = {}
	for _, div in world.divisions do
		local list = byProv[div.location]
		if not list then
			list = {}
			byProv[div.location] = list
		end
		table.insert(list, div)
	end
	world._provDivs = byProv
	return byProv
end

function Military.divisionsAt(world, provId: number)
	if not world._provDivs then
		Military.index(world)
	end
	return world._provDivs[provId] or {}
end

function Military.enemiesAt(world, tag: string, provId: number)
	local out = {}
	local enemies = Relations.enemySet(world, tag)
	for _, d in Military.divisionsAt(world, provId) do
		if enemies[d.nation] then
			table.insert(out, d)
		end
	end
	return out
end

function Military.divisionsOf(world, tag: string)
	local out = {}
	for _, d in world.divisions do
		if d.nation == tag then
			table.insert(out, d)
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

-- Province where new units appear.
function Military.deployProvince(world, nation): number?
	local provinces = world.map.provinces
	local cap = provinces[nation.capital]
	if cap and cap.controller == nation.tag then
		return cap.id
	end
	for _, st in Economy.ownedStates(world, nation.tag) do
		if provinces[st.capital].controller == nation.tag then
			return st.capital
		end
	end
	for _, p in provinces do
		if p.controller == nation.tag then
			return p.id
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Recruitment
---------------------------------------------------------------------------

function Military.queueRecruit(world, nation, templateId: number, count: number)
	for _ = 1, count do
		local id = world.nextIds.recruit
		world.nextIds.recruit += 1
		local _, _, training = Military.templateNeeds(nation.templates[templateId])
		table.insert(nation.recruitQueue, {
			id = id,
			templateId = templateId,
			progress = 0,
			training = training,
			equipment = {},
			manpower = 0,
		})
	end
end

local function entryFill(entry, needs, manpowerNeed)
	local total, have = 0, 0
	for arch, n in needs do
		local held = 0
		for _, c in entry.equipment[arch] or {} do
			held += c
		end
		total += 1
		have += math.min(1, held / n)
	end
	local eqFill = if total > 0 then have / total else 1
	return eqFill, (if manpowerNeed > 0 then entry.manpower / manpowerNeed else 1)
end
Military.entryFill = entryFill

function Military.cancelRecruit(world, nation, entryId: number): boolean
	for i, entry in nation.recruitQueue do
		if entry.id == entryId then
			for _, items in entry.equipment do
				Economy.returnEquipment(nation, items)
			end
			nation.manpowerUsed = math.max(0, nation.manpowerUsed - entry.manpower)
			table.remove(nation.recruitQueue, i)
			return true
		end
	end
	return false
end

local function runRecruitment(world, nation)
	local speed = 1 / math.max(0.3, 1 + Modifiers.get(nation, "training_time"))
	local i = 1
	while i <= #nation.recruitQueue do
		local entry = nation.recruitQueue[i]
		local template = nation.templates[entry.templateId]
		if not template then
			Military.cancelRecruit(world, nation, entry.id)
			continue
		end
		local needs, mpNeed = Military.templateNeeds(template)
		-- manpower
		local mpMissing = mpNeed - entry.manpower
		if mpMissing > 0 then
			local take = math.min(mpMissing, nation.manpower)
			if take > 0 then
				entry.manpower += take
				nation.manpower -= take
				nation.manpowerUsed += take
			end
		end
		-- equipment
		for arch, n in needs do
			entry.equipment[arch] = entry.equipment[arch] or {}
			local held = 0
			for _, c in entry.equipment[arch] do
				held += c
			end
			if held < n then
				local taken = Economy.takeEquipment(nation, arch, n - held)
				for id, c in taken do
					entry.equipment[arch][id] = (entry.equipment[arch][id] or 0) + c
				end
			end
		end
		local eqFill, mpFill = entryFill(entry, needs, mpNeed)
		if mpFill >= 0.999 and eqFill >= 0.5 then
			entry.progress = math.min(entry.training, entry.progress + speed)
		end
		entry.eqFill, entry.mpFill = eqFill, mpFill
		if entry.progress >= entry.training and eqFill >= 0.9 then
			local loc = Military.deployProvince(world, nation)
			if loc then
				local div = Military.createDivision(world, nation, entry.templateId, loc, entry.equipment, entry.manpower, 0.15)
				table.remove(nation.recruitQueue, i)
				Events.push(world, nation.tag, "military", "Division ready", div.name .. " has finished training.")
				continue
			end
		end
		i += 1
	end
end

---------------------------------------------------------------------------
-- Reinforcement & upgrades
---------------------------------------------------------------------------

local function reinforce(world, nation, div)
	if div.supply < 0.3 then
		return
	end
	local rate = Config.REINFORCE_RATE * (1 + Modifiers.get(nation, "reinforce_rate")) * div.supply
	local changed = false
	for arch, need in div.stats.needs do
		local items = div.equipment[arch]
		if not items then
			items = {}
			div.equipment[arch] = items
		end
		local held = 0
		for _, c in items do
			held += c
		end
		local missing = need - held
		if missing >= 1 then
			local taken = Economy.takeEquipment(nation, arch, math.min(math.floor(missing), math.ceil(need * rate)))
			for id, c in taken do
				items[id] = (items[id] or 0) + c
				changed = true
			end
		end
		-- upgrade: swap a few old items for better ones in stock
		local arr = Equipment.byArchetype[arch]
		if #arr > 1 then
			local best = nil
			for _, e in arr do
				if math.floor(nation.stockpile[e.id] or 0) > 0 then
					best = e
					break
				end
			end
			if best then
				local budget = math.ceil(need * 0.05)
				for j = #arr, 1, -1 do
					local e = arr[j]
					if e.tier >= best.tier or budget <= 0 then
						break
					end
					local have = items[e.id] or 0
					local swap = math.min(have, budget, math.floor(nation.stockpile[best.id] or 0))
					if swap > 0 then
						items[e.id] = have - swap
						items[best.id] = (items[best.id] or 0) + swap
						nation.stockpile[best.id] -= swap
						nation.stockpile[e.id] = (nation.stockpile[e.id] or 0) + swap
						budget -= swap
						changed = true
					end
				end
			end
		end
	end
	local mpMissing = div.stats.maxManpower - div.manpower
	if mpMissing >= 1 then
		local take = math.min(mpMissing, math.ceil(div.stats.maxManpower * rate), nation.manpower)
		if take > 0 then
			div.manpower += take
			nation.manpower -= take
			nation.manpowerUsed += take
			changed = true
		end
	end
	if changed then
		Military.refreshStats(world, div)
	end
end

function Military.daily(world, nation)
	local divs = Military.divisionsOf(world, nation.tag)
	if nation._statsDirty then
		nation._statsDirty = false
		for _, div in divs do
			Military.refreshStats(world, div)
		end
	end
	local function doReinforce()
		for _, div in divs do
			reinforce(world, nation, div)
		end
	end
	if nation.recruitPriority == "recruit" then
		runRecruitment(world, nation)
		doReinforce()
	else
		doReinforce()
		runRecruitment(world, nation)
	end
	-- attrition with no supply; exercise costs
	for _, div in divs do
		if div.supply <= 0.01 then
			Military.applyHpDamage(world, div, div.stats.maxHp * Config.OUT_OF_SUPPLY_ATTRITION)
		end
		local army = div.armyId and world.armies[div.armyId]
		if army and army.order.type == "exercise" and not div.battle then
			div.xp = math.min(1, div.xp + 0.004)
			nation.armyXP += Config.EXERCISE_XP_PER_DIVISION * (1 + Modifiers.get(nation, "army_xp_gain"))
			Military.applyHpDamage(world, div, div.stats.maxHp * 0.002)
		end
	end
end

---------------------------------------------------------------------------
-- Hourly organisation & entrenchment
---------------------------------------------------------------------------

function Military.hourly(world)
	for _, div in world.divisions do
		local nation = world.nations[div.nation]
		local moving = #div.path > 0
		if not div.battle then
			local rate = if moving then Config.ORG_RECOVERY_MOVING else Config.ORG_RECOVERY_PER_HOUR
			if div.strat and moving then
				rate = 0
			end
			rate *= (1 + Modifiers.get(nation, "org_recovery") + div.stats.special.orgRecovery)
			rate *= math.max(0.2, div.supply)
			div.org = math.min(div.stats.maxOrg, div.org + div.stats.maxOrg * rate)
		end
		if moving or div.attacking then
			div.entrench = 0
		else
			local maxE = Config.ENTRENCH_MAX + Modifiers.get(nation, "entrench_max")
			div.entrench = math.min(maxE, div.entrench + Config.ENTRENCH_PER_HOUR * (1 + div.stats.special.entrenchRate))
		end
	end
end

---------------------------------------------------------------------------
-- Generals & armies
---------------------------------------------------------------------------

function Military.generalOf(world, div)
	local army = div.armyId and world.armies[div.armyId]
	if not army or not army.general then
		return nil, nil
	end
	local nation = world.nations[div.nation]
	for _, g in nation.generals do
		if g.id == army.general then
			return g, army
		end
	end
	return nil, army
end

function Military.createArmy(world, nation, name: string, divIds)
	local id = world.nextIds.army
	world.nextIds.army += 1
	local army = {
		id = id,
		nation = nation.tag,
		name = name,
		general = nil,
		divisions = {},
		order = { type = "none" },
	}
	world.armies[id] = army
	for _, divId in divIds or {} do
		Military.assignToArmy(world, army, world.divisions[divId])
	end
	return army
end

function Military.assignToArmy(world, army, div)
	if not div or div.nation ~= army.nation then
		return false
	end
	if #army.divisions >= Config.MAX_DIVISIONS_PER_ARMY then
		return false
	end
	if div.armyId and world.armies[div.armyId] then
		local old = world.armies[div.armyId]
		local i = table.find(old.divisions, div.id)
		if i then
			table.remove(old.divisions, i)
		end
	end
	div.armyId = army.id
	div.holdTarget = nil
	table.insert(army.divisions, div.id)
	return true
end

function Military.disbandArmy(world, army)
	for _, divId in army.divisions do
		local div = world.divisions[divId]
		if div then
			div.armyId = nil
			div.holdTarget = nil
		end
	end
	world.armies[army.id] = nil
end

function Military.gainGeneralXP(world, general, amount: number)
	general.xp += amount
	local thresholds = { 150, 400, 800, 1400, 2200 }
	local nextLevel = thresholds[general.level]
	if nextLevel and general.xp >= nextLevel then
		general.level += 1
		local skills = { "attack", "defense", "logistics" }
		local s = world.rng:pick(skills)
		general[s] = math.min(6, general[s] + 1)
	end
end

return Military
