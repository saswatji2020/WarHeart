--[[
	Politics: political capital, stability, war resolve, laws, advisors,
	national agendas, decisions, doctrines and effect scripting.
]]

local Config = require(script.Parent.Parent.Config)
local Laws = require(script.Parent.Parent.Data.Laws)
local Advisors = require(script.Parent.Parent.Data.Advisors)
local Agendas = require(script.Parent.Parent.Data.Agendas)
local Decisions = require(script.Parent.Parent.Data.Decisions)
local Doctrines = require(script.Parent.Parent.Data.Doctrines)
local Technologies = require(script.Parent.Parent.Data.Technologies)
local Modifiers = require(script.Parent.Modifiers)
local Relations = require(script.Parent.Relations)
local Economy = require(script.Parent.Economy)
local Research = require(script.Parent.Research)
local Diplomacy = require(script.Parent.Diplomacy)
local Events = require(script.Parent.Events)

local Politics = {}

---------------------------------------------------------------------------
-- Stability & war resolve
---------------------------------------------------------------------------

local OFFENSIVE_PENALTY = {
	Republic = 0.15,
	Crown = 0.1,
	Unaligned = 0.1,
	Collective = 0.03,
	Dominion = 0.0,
}

function Politics.recomputeMorale(world, nation)
	local atWar = Relations.atWar(world, nation.tag)
	local stab = nation.stabilityBase + Modifiers.get(nation, "stability")
	if atWar and Relations.isOffensiveWar(world, nation.tag) then
		stab -= OFFENSIVE_PENALTY[nation.ideology] or 0.05
	end
	stab -= (nation.surrender or 0) * 0.3
	nation.stability = math.clamp(stab, 0, 1)

	local ws = nation.warSupportBase + Modifiers.get(nation, "war_support") + world.tension * 0.002
	if Relations.isDefensiveWar(world, nation.tag) then
		ws += 0.15
	end
	ws -= math.min(0.2, nation.casualties / 2000000)
	nation.warSupport = math.clamp(ws, 0, 1)
end

function Politics.pcGain(nation): number
	local gain = Config.BASE_PC_GAIN + Modifiers.get(nation, "pc_gain")
	if nation.stability < 0.5 then
		gain *= 1 - (0.5 - nation.stability)
	else
		gain *= 1 + (nation.stability - 0.5) * 0.2
	end
	return gain
end

---------------------------------------------------------------------------
-- Laws
---------------------------------------------------------------------------

function Politics.lawAllowed(world, nation, law): (boolean, string?)
	local req = law.requires
	if not req then
		return true, nil
	end
	local atWar = Relations.atWar(world, nation.tag)
	if req.atWar and not atWar then
		return false, "Requires being at war"
	end
	if req.tension and world.tension < req.tension and not (req.atWarOr and atWar) then
		return false, string.format("Requires %d%% world tension%s", req.tension, if req.atWarOr then " or war" else "")
	end
	if req.warSupport and nation.warSupport < req.warSupport then
		return false, string.format("Requires %d%% war resolve", math.floor(req.warSupport * 100))
	end
	return true, nil
end

function Politics.canChangeLaw(world, nation, lawId: string): (boolean, string?)
	local law = Laws.byId[lawId]
	if not law then
		return false, "Unknown law"
	end
	if nation.laws[law.category] == lawId then
		return false, "Already in effect"
	end
	local ok, err = Politics.lawAllowed(world, nation, law)
	if not ok then
		return false, err
	end
	if nation.pc < Config.LAW_CHANGE_COST then
		return false, "Not enough political capital"
	end
	return true, nil
end

function Politics.changeLaw(world, nation, lawId: string)
	local law = Laws.byId[lawId]
	nation.pc -= Config.LAW_CHANGE_COST
	nation.laws[law.category] = lawId
	Modifiers.recompute(nation)
	Economy.refresh(world, nation)
end

---------------------------------------------------------------------------
-- Advisors
---------------------------------------------------------------------------

function Politics.advisorCount(nation, slot: string): number
	local n = 0
	for _, id in nation.advisors do
		local a = Advisors.byId[id]
		if a and a.slot == slot then
			n += 1
		end
	end
	return n
end

function Politics.canHire(nation, advisorId: string): (boolean, string?)
	local adv = Advisors.byId[advisorId]
	if not adv then
		return false, "Unknown advisor"
	end
	if table.find(nation.advisors, advisorId) then
		return false, "Already hired"
	end
	local max = if adv.slot == "political" then Config.MAX_POLITICAL_ADVISORS else Config.MAX_MILITARY_ADVISORS
	if Politics.advisorCount(nation, adv.slot) >= max then
		return false, "No free " .. adv.slot .. " advisor slot"
	end
	if nation.pc < Config.ADVISOR_COST then
		return false, "Not enough political capital"
	end
	return true, nil
