--[[
	Buildings constructed by civilian factories.

	scope "state":    built in a state; "slot" buildings share the state's building slots.
	scope "province": built in a single province (forts).
]]

local Buildings = {
	civilian_factory = {
		id = "civilian_factory", name = "Civilian Factory", short = "CIV",
		scope = "state", slot = true, cost = 3600,
		desc = "Builds structures, pays for imports and provides consumer goods.",
	},
	military_factory = {
		id = "military_factory", name = "Military Factory", short = "MIL",
		scope = "state", slot = true, cost = 2900,
		desc = "Produces equipment, vehicles and aircraft.",
	},
	refinery = {
		id = "refinery", name = "Synthetic Refinery", short = "REF",
		scope = "state", slot = true, cost = 2500, unlock = "synthetics",
		desc = "Produces 3 oil and 2 rubber per day.",
		output = { oil = 3, rubber = 2 },
	},
	infrastructure = {
		id = "infrastructure", name = "Infrastructure", short = "INF",
		scope = "state", slot = false, cost = 1200, max = 5,
		desc = "Improves supply, movement, construction speed and resource output.",
	},
	fort = {
		id = "fort", name = "Land Fort", short = "FORT",
		scope = "province", slot = false, cost = 700, max = 5,
		desc = "Each level gives attackers -15% attack in this province.",
	},
}

Buildings.ORDER = { "civilian_factory", "military_factory", "infrastructure", "fort", "refinery" }

return Buildings
