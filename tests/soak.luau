-- Soak test: run an all-AI campaign and report the state of the world.
local Loader = require("./loader")
local Simulation = Loader.require("src/shared/Sim/Simulation")
local Events = Loader.require("src/shared/Sim/Events")
local Util = Loader.require("src/shared/Sim/Util")
local Config = Loader.require("src/shared/Config")

local process = require("@lune/process")
local days = tonumber(process.args[1]) or 365
local seed = tonumber(process.args[2])

local t0 = os.clock()
local world = Simulation.newWorld(seed)
print(string.format("world built in %.2fs", os.clock() - t0))
local t1 = os.clock()
local lastReport = 0
for d = 1, days do
	Simulation.advanceDays(world, 1)
	for _, e in Events.drain(world) do
		if e.tag == nil then
			print(string.format("[%s] %s - %s", Util.formatDate(world.day, nil, Config.START_YEAR), e.title, e.text))
		end
	end
	if world.gameOver then
		print("GAME OVER", world.gameOver.reason, world.gameOver.winner)
		break
	end
	if d - lastReport >= 180 then
		lastReport = d
		print(string.format("--- day %d (%.1fs) tension %.0f", world.day, os.clock() - t1, world.tension))
		for _, tag in world.nationOrder do
			local n = world.nations[tag]
			if not n.eliminated then
				local divs, provs = 0, 0
				for _, dv in world.divisions do if dv.nation == tag then divs += 1 end end
				for _, p in world.map.provinces do if p.controller == tag then provs += 1 end end
				print(string.format("  %s civ %d mil %d divs %d provs %d pc %.0f stab %.2f ws %.2f mp %s xp %.0f queue %d agenda %s laws %s/%s",
					tag, n.economy.civTotal, n.economy.milTotal, divs, provs, n.pc, n.stability, n.warSupport,
					Util.formatNumber(n.manpower), n.armyXP, #n.construction,
					n.agenda.current and n.agenda.current.id or "-", n.laws.economy, n.laws.conscription))
			end
		end
	end
end
print(string.format("simulated %d days in %.2fs (%.1f ms/day)", world.day, os.clock() - t1, (os.clock() - t1) / math.max(1, world.day) * 1000))
local battles = 0
for _ in world.battles do battles += 1 end
print("active battles", battles)
