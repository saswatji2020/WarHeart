local Loader = require("./loader")
local Simulation = Loader.require("src/shared/Sim/Simulation")
local Events = Loader.require("src/shared/Sim/Events")
local Relations = Loader.require("src/shared/Sim/Relations")
local Orders = Loader.require("src/shared/Sim/Orders")
local world = Simulation.newWorld()
for d = 1, 700 do
	Simulation.advanceDays(world, 1)
	Events.drain(world)
	if d % 100 == 0 then
		local b = 0
		for _ in world.battles do b += 1 end
		print("day", d, "battles", b)
		for id, army in world.armies do
			if army.nation == "DRA" or army.nation == "IRN" or army.nation == "KAL" then
				local moving, attacking, atHold = 0, 0, 0
				for _, did in army.divisions do
					local dv = world.divisions[did]
					if dv then
						if #dv.path > 0 then moving += 1 end
						if dv.attacking then attacking += 1 end
						if dv.holdTarget and dv.location == dv.holdTarget then atHold += 1 end
					end
				end
				print("  army", id, army.nation, army.order.type, army.order.target, "#", #army.divisions, "moving", moving, "attacking", attacking, "atHold", atHold)
			end
		end
		print("  DRA enemies:")
		for e in Relations.enemySet(world, "DRA") do print("   ", e, #Orders.frontProvinces(world, "DRA", e)) end
		local kal = world.nations.KAL
		print("  KAL agenda", kal.agenda.current and kal.agenda.current.id, "done:")
		local done = {}
		for k in kal.agenda.done do table.insert(done, k) end
		print("   ", table.concat(done, ","))
	end
end
