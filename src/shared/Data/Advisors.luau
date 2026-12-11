--[[
	Advisors hired with political capital. Political advisors share
	Config.MAX_POLITICAL_ADVISORS slots, high-command advisors share
	Config.MAX_MILITARY_ADVISORS slots.
]]

local Advisors = {}

Advisors.list = {
	-- Political
	{ id = "industrialist", name = "Industrial Magnate", slot = "political",
		modifiers = { construction_speed = 0.1 }, desc = "+10% construction speed." },
	{ id = "arms_minister", name = "Minister of Armaments", slot = "political",
		modifiers = { production_output = 0.08 }, desc = "+8% factory output." },
	{ id = "academic", name = "Academy Patron", slot = "political",
		modifiers = { research_speed = 0.07 }, desc = "+7% research speed." },
	{ id = "propagandist", name = "Voice of the Nation", slot = "political",
		modifiers = { war_support = 0.1 }, desc = "+10% war resolve." },
	{ id = "unifier", name = "Grand Unifier", slot = "political",
		modifiers = { stability = 0.1 }, desc = "+10% stability." },
	{ id = "strategist", name = "Party Strategist", slot = "political",
		modifiers = { pc_gain = 0.4 }, desc = "+0.4 political capital per day." },
	{ id = "envoy", name = "Silver-Tongued Envoy", slot = "political",
		modifiers = { justify_cost = -0.4, justify_time = -0.3 }, desc = "-40% war goal cost, -30% justification time." },
	{ id = "quartermaster", name = "Master of Supply", slot = "political",
		modifiers = { efficiency_cap = 0.05, efficiency_growth = 0.15 }, desc = "+5% efficiency cap, +15% efficiency growth." },

	-- High command
	{ id = "chief_offense", name = "Chief of Assault", slot = "military",
		modifiers = { army_attack = 0.06 }, desc = "+6% division attack." },
	{ id = "chief_defense", name = "Chief of Defence", slot = "military",
		modifiers = { army_defense = 0.06 }, desc = "+6% division defence." },
	{ id = "chief_staff", name = "Chief of Staff", slot = "military",
		modifiers = { army_org = 0.08 }, desc = "+8% division organisation." },
	{ id = "chief_air", name = "Chief of the Air", slot = "military",
		modifiers = { air_attack = 0.1 }, desc = "+10% air attack." },
	{ id = "drillmaster", name = "Drillmaster", slot = "military",
		modifiers = { army_xp_gain = 0.25, training_time = -0.1 }, desc = "+25% army experience, -10% training time." },
	{ id = "logistician", name = "Logistics Expert", slot = "military",
		modifiers = { supply_use = -0.1, reinforce_rate = 0.15 }, desc = "-10% supply use, +15% reinforcement." },
}

Advisors.byId = {}
for i, a in Advisors.list do
	a.order = i
	Advisors.byId[a.id] = a
end

return Advisors
