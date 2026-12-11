--[[
	Research: technology slots, costs and daily progress.
]]

local Config = require(script.Parent.Parent.Config)
local Technologies = require(script.Parent.Parent.Data.Technologies)
local Modifiers = require(script.Parent.Modifiers)
local Events = require(script.Parent.Events)

local Research = {}

function Research.currentYear(world): number
	return Config.START_YEAR + world.day / 365
end

-- Days of research needed for a technology right now.
function Research.cost(world, tech): number
	local ahead = tech.year - Research.currentYear(world)
	local mult
	if ahead > 0 then
		mult = 1 + 0.3 * ahead
	else
		mult = math.max(0.6, 1 + 0.1 * ahead)
	end
	return tech.cost * mult
end

function Research.speed(nation, tech): number
	return math.max(0.1, 1 + Modifiers.get(nation, "research_speed") + Modifiers.get(nation, "research_" .. tech.category))
end

function Research.isActive(nation, techId: string): boolean
	for _, slot in nation.research.active do
		if slot and slot.tech == techId then
			return true
		end
	end
	return false
end

function Research.canResearch(nation, techId: string): (boolean, string?)
	local tech = Technologies.byId[techId]
	if not tech then
		return false, "Unknown technology"
	end
	if nation.research.done[techId] then
		return false, "Already researched"
	end
	if Research.isActive(nation, techId) then
		return false, "Already being researched"
	end
	for _, pre in tech.prereqs do
		if not nation.research.done[pre] then
			return false, "Requires " .. Technologies.byId[pre].name
		end
	end
	return true, nil
end

function Research.start(nation, slot: number, techId: string): (boolean, string?)
	if slot < 1 or slot > nation.research.slots then
		return false, "Invalid research slot"
	end
	local ok, err = Research.canResearch(nation, techId)
	if not ok then
		return false, err
	end
	local current = nation.research.active[slot]
	-- keep partial progress on the technology being replaced
	if current then
		nation.research.partial[current.tech] = current.progress
	end
	nation.research.active[slot] = { tech = techId, progress = nation.research.partial[techId] or 0 }
	nation.research.partial[techId] = nil
	return true, nil
end

function Research.cancel(nation, slot: number)
	local current = nation.research.active[slot]
	if current then
		nation.research.partial[current.tech] = current.progress
		nation.research.active[slot] = false
	end
end

function Research.complete(world, nation, techId: string)
	nation.research.done[techId] = true
	Modifiers.recompute(nation)
end

function Research.daily(world, nation)
	for i = 1, nation.research.slots do
		local slot = nation.research.active[i]
		if slot then
			local tech = Technologies.byId[slot.tech]
			slot.progress += Research.speed(nation, tech)
			if slot.progress >= Research.cost(world, tech) then
				nation.research.active[i] = false
				Research.complete(world, nation, tech.id)
				Events.push(world, nation.tag, "research", "Research complete", tech.name .. " has been researched.")
			end
		end
	end
end

function Research.addSlot(nation)
	nation.research.slots = math.min(6, nation.research.slots + 1)
	nation.research.active[nation.research.slots] = nation.research.active[nation.research.slots] or false
end

return Research
