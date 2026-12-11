local Loader = require("./loader")
local Simulation = Loader.require("src/shared/Sim/Simulation")
local Events = Loader.require("src/shared/Sim/Events")
local Relations = Loader.require("src/shared/Sim/Relations")
local Diplomacy = Loader.require("src/shared/Sim/Diplomacy")
local world = Simulation.newWorld()
local watching = nil
for d = 1, 1000 do
	Simulation.advanceDays(world, 1)
	for _, e in Events.drain(world) do
		if e.tag == nil and e.kind == "war" and string.find(e.title, "War declared") then
			print(d, e.text)
			watching = true
		end
	end
	if watching then
		local line = ""
		for _, tag in world.nationOrder do
			local n = world.nations[tag]
			if not n.eliminated and Relations.atWar(world, tag) then
				local owned, ctrl, divs, enemyDivs = 0, 0, 0, 0
				for _, p in world.map.provinces do
					if p.owner == tag then owned += 1; if p.controller == tag then ctrl += 1 end end
				end
				for _, dv in world.divisions do if dv.nation == tag then divs += 1 end end
				line ..= (string.format("%s %d/%d sur %.2f lim %.2f divs %d | ", tag, ctrl, owned, Diplomacy.surrenderProgress(world, tag), Diplomacy.surrenderLimit(n), divs))
			end
		end
		print(line .. "day " .. d)
	end
	if world.gameOver then break end
end
