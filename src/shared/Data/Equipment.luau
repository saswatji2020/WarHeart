--[[
	Equipment produced by military factories.

	archetype: battalions request equipment by archetype; any tier fills the need,
	           better tiers improve the battalion (mult, armor, piercing).
	cost:      industrial capacity per unit.
	resources: resources consumed per assigned factory per day while producing.
	unlock:    technology id that unlocks the design (nil = available from start).
]]

local Equipment = {}

local list = {
	-- Small arms ------------------------------------------------------------
	{ id = "inf_1", archetype = "infantry", name = "Service Rifles", tier = 1, cost = 0.5,
		resources = { steel = 0.4 }, mult = 1.0, piercing = 4 },
	{ id = "inf_2", archetype = "infantry", name = "Improved Rifles", tier = 2, cost = 0.6,
		resources = { steel = 0.5 }, mult = 1.2, piercing = 6, unlock = "inf_gear_2" },
	{ id = "inf_3", archetype = "infantry", name = "Automatic Rifles", tier = 3, cost = 0.7,
		resources = { steel = 0.6 }, mult = 1.4, piercing = 9, unlock = "inf_gear_3" },

	{ id = "sup_1", archetype = "support", name = "Support Equipment", tier = 1, cost = 4,
		resources = { steel = 0.3 }, mult = 1.0 },

	-- Guns --------------------------------------------------------------------
	{ id = "art_1", archetype = "artillery", name = "Field Guns", tier = 1, cost = 3.5,
		resources = { steel = 0.8 }, mult = 1.0, piercing = 5 },
	{ id = "art_2", archetype = "artillery", name = "Howitzers", tier = 2, cost = 4.2,
		resources = { steel = 1.0 }, mult = 1.3, piercing = 6, unlock = "artillery_2" },
	{ id = "at_1", archetype = "antitank", name = "Anti-Tank Guns", tier = 1, cost = 4,
		resources = { steel = 0.8 }, mult = 1.0, piercing = 70, unlock = "antitank_1" },
	{ id = "at_2", archetype = "antitank", name = "Heavy Anti-Tank Guns", tier = 2, cost = 5,
		resources = { steel = 1.0 }, mult = 1.3, piercing = 105, unlock = "antitank_2" },
	{ id = "aa_1", archetype = "antiair", name = "Anti-Air Guns", tier = 1, cost = 4,
		resources = { steel = 0.6 }, mult = 1.0, piercing = 30, unlock = "antiair_1" },

	-- Vehicles ------------------------------------------------------------------
	{ id = "truck_1", archetype = "truck", name = "Trucks", tier = 1, cost = 2.5,
		resources = { steel = 0.3, oil = 0.3, rubber = 0.3 }, mult = 1.0, unlock = "motorized" },
	{ id = "apc_1", archetype = "apc", name = "Armoured Carriers", tier = 1, cost = 6,
		resources = { steel = 0.8, oil = 0.4, rubber = 0.3 }, mult = 1.0, armor = 18, piercing = 22,
		unlock = "mechanized" },
	{ id = "lt_1", archetype = "light_tank", name = "Light Tank I", tier = 1, cost = 8,
		resources = { steel = 1.0, oil = 0.4 }, mult = 1.0, armor = 10, piercing = 25, unlock = "light_tank_1" },
	{ id = "lt_2", archetype = "light_tank", name = "Light Tank II", tier = 2, cost = 9,
		resources = { steel = 1.2, oil = 0.4 }, mult = 1.25, armor = 16, piercing = 35, unlock = "light_tank_2" },
	{ id = "mt_1", archetype = "medium_tank", name = "Medium Tank I", tier = 1, cost = 12,
		resources = { steel = 1.5, oil = 0.5 }, mult = 1.0, armor = 45, piercing = 60, unlock = "medium_tank_1" },
	{ id = "mt_2", archetype = "medium_tank", name = "Medium Tank II", tier = 2, cost = 14,
		resources = { steel = 1.8, oil = 0.6 }, mult = 1.25, armor = 60, piercing = 85, unlock = "medium_tank_2" },
	{ id = "ht_1", archetype = "heavy_tank", name = "Heavy Tank", tier = 1, cost = 20,
		resources = { steel = 2.2, oil = 0.6 }, mult = 1.0, armor = 85, piercing = 90, unlock = "heavy_tank_1" },

	-- Aircraft ------------------------------------------------------------------
	{ id = "ftr_1", archetype = "fighter", name = "Fighter I", tier = 1, cost = 22, air = true,
		resources = { steel = 0.5, oil = 0.4, rubber = 0.4 },
		airAttack = 12, airDefense = 10, agility = 40, groundAttack = 1, unlock = "fighter_1" },
	{ id = "ftr_2", archetype = "fighter", name = "Fighter II", tier = 2, cost = 25, air = true,
		resources = { steel = 0.5, oil = 0.5, rubber = 0.4 },
		airAttack = 18, airDefense = 13, agility = 48, groundAttack = 1, unlock = "fighter_2" },
	{ id = "ftr_3", archetype = "fighter", name = "Fighter III", tier = 3, cost = 28, air = true,
		resources = { steel = 0.6, oil = 0.6, rubber = 0.4 },
		airAttack = 25, airDefense = 16, agility = 55, groundAttack = 2, unlock = "fighter_3" },
	{ id = "cas_1", archetype = "cas", name = "Ground Attack I", tier = 1, cost = 24, air = true,
		resources = { steel = 0.6, oil = 0.4, rubber = 0.4 },
		airAttack = 3, airDefense = 12, agility = 25, groundAttack = 14, unlock = "cas_1" },
	{ id = "cas_2", archetype = "cas", name = "Ground Attack II", tier = 2, cost = 27, air = true,
		resources = { steel = 0.7, oil = 0.5, rubber = 0.4 },
		airAttack = 4, airDefense = 15, agility = 30, groundAttack = 20, unlock = "cas_2" },
}

Equipment.list = list
Equipment.byId = {}
Equipment.byArchetype = {}
for i, e in list do
	e.order = i
	Equipment.byId[e.id] = e
	Equipment.byArchetype[e.archetype] = Equipment.byArchetype[e.archetype] or {}
	table.insert(Equipment.byArchetype[e.archetype], e)
end
for _, arr in Equipment.byArchetype do
	table.sort(arr, function(a, b)
		return a.tier > b.tier -- best first
	end)
end

Equipment.ARCHETYPE_NAMES = {
	infantry = "Infantry Equipment",
	support = "Support Equipment",
	artillery = "Artillery",
	antitank = "Anti-Tank",
	antiair = "Anti-Air",
	truck = "Trucks",
	apc = "Armoured Carriers",
	light_tank = "Light Tanks",
	medium_tank = "Medium Tanks",
	heavy_tank = "Heavy Tanks",
	fighter = "Fighters",
	cas = "Ground Attack Aircraft",
}

Equipment.RESOURCES = { "steel", "oil", "rubber" }
Equipment.RESOURCE_NAMES = { steel = "Steel", oil = "Oil", rubber = "Rubber" }

return Equipment
