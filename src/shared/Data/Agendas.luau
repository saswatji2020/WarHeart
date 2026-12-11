--[[
	National Agendas: a tree of long-term projects. One agenda runs at a time.

	prereqs:   all must be complete      prereqsAny: at least one must be complete
	exclusive: agendas that become unavailable once this one is taken
	requires:  { tension = n, targetAlive = tag }
	effects:   declarative effect list, applied by Sim/Politics.applyEffects
	x, y:      layout position in the agenda tree screen
	ai:        base desire for computer-controlled nations
]]

local Agendas = {}

local generic = {
	-- Industry -----------------------------------------------------------------
	{ id = "ind_effort", name = "Industrial Effort", x = 0, y = 0, ai = 10,
		effects = { { type = "factories", building = "civilian_factory", count = 1 },
			{ type = "modifier", key = "construction_speed", value = 0.05 } },
		desc = "+1 civilian factory, +5% construction speed." },
	{ id = "ind_public_works", name = "Public Works", x = 0, y = 1, ai = 9, prereqs = { "ind_effort" },
		effects = { { type = "factories", building = "civilian_factory", count = 2 },
			{ type = "infra", count = 2 } },
		desc = "+2 civilian factories, +1 infrastructure in two states." },
	{ id = "ind_academies", name = "Research Academies", x = 0, y = 2, ai = 9, prereqs = { "ind_public_works" },
		effects = { { type = "research_slot" } },
		desc = "+1 research slot." },
	{ id = "ind_arms", name = "Arms Industry", x = 1, y = 1, ai = 8, prereqs = { "ind_effort" },
		effects = { { type = "factories", building = "military_factory", count = 2 } },
		desc = "+2 military factories." },
	{ id = "ind_survey", name = "Resource Survey", x = 1, y = 2, ai = 6, prereqs = { "ind_arms" },
		effects = { { type = "resource", resource = "steel", amount = 6 },
			{ type = "resource", resource = "oil", amount = 3 } },
		desc = "+6 steel and +3 oil in your best states." },
	{ id = "ind_mastery", name = "Industrial Mastery", x = 0, y = 3, ai = 8,
		prereqs = { "ind_academies", "ind_survey" },
		effects = { { type = "research_slot" }, { type = "modifier", key = "efficiency_cap", value = 0.05 } },
		desc = "+1 research slot, +5% production efficiency cap." },

	-- Army -------------------------------------------------------------------------
	{ id = "army_reform", name = "Army Reform", x = 2, y = 0, ai = 7,
		effects = { { type = "army_xp", value = 25 }, { type = "modifier", key = "army_org", value = 0.03 } },
		desc = "+25 army experience, +3% organisation." },
	{ id = "army_academies", name = "Officer Academies", x = 2, y = 1, ai = 6, prereqs = { "army_reform" },
		effects = { { type = "army_xp", value = 25 }, { type = "modifier", key = "research_infantry", value = 0.2 } },
		desc = "+25 army experience, +20% infantry research speed." },
	{ id = "army_motor", name = "Motor Corps", x = 3, y = 2, ai = 5, prereqs = { "army_academies" },
		effects = { { type = "tech", id = "motorized" }, { type = "modifier", key = "research_armor", value = 0.2 } },
		desc = "Grants Motorized Transport, +20% armour research speed." },
	{ id = "army_forts", name = "Fortify the Frontier", x = 2, y = 2, ai = 5, prereqs = { "army_academies" },
		effects = { { type = "forts", level = 2 } },
		desc = "+2 fort levels in every border province." },
	{ id = "army_air", name = "Air Arm", x = 3, y = 1, ai = 5, prereqs = { "army_reform" },
		effects = { { type = "tech", id = "fighter_1" }, { type = "modifier", key = "research_air", value = 0.25 } },
		desc = "Grants Monoplane Fighters, +25% air research speed." },
	{ id = "army_victory", name = "Doctrine of Victory", x = 2, y = 3, ai = 6,
		prereqsAny = { "army_motor", "army_forts" },
		effects = { { type = "army_xp", value = 50 }, { type = "modifier", key = "army_attack", value = 0.05 } },
		desc = "+50 army experience, +5% division attack." },

	-- Politics ---------------------------------------------------------------------
	{ id = "pol_consolidate", name = "Consolidate Power", x = 4, y = 0, ai = 7,
		effects = { { type = "modifier", key = "pc_gain", value = 0.3 } },
		desc = "+0.3 political capital per day." },
	{ id = "pol_unity", name = "National Unity", x = 4, y = 1, ai = 5, prereqs = { "pol_consolidate" },
		effects = { { type = "modifier", key = "stability", value = 0.1 } },
		desc = "+10% stability." },
	{ id = "pol_rally", name = "Rally the People", x = 5, y = 1, ai = 5, prereqs = { "pol_consolidate" },
		effects = { { type = "modifier", key = "war_support", value = 0.1 } },
		desc = "+10% war resolve." },
	{ id = "pol_diplomacy", name = "Diplomatic Corps", x = 4, y = 2, ai = 3, prereqs = { "pol_unity" },
		effects = { { type = "modifier", key = "justify_cost", value = -0.25 },
			{ type = "modifier", key = "justify_time", value = -0.25 } },
		desc = "-25% war goal cost and time." },
	{ id = "pol_readiness", name = "Total Readiness", x = 5, y = 2, ai = 4, prereqs = { "pol_rally" },
		effects = { { type = "modifier", key = "recruitable_pop", value = 0.005 },
			{ type = "war_support", value = 0.05 } },
		desc = "+0.5% recruitable population, +5% war resolve." },
}

