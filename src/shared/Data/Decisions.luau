--[[
	Decisions: one-off actions paid with political capital, with a cooldown.
	The effect functions live in Sim/Politics (keyed by id).
]]

local Decisions = {}

Decisions.list = {
	{ id = "war_bonds", name = "War Bonds Drive", cost = 50, cooldown = 120,
		desc = "+6% war resolve, -2% stability." },
	{ id = "propaganda", name = "Unity Campaign", cost = 50, cooldown = 120,
		desc = "+6% stability." },
	{ id = "army_drills", name = "Grand Manoeuvres", cost = 40, cooldown = 90,
		desc = "+40 army experience." },
	{ id = "prospecting", name = "Prospecting Expedition", cost = 75, cooldown = 365,
		desc = "Discover +4 steel in your richest mining state." },
	{ id = "emergency_conversion", name = "Emergency Factory Conversion", cost = 100, cooldown = 180,
		requires = { atWar = true }, desc = "Convert 2 civilian factories into military factories." },
	{ id = "national_census", name = "National Census", cost = 60, cooldown = 365,
		desc = "+5% population in your core states." },
}

Decisions.byId = {}
for i, d in Decisions.list do
	d.order = i
	Decisions.byId[d.id] = d
end

return Decisions
