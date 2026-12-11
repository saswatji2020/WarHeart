--[[
	Technology tree. Researching a technology before its year costs extra time;
	researching it later goes faster (see Sim/Research).

	modifiers: national modifiers granted when the technology completes.
	Equipment, battalions and buildings name the technology that unlocks them.
]]

local Technologies = {}

Technologies.CATEGORIES = {
	{ id = "infantry", name = "Infantry" },
	{ id = "support", name = "Support" },
	{ id = "artillery", name = "Artillery" },
	{ id = "armor", name = "Armour" },
	{ id = "air", name = "Air" },
	{ id = "industry", name = "Industry" },
	{ id = "engineering", name = "Engineering" },
}

local list = {
	-- Infantry
	{ id = "inf_gear_2", name = "Improved Rifles", category = "infantry", year = 933, cost = 100,
		desc = "Unlocks Improved Rifles (+20% infantry attack)." },
	{ id = "inf_gear_3", name = "Automatic Rifles", category = "infantry", year = 938, cost = 130,
		prereqs = { "inf_gear_2" }, desc = "Unlocks Automatic Rifles (+40% infantry attack)." },
	{ id = "mountain_training", name = "Mountain Training", category = "infantry", year = 933, cost = 90,
		desc = "Unlocks Mountaineer battalions." },
	{ id = "motorized", name = "Motorized Transport", category = "infantry", year = 932, cost = 100,
		desc = "Unlocks Trucks and Motorized battalions." },
	{ id = "mechanized", name = "Armoured Carriers", category = "infantry", year = 938, cost = 140,
		prereqs = { "motorized" }, desc = "Unlocks Mechanized battalions." },
	{ id = "night_fighting", name = "Night Operations", category = "infantry", year = 935, cost = 110,
		modifiers = { army_attack = 0.05 } },
	{ id = "infiltration", name = "Infiltration Tactics", category = "infantry", year = 937, cost = 120,
		prereqs = { "night_fighting" }, modifiers = { army_breakthrough = 0.1 } },

	-- Support
	{ id = "recon", name = "Reconnaissance", category = "support", year = 932, cost = 80,
		desc = "Unlocks Recon companies." },
	{ id = "field_hospital", name = "Field Hospitals", category = "support", year = 934, cost = 90,
		desc = "Unlocks Field Hospitals (fewer casualties)." },
	{ id = "logistics_company", name = "Logistics Companies", category = "support", year = 934, cost = 90,
		prereqs = { "motorized" }, desc = "Unlocks Logistics companies (less supply use)." },
	{ id = "signal_company", name = "Signal Companies", category = "support", year = 935, cost = 90,
		desc = "Unlocks Signal companies (faster organisation recovery)." },
	{ id = "combat_engineering", name = "Combat Engineering", category = "support", year = 936, cost = 100,
		modifiers = { entrench_max = 2, army_defense = 0.03 } },

	-- Artillery
	{ id = "artillery_2", name = "Howitzers", category = "artillery", year = 934, cost = 110,
		desc = "Unlocks Howitzers (+30% artillery attack)." },
	{ id = "antitank_1", name = "Anti-Tank Guns", category = "artillery", year = 933, cost = 90,
		desc = "Unlocks Anti-Tank guns and battalions." },
	{ id = "antitank_2", name = "Heavy Anti-Tank Guns", category = "artillery", year = 938, cost = 120,
		prereqs = { "antitank_1" } },
	{ id = "antiair_1", name = "Anti-Air Guns", category = "artillery", year = 933, cost = 90,
		desc = "Unlocks Anti-Air guns and Support Anti-Air." },
	{ id = "fire_control", name = "Fire Control", category = "artillery", year = 936, cost = 110,
		prereqs = { "artillery_2" }, modifiers = { soft_attack = 0.1 } },

	-- Armour
	{ id = "light_tank_1", name = "Light Tanks", category = "armor", year = 931, cost = 100,
		desc = "Unlocks Light Tanks and Light Armour battalions." },
	{ id = "light_tank_2", name = "Improved Light Tanks", category = "armor", year = 934, cost = 110,
		prereqs = { "light_tank_1" } },
	{ id = "medium_tank_1", name = "Medium Tanks", category = "armor", year = 936, cost = 130,
		prereqs = { "light_tank_1" }, desc = "Unlocks Medium Tanks and Medium Armour battalions." },
	{ id = "medium_tank_2", name = "Improved Medium Tanks", category = "armor", year = 939, cost = 140,
		prereqs = { "medium_tank_1" } },
	{ id = "heavy_tank_1", name = "Heavy Tanks", category = "armor", year = 938, cost = 140,
		prereqs = { "medium_tank_1" }, desc = "Unlocks Heavy Tanks and Heavy Armour battalions." },

	-- Air
	{ id = "fighter_1", name = "Monoplane Fighters", category = "air", year = 932, cost = 100,
		desc = "Unlocks Fighter I." },
	{ id = "fighter_2", name = "Improved Fighters", category = "air", year = 936, cost = 120,
		prereqs = { "fighter_1" } },
	{ id = "fighter_3", name = "Advanced Fighters", category = "air", year = 940, cost = 140,
		prereqs = { "fighter_2" } },
	{ id = "cas_1", name = "Ground Attack Aircraft", category = "air", year = 934, cost = 110,
		prereqs = { "fighter_1" }, desc = "Unlocks Ground Attack I." },
	{ id = "cas_2", name = "Improved Ground Attack", category = "air", year = 938, cost = 130,
		prereqs = { "cas_1" } },
	{ id = "air_tactics", name = "Air Combat Tactics", category = "air", year = 935, cost = 100,
		modifiers = { air_attack = 0.1 } },

	-- Industry
	{ id = "construction_1", name = "Construction Methods", category = "industry", year = 931, cost = 90,
		modifiers = { construction_speed = 0.1 } },
	{ id = "construction_2", name = "Prefabrication", category = "industry", year = 934, cost = 110,
		prereqs = { "construction_1" }, modifiers = { construction_speed = 0.1 } },
	{ id = "construction_3", name = "Industrial Construction", category = "industry", year = 937, cost = 130,
		prereqs = { "construction_2" }, modifiers = { construction_speed = 0.1 } },
	{ id = "assembly_lines", name = "Assembly Lines", category = "industry", year = 932, cost = 110,
		modifiers = { efficiency_cap = 0.1 } },
	{ id = "mass_production", name = "Mass Production", category = "industry", year = 935, cost = 130,
		prereqs = { "assembly_lines" }, modifiers = { efficiency_cap = 0.1, efficiency_growth = 0.1 } },
	{ id = "flexible_lines", name = "Flexible Lines", category = "industry", year = 938, cost = 150,
		prereqs = { "mass_production" }, modifiers = { efficiency_cap = 0.1, production_output = 0.05 } },
	{ id = "zoning_1", name = "Industrial Zoning", category = "industry", year = 933, cost = 120,
		modifiers = { building_slots = 1 } },
	{ id = "zoning_2", name = "Urban Planning", category = "industry", year = 937, cost = 140,
		prereqs = { "zoning_1" }, modifiers = { building_slots = 1 } },
	{ id = "excavation_1", name = "Excavation Methods", category = "industry", year = 932, cost = 100,
		modifiers = { resource_output = 0.1 } },
	{ id = "excavation_2", name = "Deep Excavation", category = "industry", year = 936, cost = 120,
		prereqs = { "excavation_1" }, modifiers = { resource_output = 0.15 } },
	{ id = "synthetics", name = "Synthetic Refining", category = "industry", year = 935, cost = 130,
		desc = "Unlocks Synthetic Refineries (produce oil and rubber)." },

	-- Engineering
	{ id = "radio", name = "Field Radio", category = "engineering", year = 932, cost = 90,
		modifiers = { org_recovery = 0.1, reinforce_rate = 0.1 } },
	{ id = "computing", name = "Calculating Machines", category = "engineering", year = 934, cost = 120,
		modifiers = { research_speed = 0.05 } },
	{ id = "computing_2", name = "Electronic Computing", category = "engineering", year = 938, cost = 150,
		prereqs = { "computing" }, modifiers = { research_speed = 0.05 } },
	{ id = "radar", name = "Radar", category = "engineering", year = 935, cost = 110,
		prereqs = { "radio" }, modifiers = { air_defense = 0.15 } },
	{ id = "encryption", name = "Encryption", category = "engineering", year = 936, cost = 120,
		prereqs = { "radio" }, modifiers = { army_org = 0.05 } },
}

Technologies.list = list
Technologies.byId = {}
for i, t in list do
	t.order = i
	t.prereqs = t.prereqs or {}
	Technologies.byId[t.id] = t
end

return Technologies
