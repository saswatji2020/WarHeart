--[[
	Production: military factory lines and the equipment stockpile.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Equipment = require(Shared.Data.Equipment)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme

local ARCH_ORDER = { "infantry", "support", "artillery", "antitank", "antiair", "truck", "apc",
	"light_tank", "medium_tank", "heavy_tank", "fighter", "cas" }

local function unlocked(me, eq): boolean
	return eq.unlock == nil or me.research.done[eq.unlock] == true
end

local function build(content, state, refresh)
	local me = Store.me
	local eco = me.economy

	Kit.small(content, string.format("%d military factories, %d unassigned. Lines start slow and grow more efficient over time; switching equipment loses efficiency.",
		eco.milTotal, eco.unassignedMil or 0))

	Kit.title(content, "Production lines")
	local box = Kit.box(content)
	if #me.production == 0 then
		Kit.small(box, "No production lines. Add one below.")
	end
	for i, line in me.production do
		local eq = Equipment.byId[line.equipment]
		local row = Kit.row(box, 40)
		local mid = Kit.make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -176, 1, 0), Parent = row })
		Kit.vlist(mid, 2)
		local short = if (line.resourceFraction or 1) < 0.999 then Kit.colorText("  short of resources", T.bad) else ""
		Kit.label(mid, string.format("<b>%s</b>%s", eq and eq.name or line.equipment, short), { TextSize = 13 })
		Kit.small(mid, string.format("%d/%d factories · eff. %s · %.1f/day",
			line.active or 0, line.factories, Kit.pct(line.efficiency), line.output or 0))
		Kit.button(row, "-", function()
			Net.command("setLine", { id = line.id, factories = math.max(0, line.factories - 1) })
		end, { size = UDim2.fromOffset(26, 26) })
		Kit.button(row, "+", function()
			Net.command("setLine", { id = line.id, factories = math.min(Config.MAX_FACTORIES_PER_LINE, line.factories + 1) })
		end, { size = UDim2.fromOffset(26, 26) })
		Kit.button(row, "▲", function()
			Net.command("moveLine", { id = line.id, dir = -1 })
		end, { size = UDim2.fromOffset(26, 26), enabled = i > 1, tooltip = "Higher lines get resources first." })
		Kit.button(row, "X", function()
			Net.command("removeLine", { id = line.id })
		end, { size = UDim2.fromOffset(26, 26), color = Color3.fromRGB(120, 50, 45) })
	end

	Kit.title(content, "Add a line")
	local add = Kit.box(content)
	local grid = Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = add,
	})
	Kit.make("UIGridLayout", { CellSize = UDim2.new(0.5, -3, 0, 28), CellPadding = UDim2.fromOffset(6, 6), Parent = grid })
	for _, arch in ARCH_ORDER do
		local best = nil
		for _, eq in Equipment.byArchetype[arch] or {} do
			if unlocked(me, eq) then
				best = eq
				break
			end
		end
		if best then
			local res = {}
			for r, n in best.resources or {} do
				table.insert(res, string.format("%s %.1f", r, n))
			end
			Kit.button(grid, best.name, function()
				Net.command("addLine", { equipment = best.id, factories = math.min(3, math.max(1, eco.unassignedMil or 1)) })
			end, {
				size = UDim2.fromScale(1, 1), textSize = 11,
				tooltip = string.format("<b>%s</b>\n%s\nCost %.1f per unit · resources per factory: %s",
					best.name, Equipment.ARCHETYPE_NAMES[arch] or arch, best.cost,
					if #res > 0 then table.concat(res, ", ") else "none"),
			})
		end
	end

	-- stockpile ----------------------------------------------------------------
	Kit.title(content, "Stockpile")
	local sbox = Kit.box(content)
	for _, arch in ARCH_ORDER do
		local total = 0
		for _, eq in Equipment.byArchetype[arch] or {} do
			total += math.floor(me.stockpile[eq.id] or 0)
		end
		local made = 0
		for _, line in me.production do
			local eq = Equipment.byId[line.equipment]
			if eq and eq.archetype == arch then
				made += line.output or 0
			end
		end
		if total > 0 or made > 0 then
			Kit.stat(sbox, Equipment.ARCHETYPE_NAMES[arch] or arch,
				string.format("%s%s", Kit.num(total), if made > 0 then string.format("  (+%.1f/day)", made) else ""))
		end
	end
	local _ = state
	local _ = refresh
end

return {
	id = "production",
	title = "Production",
	build = build,
}
