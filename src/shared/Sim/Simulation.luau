--[[
	Simulation: advances the world one hour at a time.

	Hourly: movement, battles, organisation, army orders.
	Daily:  supply, economy, research, politics, recruitment, air, diplomacy, AI.
]]

local Config = require(script.Parent.Parent.Config)
local World = require(script.Parent.World)
local Military = require(script.Parent.Military)
local Movement = require(script.Parent.Movement)
local Combat = require(script.Parent.Combat)
local Orders = require(script.Parent.Orders)
local Supply = require(script.Parent.Supply)
local Economy = require(script.Parent.Economy)
local Research = require(script.Parent.Research)
local Politics = require(script.Parent.Politics)
local Diplomacy = require(script.Parent.Diplomacy)
local Air = require(script.Parent.Air)
local AI = require(script.Parent.AI)
local Events = require(script.Parent.Events)

local Simulation = {}

function Simulation.newWorld(seed: number?)
	return World.new(seed)
end

local function victoryCheck(world)
	if world.gameOver then
		return
	end
	-- score every alliance bloc (faction, or nation without one) by victory points held
	local scores, total = {}, 0
	for _, p in world.map.provinces do
		local w = p.vp + 0.2
		total += w
		local n = world.nations[p.owner]
		local key = if n and n.faction then "F" .. n.faction else p.owner
		scores[key] = (scores[key] or 0) + w
	end
	local bestKey, best = nil, 0
	for k, s in scores do
		if s > best then
			bestKey, best = k, s
		end
	end
	-- victory points the leading bloc took from nations outside it
	local conquered = 0
	if best / total >= Config.VICTORY_VP_SHARE then
		for _, p in world.map.provinces do
			local n = world.nations[p.owner]
			local key = if n and n.faction then "F" .. n.faction else p.owner
			if key == bestKey then
				local first = world.nations[p.initialOwner]
				local firstKey = if first and first.faction then "F" .. first.faction else p.initialOwner
				if firstKey ~= bestKey then
					conquered += p.vp + 0.2
				end
			end
		end
	end
	local reason = nil
	if best / total >= Config.VICTORY_VP_SHARE and conquered / total >= Config.VICTORY_CONQUEST_SHARE then
		reason = "domination"
	elseif world.day >= Config.END_DAY then
		reason = "time"
	end
	if not reason then
		return
	end
	local winnerName
	if string.sub(bestKey, 1, 1) == "F" then
		local f = world.factions[tonumber(string.sub(bestKey, 2))]
		winnerName = f and f.name or "An alliance"
	else
		winnerName = world.nations[bestKey].name
	end
	local ranking = {}
	for tag, n in world.nations do
		local vp = 0
		for _, p in world.map.provinces do
			if p.owner == tag then
				vp += p.vp
			end
		end
		table.insert(ranking, { tag = tag, name = n.name, vp = vp, eliminated = n.eliminated })
	end
	table.sort(ranking, function(a, b)
		return a.vp > b.vp
	end)
	world.gameOver = {
		reason = reason,
		winner = winnerName,
		share = best / total,
		ranking = ranking,
		day = world.day,
	}
	Events.push(world, nil, "peace", "The campaign is over",
		string.format("%s prevails, holding %d%% of Varnholt's victory points.", winnerName, math.floor(best / total * 100)))
end

function Simulation.stepDay(world)
	Supply.daily(world)
	Economy.dailyWorld(world)
	for _, tag in world.nationOrder do
		local nation = world.nations[tag]
		if not nation.eliminated then
			Research.daily(world, nation)
			Politics.daily(world, nation)
			Military.daily(world, nation)
		end
	end
	Air.daily(world)
	Diplomacy.daily(world)
	AI.daily(world)
	victoryCheck(world)
end

function Simulation.stepHour(world)
	if world.gameOver then
		return
	end
	Military.index(world)
	Movement.hourly(world)
	Combat.hourly(world)
	Military.hourly(world)
	Orders.tick(world)
	world.hour += 1
	if world.hour >= 24 then
		world.hour = 0
		world.day += 1
		Simulation.stepDay(world)
	end
end

function Simulation.advanceHours(world, hours: number)
	for _ = 1, hours do
		Simulation.stepHour(world)
		if world.gameOver then
			break
		end
	end
end

function Simulation.advanceDays(world, days: number)
	Simulation.advanceHours(world, days * 24)
end

return Simulation
