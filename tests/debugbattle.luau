local Loader = require("./loader")
local Simulation = Loader.require("src/shared/Sim/Simulation")
local Events = Loader.require("src/shared/Sim/Events")
local process = require("@lune/process")
local focus = process.args[1] or "IRN"
local day = tonumber(process.args[2]) or 710
local world = Simulation.newWorld(tonumber(process.args[3]))
Simulation.advanceDays(world, day)
Events.drain(world)
for id, b in world.battles do
	local involved = false
	for _, a in b.attackers do
		local d = world.divisions[a]
		if d and d.nation == focus then involved = true end
	end
	if involved then
		local p = world.map.provinces[b.prov]
		local s = string.format("battle@%d ctrl %s terr %s fort %d hours %d | att:", b.prov, p.controller, p.terrain, p.fort, b.hours)
		for _, a in b.attackers do
			local d = world.divisions[a]
			if d then s ..= string.format(" %d(%s org %.0f%% loc %d path1 %s)", d.id, d.nation, 100*d.org/d.stats.maxOrg, d.location, tostring(d.path[1])) else s ..= " gone" .. a end
		end
		s ..= " | def:"
		for _, a in b.defenders do
			local d = world.divisions[a]
			if d then s ..= string.format(" %d(%s org %.0f%% loc %d)", d.id, d.nation, 100*d.org/d.stats.maxOrg, d.location) else s ..= " gone" .. a end
		end
		local here = {}
		for _, d in world.divisions do if d.location == b.prov then table.insert(here, d.nation .. d.id) end end
		s ..= " | present: " .. table.concat(here, ",")
		print(s)
	end
end
