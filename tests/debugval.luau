local Loader = require("./loader")
local Simulation = Loader.require("src/shared/Sim/Simulation")
local Events = Loader.require("src/shared/Sim/Events")
local Relations = Loader.require("src/shared/Sim/Relations")
local Orders = Loader.require("src/shared/Sim/Orders")
local process = require("@lune/process")
local world = Simulation.newWorld(tonumber(process.args[3]))
local focus = process.args[1] or "VAL"
local startDay = tonumber(process.args[2]) or 914
for d = 1, startDay + 30 do
	Simulation.advanceDays(world, 1)
	Events.drain(world)
	if d >= startDay and (d - startDay) % 4 == 0 then
		local enemiesFront = {}
		for _, a in world.armies do
			if a.nation == focus then
				local inCombat, moving, idle, front, lowOrg = 0, 0, 0, 0, 0
				local fronts = Orders.frontProvinces(world, focus, a.order.target)
				local fset = {}
				for _, p in fronts do fset[p.id] = true end
				for _, id in a.divisions do
					local dv = world.divisions[id]
					if dv then
						if dv.battle then inCombat += 1 end
						if dv.path and #dv.path > 0 then moving += 1 else idle += 1 end
						if fset[dv.location] then front += 1 end
						if dv.org < dv.stats.maxOrg * 0.3 then lowOrg += 1 end
					end
				end
				print(string.format("day %d army %d order %s/%s divs %d combat %d moving %d idle %d onfront %d lowOrg %d frontProvs %d",
					d, a.id, a.order.type, tostring(a.order.target), #a.divisions, inCombat, moving, idle, front, lowOrg, #fronts))
			end
		end
	end
end
