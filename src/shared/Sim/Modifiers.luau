--[[
	Modifiers: national bonuses aggregated from laws, advisors, technologies,
	agenda spirits and doctrines.

	Keys (all additive):
	  production_output, efficiency_cap, efficiency_growth, construction_speed,
	  mil_construction, research_speed, research_<category>, building_slots,
	  resource_output, pc_gain, stability, war_support, army_attack, army_defense,
	  army_org, army_speed, army_breakthrough, soft_attack, hard_attack,
	  armor_attack, recruitable_pop, training_time, army_xp_gain, entrench_max,
	  fort_bonus, supply_use, reinforce_rate, org_recovery, air_attack,
	  air_defense, justify_cost, justify_time, casualties
]]

local Laws = require(script.Parent.Parent.Data.Laws)
local Advisors = require(script.Parent.Parent.Data.Advisors)
local Technologies = require(script.Parent.Parent.Data.Technologies)
local Doctrines = require(script.Parent.Parent.Data.Doctrines)

local Modifiers = {}

local function addAll(mods, source)
	if not source then
		return
	end
	for k, v in source do
		mods[k] = (mods[k] or 0) + v
	end
end

function Modifiers.recompute(nation)
	local mods = {}
	for _, lawId in nation.laws do
		local law = Laws.byId[lawId]
		if law then
			addAll(mods, law.modifiers)
		end
	end
	for _, advId in nation.advisors do
		local adv = Advisors.byId[advId]
		if adv then
			addAll(mods, adv.modifiers)
		end
	end
	for techId in nation.research.done do
		local tech = Technologies.byId[techId]
		if tech then
			addAll(mods, tech.modifiers)
		end
	end
	for _, spirit in nation.spirits do
		mods[spirit.key] = (mods[spirit.key] or 0) + spirit.value
	end
	local school = nation.doctrine.school and Doctrines.byId[nation.doctrine.school]
	if school then
		for i = 1, nation.doctrine.tier do
			addAll(mods, school.tiers[i].modifiers)
		end
	end
	nation.modifiers = mods
	nation._statsDirty = true
end

function Modifiers.get(nation, key: string): number
	return nation.modifiers[key] or 0
end

return Modifiers
