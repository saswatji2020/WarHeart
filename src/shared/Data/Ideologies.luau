--[[
	Ideologies of the fictional continent of Varnholt.
]]

local Ideologies = {
	Republic = {
		id = "Republic", name = "Republic", color = { 90, 150, 220 },
		desc = "Elected governments. Slow to anger, cannot justify wars until world tension is high.",
	},
	Crown = {
		id = "Crown", name = "Crown", color = { 150, 110, 200 },
		desc = "Monarchies bound by tradition and honour.",
	},
	Collective = {
		id = "Collective", name = "Collective", color = { 200, 60, 60 },
		desc = "Revolutionary states that own all industry in common.",
	},
	Dominion = {
		id = "Dominion", name = "Dominion", color = { 110, 90, 60 },
		desc = "Militarist autocracies that glorify conquest.",
	},
	Unaligned = {
		id = "Unaligned", name = "Unaligned", color = { 150, 150, 150 },
		desc = "Pragmatic states that avoid the great blocs.",
	},
}

Ideologies.ORDER = { "Republic", "Crown", "Collective", "Dominion", "Unaligned" }

-- Base opinion between ideologies (symmetric lookups go through Ideologies.affinity)
local AFFINITY = {
	Republic = { Republic = 30, Crown = 5, Collective = -25, Dominion = -40, Unaligned = 5 },
	Crown = { Republic = 5, Crown = 25, Collective = -35, Dominion = -10, Unaligned = 5 },
	Collective = { Republic = -25, Crown = -35, Collective = 30, Dominion = -40, Unaligned = -5 },
	Dominion = { Republic = -40, Crown = -10, Collective = -40, Dominion = 20, Unaligned = -10 },
	Unaligned = { Republic = 5, Crown = 5, Collective = -5, Dominion = -10, Unaligned = 10 },
}

function Ideologies.affinity(a: string, b: string): number
	local row = AFFINITY[a]
	return row and row[b] or 0
end

return Ideologies