end

function Politics.hire(nation, advisorId: string)
	nation.pc -= Config.ADVISOR_COST
	table.insert(nation.advisors, advisorId)
	Modifiers.recompute(nation)
end

function Politics.fire(nation, advisorId: string)
	local i = table.find(nation.advisors, advisorId)
	if i then
		table.remove(nation.advisors, i)
		Modifiers.recompute(nation)
	end
end

---------------------------------------------------------------------------
-- Agendas
---------------------------------------------------------------------------

function Politics.agendaAvailable(world, nation, agendaId: string): (boolean, string?)
	local a = Agendas.byId[agendaId]
	if not a or (a.owner and a.owner ~= nation.tag) then
		return false, "Unknown agenda"
	end
	if nation.agenda.done[agendaId] then
		return false, "Already completed"
	end
	for _, pre in a.prereqs do
		if not nation.agenda.done[pre] then
			return false, "Requires " .. Agendas.byId[pre].name
		end
	end
	if a.prereqsAny then
		local any = false
		for _, pre in a.prereqsAny do
			if nation.agenda.done[pre] then
				any = true
			end
		end
		if not any then
			return false, "Requires one of its predecessors"
		end
	end
	for _, ex in a.exclusive or {} do
		if nation.agenda.done[ex] then
			return false, "Excluded by " .. Agendas.byId[ex].name
		end
	end
	local req = a.requires
	if req then
		if req.tension and world.tension < req.tension then
			return false, string.format("Requires %d%% world tension", req.tension)
		end
		if req.targetAlive then
			local t = world.nations[req.targetAlive]
			if not t or t.eliminated then
				return false, "Target no longer exists"
			end
		end
	end
	return true, nil
end

function Politics.startAgenda(world, nation, agendaId: string): (boolean, string?)
	local ok, err = Politics.agendaAvailable(world, nation, agendaId)
	if not ok then
		return false, err
	end
	if nation.agenda.current then
		return false, "Another agenda is in progress"
	end
	nation.agenda.current = { id = agendaId, progress = nation.agenda.partial[agendaId] or 0 }
	nation.agenda.partial[agendaId] = nil
	return true, nil
end

function Politics.cancelAgenda(nation)
	local cur = nation.agenda.current
	if cur then
		nation.agenda.partial[cur.id] = cur.progress
		nation.agenda.current = nil
	end
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------

function Politics.applyEffects(world, nation, effects)
	for _, e in effects do
		local t = e.type
		if t == "pc" then
			nation.pc = math.min(Config.PC_CAP, nation.pc + e.value)
		elseif t == "stability" then
			nation.stabilityBase += e.value
		elseif t == "war_support" then
			nation.warSupportBase += e.value
		elseif t == "army_xp" then
			nation.armyXP += e.value
		elseif t == "tension" then
			Diplomacy.addTension(world, e.value)
		elseif t == "modifier" then
			table.insert(nation.spirits, { key = e.key, value = e.value })
			Modifiers.recompute(nation)
		elseif t == "factories" then
			Economy.addFactories(world, nation, e.building, e.count)
		elseif t == "infra" then
			Economy.addInfra(world, nation, e.count)
		elseif t == "resource" then
			Economy.addResource(world, nation, e.resource, e.amount)
		elseif t == "forts" then
			Economy.addForts(world, nation, e.level, e.facing)
		elseif t == "research_slot" then
			Research.addSlot(nation)
		elseif t == "tech" then
			if Technologies.byId[e.id] and not nation.research.done[e.id] then
				for i = 1, nation.research.slots do
					local slot = nation.research.active[i]
					if slot and slot.tech == e.id then
						nation.research.active[i] = false
					end
				end
				Research.complete(world, nation, e.id)
			end
		elseif t == "wargoal" then
			local target = world.nations[e.target]
			if target and not target.eliminated and not Relations.areAllied(world, nation.tag, e.target) then
				nation.wargoals[e.target] = true
				Events.push(world, e.target, "diplomacy", "Threat",
					nation.name .. " has laid claim to our lands.")
			end
		elseif t == "create_faction" then
			if not nation.faction then
				Diplomacy.createFaction(world, nation, e.name)
			end
		elseif t == "invite" then
			local target = world.nations[e.target]
			if target and not target.eliminated then
				Diplomacy.invite(world, nation.tag, e.target)
			end
		elseif t == "request_join" then
			local target = world.nations[e.target]
			if target and not target.eliminated and target.faction and not nation.faction then
				Diplomacy.requestJoin(world, nation.tag, e.target)
			end
		elseif t == "guarantee" then
			local target = world.nations[e.target]
			if target and not target.eliminated and not Relations.isAtWar(world, nation.tag, e.target) then
				Diplomacy.guarantee(world, nation.tag, e.target)
			end
		elseif t == "opinion" then
			Diplomacy.addOpinion(world, nation.tag, e.target, e.value)
			Diplomacy.addOpinion(world, e.target, nation.tag, e.value)
		end
	end
	Economy.refresh(world, nation)
