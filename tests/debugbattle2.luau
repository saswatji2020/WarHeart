local Loader = require("./loader")
local Simulation = Loader.require("src/shared/Sim/Simulation")
local Events = Loader.require("src/shared/Sim/Events")
local process = require("@lune/process")
local world = Simulation.newWorld(1234)
Simulation.advanceDays(world, 710)
Events.drain(world)
local b = world.battles[362]
for h = 1, 6 do
	Simulation.advanceHours(world, 1)
	b = world.battles[362]
	if not b then print("battle over") break end
	local s = string.format("h %d hours %d ac %s dc %s prog %.2f |", h, b.hours, tostring(b.attackerCount), tostring(b.defenderCount), b.progress)
	for _, d in world.divisions do
		if d.location == 362 then s ..= string.format(" %s%d org %.1f/%.1f str %.2f ent %.1f batt %s", d.nation, d.id, d.org, d.stats.maxOrg, d.strength, d.entrench, tostring(d.battle)) end
	end
	local a = world.divisions[1]
	s ..= string.format(" | VAL1 org %.1f/%.1f att %s", a.org, a.stats.maxOrg, tostring(a.attacking))
	print(s)
end
