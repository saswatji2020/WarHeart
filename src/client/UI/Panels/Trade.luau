--[[
	Trade: resource balance and buying resources from other nations.
	Every 8 units imported costs one civilian factory.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Laws = require(Shared.Data.Laws)
local Kit = require(script.Parent.Parent.Kit)
local Store = require(script.Parent.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Parent.Net)

local T = Kit.Theme
local RESOURCES = { "steel", "oil", "rubber" }
local NAMES = { steel = "Steel", oil = "Oil", rubber = "Rubber" }

local function build(content)
	local me = Store.me
	local eco = me.economy
	local step = Config.RESOURCES_PER_TRADE_FACTORY

	Kit.title(content, "Resources")
	local box = Kit.box(content)
	for _, r in RESOURCES do
		local used = eco.resourceUsed and eco.resourceUsed[r] or 0
		local need = eco.resourceDemand and eco.resourceDemand[r] or 0
		local avail = eco.available[r] or 0
		local balance = avail - need
		Kit.stat(box, NAMES[r], string.format("%d produced · +%d / -%d trade · %d needed",
			math.floor(eco.produced[r] or 0), eco.imported[r] or 0, eco.exported[r] or 0, math.floor(need)), {
			color = if balance < 0 then T.bad else T.text,
			tooltip = string.format("Available %d, used by production %d. Missing resources slow the production lines that need them.",
				math.floor(avail), math.floor(used)),
		})
	end
	local law = Laws.byId[me.laws.trade]
	Kit.small(content, string.format("Trade law: <b>%s</b> - you offer %s of your resources to the market. Each %d units bought cost 1 civilian factory.",
		law and law.name or me.laws.trade, Kit.pct(law and law.export or 0), step))

	-- current trades --------------------------------------------------------
	Kit.title(content, "Trade deals")
	local deals = Kit.box(content)
	local any = false
	for _, tr in me.trades do
		any = true
		if tr.buyer == me.tag then
			local row = Kit.row(deals, 26)
			Kit.label(row, string.format("Importing <b>%d %s</b> from %s", tr.amount, NAMES[tr.resource] or tr.resource,
				Store.nationName(tr.seller)), { Size = UDim2.new(1, -80, 1, 0), AutomaticSize = Enum.AutomaticSize.None })
			Kit.button(row, "Cancel", function()
				Net.command("cancelTrade", { id = tr.id })
			end, { size = UDim2.fromOffset(70, 22), textSize = 11 })
		else
			Kit.small(deals, string.format("Exporting %d %s to %s", tr.amount, NAMES[tr.resource] or tr.resource,
				Store.nationName(tr.buyer)))
		end
	end
	if not any then
		Kit.small(deals, "No trade deals.")
	end

	-- market -----------------------------------------------------------------
	Kit.title(content, "Market")
	for _, tag in Store.nationOrder do
		local n = Store.nation(tag)
		if tag ~= me.tag and n and not n.eliminated and n.market then
			local atWar = Store.atWarWith(me.tag, tag)
			local box2 = Kit.box(content)
			Kit.label(box2, string.format("%s <b>%s</b>%s", Kit.colorText("■", Store.color(tag)), n.name,
				if atWar then Kit.colorText("  at war", T.bad) else ""))
			local row = Kit.row(box2, 28)
			for _, r in RESOURCES do
				local m = n.market[r] or 0
				local amount = math.min(step, m)
				Kit.button(row, string.format("%s %d", NAMES[r], m), function()
					Net.command("buy", { seller = tag, resource = r, amount = amount })
				end, {
					enabled = not atWar and amount > 0,
					why = if atWar then "Cannot trade with an enemy" else "Nothing for sale",
					tooltip = string.format("Buy %d %s for 1 civilian factory", amount, NAMES[r]),
					size = UDim2.new(1 / 3, -4, 1, 0), textSize = 12,
				})
			end
		end
	end
end

return {
	id = "trade",
	title = "Trade",
	build = build,
}