end

---------------------------------------------------------------------------
-- Decisions
---------------------------------------------------------------------------

function Politics.canTakeDecision(world, nation, decisionId: string): (boolean, string?)
	local d = Decisions.byId[decisionId]
	if not d then
		return false, "Unknown decision"
	end
	local readyDay = nation.decisionCooldowns[decisionId]
	if readyDay and world.day < readyDay then
		return false, string.format("Available again in %d days", readyDay - world.day)
	end
	if d.requires and d.requires.atWar and not Relations.atWar(world, nation.tag) then
		return false, "Requires being at war"
	end
	if nation.pc < d.cost then
		return false, "Not enough political capital"
	end
	return true, nil
end

function Politics.takeDecision(world, nation, decisionId: string)
	local d = Decisions.byId[decisionId]
	nation.pc -= d.cost
	nation.decisionCooldowns[decisionId] = world.day + d.cooldown
	if decisionId == "war_bonds" then
		nation.warSupportBase += 0.06
		nation.stabilityBase -= 0.02
	elseif decisionId == "propaganda" then
		nation.stabilityBase += 0.06
	elseif decisionId == "army_drills" then
		nation.armyXP += 40
	elseif decisionId == "prospecting" then
		Economy.addResource(world, nation, "steel", 4)
	elseif decisionId == "emergency_conversion" then
		local converted = 0
		for _, st in Economy.ownedStates(world, nation.tag) do
			while st.civ > 0 and converted < 2 and Economy.stateActive(world, st) do
				st.civ -= 1
				st.mil += 1
				converted += 1
				world._stateDirty[st.id] = true
			end
			if converted >= 2 then
				break
			end
		end
	elseif decisionId == "national_census" then
		for _, st in Economy.ownedStates(world, nation.tag) do
			if Economy.isCore(st, nation.tag) then
				st.pop = math.floor(st.pop * 1.05)
			end
		end
	end
	Politics.recomputeMorale(world, nation)
	Economy.refresh(world, nation)
	Events.push(world, nation.tag, "info", d.name, d.desc)
end

---------------------------------------------------------------------------
-- Doctrines
---------------------------------------------------------------------------

function Politics.nextDoctrineCost(nation, schoolId: string): (number?, string?)
	local school = Doctrines.byId[schoolId]
	if not school then
		return nil, "Unknown doctrine"
	end
	local tier = if nation.doctrine.school == schoolId then nation.doctrine.tier + 1 else 1
	local t = school.tiers[tier]
	if not t then
		return nil, "Doctrine complete"
	end
	return t.cost, nil
end

function Politics.buyDoctrine(world, nation, schoolId: string): (boolean, string?)
	local cost, err = Politics.nextDoctrineCost(nation, schoolId)
	if not cost then
		return false, err
	end
	if nation.armyXP < cost then
		return false, "Not enough army experience"
	end
	nation.armyXP -= cost
	if nation.doctrine.school ~= schoolId then
		nation.doctrine.school = schoolId
		nation.doctrine.tier = 1
	else
		nation.doctrine.tier += 1
	end
	Modifiers.recompute(nation)
	return true, nil
end

---------------------------------------------------------------------------
-- Daily
---------------------------------------------------------------------------

function Politics.daily(world, nation)
	Politics.recomputeMorale(world, nation)
	nation.pc = math.min(Config.PC_CAP, nation.pc + Politics.pcGain(nation))
	nation.armyXP += Config.BASE_ARMY_XP_GAIN * (1 + Modifiers.get(nation, "army_xp_gain"))
		* (if nation.major then 1 else 0.6)

	local cur = nation.agenda.current
	if cur then
		local ok = Politics.agendaAvailable(world, nation, cur.id)
		if not ok then
			nation.agenda.current = nil
		else
			cur.progress += 1
			local a = Agendas.byId[cur.id]
			if cur.progress >= a.days then
				nation.agenda.current = nil
				nation.agenda.done[a.id] = true
				Politics.applyEffects(world, nation, a.effects)
				Events.push(world, nation.tag, "agenda", "Agenda complete", a.name .. ": " .. (a.desc or ""))
			end
		end
	end

	-- expire stale diplomatic requests
	for k, v in nation.pendingInvites do
		if world.day - v.day > 60 or not world.factions[v.faction] then
			nation.pendingInvites[k] = nil
		end
	end
	for k, day in nation.pendingJoinRequests do
		if world.day - day > 60 then
			nation.pendingJoinRequests[k] = nil
		end
	end
	for k, day in nation.pendingAccessRequests do
		if world.day - day > 60 then
			nation.pendingAccessRequests[k] = nil
		end
	end
end

return Politics
