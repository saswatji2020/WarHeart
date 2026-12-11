--[[
	National laws. Changing a law costs political capital (Config.LAW_CHANGE_COST)
	and must meet the law's requirements.

	requires: { tension = min world tension (0-100), warSupport = 0-1, atWar = bool }
	          Laws with atWarOr = true are also allowed while at war regardless of tension.
]]

local Laws = {}

Laws.CATEGORIES = {
	{ id = "conscription", name = "Conscription" },
	{ id = "economy", name = "Economy" },
	{ id = "trade", name = "Trade" },
}

Laws.byCategory = {
	conscription = {
		{ id = "volunteer", name = "Volunteer Army", recruitable = 0.015,
			desc = "1.5% of the population can be recruited." },
		{ id = "limited", name = "Limited Conscription", recruitable = 0.025,
			desc = "2.5% of the population can be recruited." },
		{ id = "extensive", name = "Extensive Conscription", recruitable = 0.05,
			requires = { warSupport = 0.4 },
			modifiers = { production_output = -0.03 },
			desc = "5% recruitable. -3% factory output." },
		{ id = "mandatory", name = "Mandatory Service", recruitable = 0.08,
			requires = { warSupport = 0.6 },
			modifiers = { production_output = -0.08, construction_speed = -0.08 },
			desc = "8% recruitable. -8% factory output and construction." },
		{ id = "total", name = "Total Conscription", recruitable = 0.12,
			requires = { warSupport = 0.75, atWar = true },
			modifiers = { production_output = -0.15, construction_speed = -0.15, training_time = -0.2 },
			desc = "12% recruitable. -15% output and construction, -20% training time." },
	},
	economy = {
		{ id = "civilian", name = "Civilian Economy", consumer = 0.35,
			modifiers = { mil_construction = -0.3 },
			desc = "35% of factories make consumer goods. -30% military factory construction." },
		{ id = "early_mobilization", name = "Early Mobilization", consumer = 0.28,
			requires = { tension = 10 },
			modifiers = { mil_construction = -0.1 },
			desc = "28% consumer goods. -10% military factory construction." },
		{ id = "partial_mobilization", name = "Partial Mobilization", consumer = 0.2,
			requires = { tension = 25, atWarOr = true },
			modifiers = { mil_construction = 0.1 },
			desc = "20% consumer goods. +10% military factory construction." },
		{ id = "war_economy", name = "War Economy", consumer = 0.12,
			requires = { tension = 50, warSupport = 0.5, atWarOr = true },
			modifiers = { mil_construction = 0.2, production_output = 0.05 },
			desc = "12% consumer goods. +20% military construction, +5% factory output." },
		{ id = "total_war", name = "Total War", consumer = 0.06,
			requires = { atWar = true, warSupport = 0.75 },
			modifiers = { mil_construction = 0.3, production_output = 0.1, recruitable_pop = -0.005 },
			desc = "6% consumer goods. +30% military construction, +10% factory output." },
	},
	trade = {
		{ id = "closed", name = "Closed Economy", export = 0.0,
			modifiers = { construction_speed = -0.1, research_speed = -0.05 },
			desc = "No exports. -10% construction, -5% research speed." },
		{ id = "limited_exports", name = "Limited Exports", export = 0.25,
			modifiers = { construction_speed = 0.0 },
			desc = "25% of resources go to the market." },
		{ id = "export_focus", name = "Export Focus", export = 0.5,
			modifiers = { construction_speed = 0.1, research_speed = 0.05 },
			desc = "50% exported. +10% construction, +5% research speed." },
		{ id = "free_trade", name = "Free Trade", export = 0.8,
			modifiers = { construction_speed = 0.15, research_speed = 0.1, production_output = 0.05 },
			desc = "80% exported. +15% construction, +10% research, +5% factory output." },
	},
}

Laws.byId = {}
for category, arr in Laws.byCategory do
	for i, law in arr do
		law.category = category
		law.order = i
		Laws.byId[law.id] = law
	end
end

return Laws