local national = {
	VAL = {
		{ id = "val_compact", name = "The Crown Compact", x = 6, y = 0, ai = 9,
			effects = { { type = "create_faction", name = "Crown Compact" }, { type = "invite", target = "KAL" } },
			desc = "Found the Crown Compact and invite Kaltheim." },
		{ id = "val_arsenal", name = "Royal Arsenal", x = 7, y = 0, ai = 8,
			effects = { { type = "factories", building = "military_factory", count = 3 } },
			desc = "+3 military factories." },
		{ id = "val_garrisons", name = "Eastern Garrisons", x = 6, y = 1, ai = 6, prereqs = { "val_compact" },
			effects = { { type = "forts", level = 2, facing = "IRN" } },
			desc = "+2 forts on the border with Ironmarch." },
		{ id = "val_highlands", days = 70, name = "Claim the Highlands", x = 7, y = 1, ai = 5, prereqs = { "val_arsenal" },
			requires = { targetAlive = "TER", tension = 25 },
			effects = { { type = "wargoal", target = "TER" }, { type = "tension", value = 3 } },
			desc = "Gain a war goal against Teravin." },
	},
	COR = {
		{ id = "cor_concord", name = "Concord of Republics", x = 6, y = 0, ai = 9,
			effects = { { type = "create_faction", name = "Concord" }, { type = "invite", target = "LUN" } },
			desc = "Found the Concord and invite Lunesse." },
		{ id = "cor_shield", name = "Shield of the Free", x = 6, y = 1, ai = 8, prereqs = { "cor_concord" },
			effects = { { type = "guarantee", target = "LUN" }, { type = "guarantee", target = "FEN" } },
			desc = "Guarantee the independence of Lunesse and Fennmoor." },
		{ id = "cor_arsenal", name = "Arsenal of Liberty", x = 7, y = 0, ai = 7,
			effects = { { type = "factories", building = "military_factory", count = 3 },
				{ type = "factories", building = "civilian_factory", count = 1 } },
			desc = "+3 military factories, +1 civilian factory." },
		{ id = "cor_rearm", name = "Rearmament Act", x = 7, y = 1, ai = 6, prereqs = { "cor_arsenal" },
			requires = { tension = 20 },
			effects = { { type = "modifier", key = "mil_construction", value = 0.15 },
				{ type = "war_support", value = 0.1 } },
			desc = "+15% military factory construction, +10% war resolve." },
	},
	IRN = {
		{ id = "irn_plan", name = "Five-Year Plan", x = 6, y = 0, ai = 10,
			effects = { { type = "factories", building = "civilian_factory", count = 2 },
				{ type = "factories", building = "military_factory", count = 2 } },
			desc = "+2 civilian and +2 military factories." },
		{ id = "irn_accord", name = "Workers' Accord", x = 7, y = 0, ai = 6,
			effects = { { type = "create_faction", name = "Workers' Accord" } },
			desc = "Found the Workers' Accord." },
		{ id = "irn_kaltheim", days = 70, name = "Liberate Kaltheim", x = 6, y = 1, ai = 8, prereqs = { "irn_plan" },
			requires = { targetAlive = "KAL" },
			effects = { { type = "wargoal", target = "KAL" }, { type = "tension", value = 4 } },
			desc = "Gain a war goal against Kaltheim." },
		{ id = "irn_highlands", days = 70, name = "March on the Highlands", x = 6, y = 2, ai = 6, prereqs = { "irn_kaltheim" },
			requires = { targetAlive = "TER" },
			effects = { { type = "wargoal", target = "TER" }, { type = "tension", value = 3 } },
			desc = "Gain a war goal against Teravin." },
	},
	DRA = {
		{ id = "dra_will", name = "Iron Will", x = 6, y = 0, ai = 10,
			effects = { { type = "war_support", value = 0.1 }, { type = "army_xp", value = 30 } },
			desc = "+10% war resolve, +30 army experience." },
		{ id = "dra_pact", name = "Dominion Pact", x = 7, y = 0, ai = 5,
			effects = { { type = "create_faction", name = "Dominion Pact" } },
			desc = "Found the Dominion Pact." },
		{ id = "dra_fens", days = 70, name = "Claim the Fens", x = 6, y = 1, ai = 9, prereqs = { "dra_will" },
			requires = { targetAlive = "FEN" },
			effects = { { type = "wargoal", target = "FEN" }, { type = "tension", value = 5 } },
			desc = "Gain a war goal against Fennmoor." },
		{ id = "dra_foundries", name = "War Foundries", x = 7, y = 1, ai = 8,
			effects = { { type = "factories", building = "military_factory", count = 3 } },
			desc = "+3 military factories." },
		{ id = "dra_south", days = 70, name = "Southern Ambition", x = 6, y = 2, ai = 7, prereqs = { "dra_fens" },
			requires = { targetAlive = "LUN" },
			effects = { { type = "wargoal", target = "LUN" }, { type = "tension", value = 5 } },
			desc = "Gain a war goal against Lunesse." },
	},
	LUN = {
		{ id = "lun_protection", name = "Seek Protection", x = 6, y = 0, ai = 9,
			effects = { { type = "opinion", target = "COR", value = 30 }, { type = "request_join", target = "COR" } },
			desc = "Ask to join Corvalis' alliance." },
		{ id = "lun_industry", name = "Coastal Industry", x = 6, y = 1, ai = 8,
			effects = { { type = "factories", building = "civilian_factory", count = 2 } },
			desc = "+2 civilian factories." },
	},
	TER = {
		{ id = "ter_fortress", name = "Mountain Fortress", x = 6, y = 0, ai = 9,
			effects = { { type = "forts", level = 2 } },
			desc = "+2 forts in every border province." },
		{ id = "ter_neutrality", name = "Armed Neutrality", x = 6, y = 1, ai = 7,
			effects = { { type = "war_support", value = 0.1 },
				{ type = "factories", building = "military_factory", count = 1 } },
			desc = "+10% war resolve, +1 military factory." },
	},
	FEN = {
		{ id = "fen_merchants", name = "Merchant Guilds", x = 6, y = 0, ai = 9,
			effects = { { type = "factories", building = "civilian_factory", count = 2 } },
			desc = "+2 civilian factories." },
		{ id = "fen_dykes", name = "Dyke Defences", x = 6, y = 1, ai = 8,
			effects = { { type = "forts", level = 2 } },
			desc = "+2 forts in every border province." },
	},
	KAL = {
		{ id = "kal_kinship", name = "Royal Kinship", x = 6, y = 0, ai = 9,
			effects = { { type = "opinion", target = "VAL", value = 30 }, { type = "request_join", target = "VAL" } },
			desc = "Ask to join Valdren's alliance." },
		{ id = "kal_mines", name = "Northern Mines", x = 6, y = 1, ai = 7,
			effects = { { type = "resource", resource = "steel", amount = 6 } },
			desc = "+6 steel." },
	},
}

Agendas.generic = generic
Agendas.national = national
Agendas.byId = {}

local function register(a, owner)
	a.prereqs = a.prereqs or {}
	a.owner = owner
	a.days = a.days or 50 -- keep in sync with Config.AGENDA_DEFAULT_DAYS
	Agendas.byId[a.id] = a
end

for _, a in generic do
	register(a, nil)
end
for tag, arr in national do
	for _, a in arr do
		register(a, tag)
	end
end

-- All agendas available to a nation, in tree order
function Agendas.forNation(tag: string)
	local out = table.clone(generic)
	for _, a in national[tag] or {} do
		table.insert(out, a)
	end
	return out
end

return Agendas
