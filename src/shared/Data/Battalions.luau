--[[
	Battalion (line) and company (support) types used in division templates.

	Stats are for one battalion with its full equipment at tier-1 quality.
	"primary" names the equipment archetype whose tier/fill scales attack stats.
]]

local Battalions = {}

local list = {
	-- Line battalions ---------------------------------------------------------
	{
		id = "infantry", name = "Infantry", short = "INF", kind = "line",
		primary = "infantry", needs = { infantry = 100 },
		manpower = 1000, training = 45, width = 2,
		hp = 25, org = 60, soft = 6, hard = 1, defense = 22, breakthrough = 3,
		armor = 0, piercing = 4, hardness = 0, speed = 4, supply = 0.06,
	},
	{
		id = "mountaineers", name = "Mountaineers", short = "MTN", kind = "line",
		primary = "infantry", needs = { infantry = 120, support = 10 },
		manpower = 1000, training = 60, width = 2,
		hp = 20, org = 70, soft = 6, hard = 1, defense = 24, breakthrough = 4,
		armor = 0, piercing = 4, hardness = 0, speed = 4, supply = 0.07,
		terrainBonus = { hills = 0.2, mountains = 0.3 },
		unlock = "mountain_training",
	},
	{
		id = "motorized", name = "Motorized", short = "MOT", kind = "line",
		primary = "infantry", needs = { infantry = 100, truck = 35 },
		manpower = 1200, training = 50, width = 2,
		hp = 25, org = 60, soft = 6, hard = 1, defense = 20, breakthrough = 3,
		armor = 0, piercing = 4, hardness = 0.1, speed = 12, supply = 0.1,
		unlock = "motorized",
	},
	{
		id = "mechanized", name = "Mechanized", short = "MEC", kind = "line",
		primary = "apc", needs = { infantry = 100, apc = 40 },
		manpower = 1000, training = 60, width = 2,
		hp = 30, org = 60, soft = 8, hard = 4, defense = 30, breakthrough = 8,
		armor = 18, piercing = 22, hardness = 0.6, speed = 10, supply = 0.14,
		unlock = "mechanized",
	},
	{
		id = "artillery", name = "Artillery", short = "ART", kind = "line",
		primary = "artillery", needs = { artillery = 12 },
		manpower = 500, training = 45, width = 3,
		hp = 0.6, org = 0, soft = 25, hard = 2, defense = 10, breakthrough = 6,
		armor = 0, piercing = 5, hardness = 0, speed = 4, supply = 0.1,
	},
	{
		id = "antitank", name = "Anti-Tank", short = "AT", kind = "line",
		primary = "antitank", needs = { antitank = 12 },
		manpower = 500, training = 45, width = 1,
		hp = 0.6, org = 0, soft = 4, hard = 20, defense = 4, breakthrough = 1,
		armor = 0, piercing = 70, hardness = 0, speed = 4, supply = 0.06,
		unlock = "antitank_1",
	},
	{
		id = "light_armor", name = "Light Armour", short = "LARM", kind = "line",
		primary = "light_tank", needs = { light_tank = 60 },
		manpower = 500, training = 60, width = 2,
		hp = 2, org = 10, soft = 14, hard = 8, defense = 4, breakthrough = 30,
		armor = 10, piercing = 25, hardness = 0.8, speed = 10, supply = 0.2,
		unlock = "light_tank_1",
	},
	{
		id = "medium_armor", name = "Medium Armour", short = "MARM", kind = "line",
		primary = "medium_tank", needs = { medium_tank = 50 },
		manpower = 500, training = 60, width = 2,
		hp = 2, org = 10, soft = 22, hard = 18, defense = 5, breakthrough = 45,
		armor = 45, piercing = 60, hardness = 0.9, speed = 8, supply = 0.3,
		unlock = "medium_tank_1",
	},
	{
		id = "heavy_armor", name = "Heavy Armour", short = "HARM", kind = "line",
		primary = "heavy_tank", needs = { heavy_tank = 40 },
		manpower = 500, training = 70, width = 3,
		hp = 3, org = 10, soft = 24, hard = 30, defense = 8, breakthrough = 50,
		armor = 85, piercing = 90, hardness = 0.95, speed = 6, supply = 0.4,
		unlock = "heavy_tank_1",
	},

	-- Support companies -------------------------------------------------------
	{
		id = "engineers", name = "Engineers", short = "ENG", kind = "support",
		primary = "support", needs = { support = 10 },
		manpower = 300, training = 30, width = 0,
		hp = 2, org = 20, soft = 2, hard = 0, defense = 6, breakthrough = 2,
		armor = 0, piercing = 2, hardness = 0, speed = 4, supply = 0.02,
		special = { entrenchRate = 0.5, fortIgnore = 0.25 },
	},
	{
		id = "recon", name = "Recon", short = "REC", kind = "support",
		primary = "support", needs = { support = 10 },
		manpower = 200, training = 30, width = 0,
		hp = 2, org = 20, soft = 2, hard = 0, defense = 2, breakthrough = 2,
		armor = 0, piercing = 2, hardness = 0, speed = 4, supply = 0.02,
		special = { attack = 0.05 },
		unlock = "recon",
	},
	{
		id = "support_artillery", name = "Support Artillery", short = "SART", kind = "support",
		primary = "artillery", needs = { artillery = 12 },
		manpower = 300, training = 30, width = 0,
		hp = 0.2, org = 0, soft = 14, hard = 1, defense = 6, breakthrough = 3,
		armor = 0, piercing = 5, hardness = 0, speed = 4, supply = 0.05,
	},
	{
		id = "support_aa", name = "Support Anti-Air", short = "SAA", kind = "support",
		primary = "antiair", needs = { antiair = 20 },
		manpower = 300, training = 30, width = 0,
		hp = 0.2, org = 0, soft = 3, hard = 4, defense = 6, breakthrough = 1,
		armor = 0, piercing = 30, hardness = 0, speed = 4, supply = 0.03,
		special = { airDefense = 1 },
		unlock = "antiair_1",
	},
	{
		id = "field_hospital", name = "Field Hospital", short = "HOS", kind = "support",
		primary = "support", needs = { support = 20 },
		manpower = 300, training = 30, width = 0,
		hp = 1, org = 10, soft = 0, hard = 0, defense = 0, breakthrough = 0,
		armor = 0, piercing = 0, hardness = 0, speed = 4, supply = 0.02,
		special = { casualties = -0.3 },
		unlock = "field_hospital",
	},
	{
		id = "logistics_company", name = "Logistics Company", short = "LOG", kind = "support",
		primary = "support", needs = { support = 10, truck = 5 },
		manpower = 300, training = 30, width = 0,
		hp = 1, org = 10, soft = 0, hard = 0, defense = 0, breakthrough = 0,
		armor = 0, piercing = 0, hardness = 0, speed = 4, supply = 0.0,
		special = { supplyUse = -0.2 },
		unlock = "logistics_company",
	},
	{
		id = "signal_company", name = "Signal Company", short = "SIG", kind = "support",
		primary = "support", needs = { support = 15 },
		manpower = 200, training = 30, width = 0,
		hp = 1, org = 20, soft = 0, hard = 0, defense = 0, breakthrough = 0,
		armor = 0, piercing = 0, hardness = 0, speed = 4, supply = 0.01,
		special = { orgRecovery = 0.3 },
		unlock = "signal_company",
	},
}

Battalions.list = list
Battalions.byId = {}
for i, b in list do
	b.order = i
	Battalions.byId[b.id] = b
end

return Battalions
