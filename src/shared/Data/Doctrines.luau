--[[
	Land doctrines, bought with army experience. A nation follows one school;
	switching school forfeits the tiers already bought.
]]

local Doctrines = {}

Doctrines.schools = {
	{
		id = "iron_wall", name = "Iron Wall",
		desc = "Fortified, patient defence. Hold the line and bleed the attacker.",
		tiers = {
			{ name = "Prepared Positions", cost = 60, modifiers = { army_defense = 0.08 } },
			{ name = "Defence in Depth", cost = 100, modifiers = { entrench_max = 3, fort_bonus = 0.25 } },
			{ name = "Stubborn Resolve", cost = 140, modifiers = { army_org = 0.1 } },
			{ name = "Unbreakable Line", cost = 200, modifiers = { army_defense = 0.1, org_recovery = 0.15 } },
		},
	},
	{
		id = "thunder_barrage", name = "Thunder Barrage",
		desc = "Overwhelming firepower. Artillery decides battles.",
		tiers = {
			{ name = "Massed Batteries", cost = 60, modifiers = { soft_attack = 0.08 } },
			{ name = "Rolling Barrage", cost = 100, modifiers = { army_breakthrough = 0.1 } },
			{ name = "Counter-Battery Fire", cost = 140, modifiers = { soft_attack = 0.07, hard_attack = 0.07 } },
			{ name = "Storm of Steel", cost = 200, modifiers = { army_attack = 0.08 } },
		},
	},
	{
		id = "lightning_drive", name = "Lightning Drive",
		desc = "Speed and shock. Break through, encircle, exploit.",
		tiers = {
			{ name = "Combined Arms", cost = 60, modifiers = { army_speed = 0.1 } },
			{ name = "Armoured Spearheads", cost = 100, modifiers = { armor_attack = 0.12 } },
			{ name = "Deep Exploitation", cost = 140, modifiers = { army_breakthrough = 0.12 } },
			{ name = "Rapid Regroup", cost = 200, modifiers = { org_recovery = 0.25, army_speed = 0.05 } },
		},
	},
	{
		id = "peoples_tide", name = "People's Tide",
		desc = "Numbers and endurance. Every citizen a soldier.",
		tiers = {
			{ name = "Mass Mobilization", cost = 60, modifiers = { recruitable_pop = 0.005 } },
			{ name = "Rapid Training", cost = 100, modifiers = { training_time = -0.2 } },
			{ name = "Human Wave", cost = 140, modifiers = { army_org = 0.08, reinforce_rate = 0.2 } },
			{ name = "Endless Reserves", cost = 200, modifiers = { recruitable_pop = 0.01, casualties = -0.15 } },
		},
	},
}

Doctrines.byId = {}
for i, s in Doctrines.schools do
	s.order = i
	Doctrines.byId[s.id] = s
end

return Doctrines
