-- Combat calibration: pit N attackers against M defenders in a chosen province.
local Loader = require("./loader")
local World = Loader.require("src/shared/Sim/World")
local Simulation = Loader.require("src/shared/Sim/Simulation")
local Military = Loader.require("src/shared/Sim/Military")
local Movement = Loader.require("src/shared/Sim/Movement")
local Combat = Loader.require("src/shared/Sim/Combat")
local Diplomacy = Loader.require("src/shared/Sim/Diplomacy")
local Relations = Loader.require("src/shared/Sim/Relations")

local function scenario(nAtt, nDef, terrain, entrench, fort, tplA, tplD)
	local world = World.new()
	-- clear all divisions and wars
	for id in world.divisions do world.divisions[id] = nil end
	world.armies = {}
	for _, n in world.nations do n.isPlayer = true end -- disable AI
	-- find a VAL province adjacent to a COR province
	local defProv, attProv
	for _, p in world.map.provinces do
		if p.owner == "COR" then
			for _, nb in p.neighbors do
				if world.map.provinces[nb].owner == "VAL" then defProv, attProv = p, world.map.provinces[nb] end
			end
		end
		if defProv then break end
	end
	defProv.terrain = terrain
	defProv.fort = fort
	world.nations.VAL.wargoals.COR = true
	Diplomacy.declareWar(world, "VAL", "COR")
	local val, cor = world.nations.VAL, world.nations.COR
	local atts, defs = {}, {}
	for i = 1, nAtt do
		local tpl = val.templates[tplA]
		local _, mp = Military.templateNeeds(tpl)
		local d = Military.createDivision(world, val, tplA, attProv.id, Military.freeEquipment(val, tpl), mp, 0.3)
		table.insert(atts, d)
	end
	for i = 1, nDef do
		local tpl = cor.templates[tplD]
		local _, mp = Military.templateNeeds(tpl)
		local d = Military.createDivision(world, cor, tplD, defProv.id, Military.freeEquipment(cor, tpl), mp, 0.3)
		d.entrench = entrench
		table.insert(defs, d)
	end
	Military.index(world)
	for _, d in atts do Movement.orderMove(world, d, defProv.id, false, false) end
	local hours = 0
	while hours < 24 * 20 do
		Military.index(world)
		Movement.hourly(world)
		Combat.hourly(world)
		Military.hourly(world)
		hours += 1
		if not world.battles[defProv.id] and hours > 2 then break end
	end
	local function summary(list)
		local alive, org, str = 0, 0, 0
		for _, d in list do
			if world.divisions[d.id] then alive += 1; org += d.org / d.stats.maxOrg; str += d.strength end
		end
		return string.format("%d alive, org %.2f, str %.2f", alive, alive > 0 and org / alive or 0, alive > 0 and str / alive or 0)
	end
	local won = defProv.controller == "VAL" or (function()
		for _, d in defs do if world.divisions[d.id] and world.divisions[d.id].location == defProv.id then return false end end
		return true end)()
	print(string.format("%dv%d %-9s ent %2d fort %d -> %3dh  attackerWon=%s | A: %s | D: %s",
		nAtt, nDef, terrain, entrench, fort, hours, tostring(won), summary(atts), summary(defs)))
end

-- template 1 = Infantry Division, 2 = Assault Division
scenario(1, 1, "plains", 0, 0, 1, 1)
scenario(2, 1, "plains", 0, 0, 1, 1)
scenario(2, 1, "plains", 10, 0, 1, 1)
scenario(3, 1, "plains", 10, 0, 1, 1)
scenario(3, 1, "plains", 10, 2, 2, 1)
scenario(4, 2, "forest", 10, 0, 2, 1)
scenario(4, 1, "hills", 10, 2, 2, 1)
scenario(6, 2, "plains", 10, 0, 2, 1)
scenario(3, 1, "plains", 10, 0, 2, 1)
