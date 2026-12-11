--[[
	TopBar: national overview (political capital, stability, war resolve,
	manpower, factories, resources), the menu buttons and the clock.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Util = require(Shared.Sim.Util)
local Kit = require(script.Parent.Kit)
local Store = require(script.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Net)
local PanelHost = require(script.Parent.PanelHost)

local TopBar = {}
local T = Kit.Theme

local statsRow, dateLabel, speedLabel, pauseButton, tensionLabel, flag, nameLabel
local statLabels = {}
local menuButtons = {}

TopBar.MENU = {
	{ id = "politics", name = "Politics", key = "1" },
	{ id = "agenda", name = "Agenda", key = "2" },
	{ id = "research", name = "Research", key = "3" },
	{ id = "diplomacy", name = "Diplomacy", key = "4" },
	{ id = "trade", name = "Trade", key = "5" },
	{ id = "construction", name = "Construction", key = "6" },
	{ id = "production", name = "Production", key = "7" },
	{ id = "recruit", name = "Recruit", key = "8" },
	{ id = "army", name = "Army", key = "9" },
	{ id = "air", name = "Air", key = "0" },
}

local function statChip(parent: Instance, id: string, icon: string, color: Color3, tooltip)
	local f = Kit.make("Frame", {
		BackgroundColor3 = T.panel2, BorderSizePixel = 0, Size = UDim2.fromOffset(0, 26),
		AutomaticSize = Enum.AutomaticSize.X, Parent = parent,
	})
	Kit.corner(f, 5)
	Kit.padding(f, 0, 6)
	Kit.hlist(f, 4)
	Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = icon, Font = T.fontBold, TextSize = 11, TextColor3 = color,
		Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 1, Parent = f,
	})
	local value = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = "-", Font = T.fontBold, TextSize = 13, TextColor3 = T.text,
		Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, RichText = true,
		LayoutOrder = 2, Parent = f,
	})
	statLabels[id] = value
	Kit.tooltip(f, tooltip)
	return f
end

local function update()
	local me = Store.me
	local clock = Store.clock
	dateLabel.Text = Util.formatDate(clock.day, clock.hour, Config.START_YEAR)
	local paused = clock.paused or clock.phase ~= "running"
	speedLabel.Text = string.rep("▮", clock.speed) .. string.rep("▯", #Config.SPEED_SECONDS_PER_HOUR - clock.speed)
	pauseButton.Text = if clock.phase == "lobby" then "LOBBY" elseif clock.phase == "over" then "ENDED"
		elseif paused then "PAUSED" else "RUNNING"
	pauseButton.BackgroundColor3 = if paused then Color3.fromRGB(150, 60, 50) else Color3.fromRGB(60, 120, 70)
	tensionLabel.Text = string.format("Tension %d%%", math.floor(Store.tension + 0.5))
	tensionLabel.TextColor3 = if Store.tension >= 60 then T.bad elseif Store.tension >= 30 then T.warn else T.good

	if not me then
		flag.BackgroundColor3 = T.button
		flag.Text = "?"
		nameLabel.Text = "Spectating - press Tab to pick a nation"
		statsRow.Visible = false
		return
	end
	statsRow.Visible = true
	flag.BackgroundColor3 = Store.color(me.tag)
	flag.Text = me.tag
	nameLabel.Text = me.name
	local eco = me.economy
	local function set(id, text)
		statLabels[id].Text = text
	end
	set("pc", string.format("%d %s", math.floor(me.pc), Kit.colorText(string.format("(%+.2f)", me.pcGain), T.good)))
	set("stab", Kit.pct(me.stability))
	set("ws", Kit.pct(me.warSupport))
	set("mp", Kit.num(me.manpower))
	set("civ", string.format("%d/%d", eco.availableCivs, eco.civTotal))
	set("mil", string.format("%d", eco.milTotal))
	for _, r in { "steel", "oil", "rubber" } do
		local avail = eco.available[r] or 0
		local used = eco.resourceUsed and eco.resourceUsed[r] or 0
		local net = avail - used
		set(r, Kit.colorText(tostring(math.floor(net)), if net < 0 then T.bad else T.text))
	end
	set("xp", tostring(math.floor(me.armyXP)))
end

function TopBar.init(parent: Instance)
	local bar = Kit.make("Frame", {
		Name = "TopBar", BackgroundColor3 = T.bg, BackgroundTransparency = 0.05, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 62), Parent = parent,
	})
	Kit.stroke(bar, T.border)

	-- row 1: nation and stats ------------------------------------------------
	local row1 = Kit.make("Frame", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 3), Size = UDim2.new(1, -16, 0, 28), Parent = bar,
	})
	Kit.hlist(row1, 6)
	flag = Kit.make("TextButton", {
		BackgroundColor3 = T.button, Text = "?", Font = T.fontBold, TextSize = 12, TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.4, Size = UDim2.fromOffset(44, 26), BorderSizePixel = 0, LayoutOrder = 1,
		Parent = row1,
	})
	Kit.corner(flag, 4)
	Kit.stroke(flag, Color3.fromRGB(10, 10, 10))
	flag.MouseButton1Click:Connect(function()
		Store.fire("toggleLobby")
	end)
	Kit.tooltip(flag, "Your nation. Click (or press Tab) to open the lobby.")
	nameLabel = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = "", Font = T.fontBold, TextSize = 15, TextColor3 = T.gold,
		Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 2, Parent = row1,
	})
	statsRow = Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 3, Parent = row1,
	})
	Kit.hlist(statsRow, 4)
	statChip(statsRow, "pc", "PC", T.gold, function()
		local me = Store.me
		return me and string.format(
			"<b>Political Capital</b>\nSpent on laws, advisors, decisions and diplomacy.\nDaily gain: %+.2f (base %d, cap %d)",
			me.pcGain, Config.BASE_PC_GAIN, Config.PC_CAP) or ""
	end)
	statChip(statsRow, "stab", "STAB", T.good,
		"<b>Stability</b>\nHigh stability raises factory output and political capital.\nLow stability hurts both.")
	statChip(statsRow, "ws", "WAR", T.bad,
		"<b>War Resolve</b>\nThe people's will to fight. Higher resolve lets you pass harsher laws and makes your nation surrender later.")
	statChip(statsRow, "mp", "MP", T.blue, function()
		local me = Store.me
		return me and string.format("<b>Manpower</b>\nAvailable: %s\nRecruitable total: %s\nIn service: %s\nCasualties: %s",
			Kit.num(me.manpower), Kit.num(me.recruitable), Kit.num(me.manpowerUsed), Kit.num(me.casualties)) or ""
	end)
	statChip(statsRow, "civ", "CIV", Color3.fromRGB(230, 200, 90), function()
		local me = Store.me
		if not me then
			return ""
		end
		local e = me.economy
		return string.format(
			"<b>Civilian factories</b>\nTotal: %d\nConsumer goods: -%d\nTrade imports: -%d\nExport income: +%d\nAvailable for construction: %d",
			e.civTotal, e.consumer, e.tradeCost, e.tradeGain, e.availableCivs)
	end)
	statChip(statsRow, "mil", "MIL", Color3.fromRGB(220, 110, 80), function()
		local me = Store.me
		return me and string.format("<b>Military factories</b>\nTotal: %d\nUnassigned: %d",
			me.economy.milTotal, me.economy.unassignedMil or 0) or ""
	end)
	for _, r in { "steel", "oil", "rubber" } do
		statChip(statsRow, r, string.upper(string.sub(r, 1, 3)), T.dim, function()
			local me = Store.me
			if not me then
				return ""
			end
			local e = me.economy
			return string.format("<b>%s</b>\nProduced: %d\nImported: +%d\nExported: -%d\nUsed by production: -%d\nNeeded: %d",
				string.upper(string.sub(r, 1, 1)) .. string.sub(r, 2), e.produced[r] or 0, e.imported[r] or 0,
				e.exported[r] or 0, e.resourceUsed and e.resourceUsed[r] or 0, e.resourceDemand and e.resourceDemand[r] or 0)
		end)
	end
	statChip(statsRow, "xp", "XP", Color3.fromRGB(150, 200, 120),
		"<b>Army experience</b>\nEarned from fighting and exercises. Spend it on doctrines and division designs.")

	-- clock (top right) -------------------------------------------------------
	local clockBox = Kit.make("Frame", {
		BackgroundColor3 = T.panel2, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 4), Size = UDim2.fromOffset(360, 54), Parent = bar,
	})
	Kit.corner(clockBox, 6)
	dateLabel = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Font = T.fontBold, TextSize = 15, TextColor3 = T.text,
		Position = UDim2.fromOffset(10, 2), Size = UDim2.fromOffset(190, 24), TextXAlignment = Enum.TextXAlignment.Left,
		Text = "", Parent = clockBox,
	})
	tensionLabel = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Font = T.font, TextSize = 12, TextColor3 = T.good,
		Position = UDim2.fromOffset(10, 27), Size = UDim2.fromOffset(120, 22), TextXAlignment = Enum.TextXAlignment.Left,
		Text = "", Parent = clockBox,
	})
	Kit.tooltip(tensionLabel, "<b>World Tension</b>\nRises with aggression. Many diplomatic actions, such as forming alliances or intervening in wars, need tension to be high enough.")
	speedLabel = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Font = T.fontBold, TextSize = 14, TextColor3 = T.gold,
		Position = UDim2.fromOffset(128, 27), Size = UDim2.fromOffset(70, 22), Text = "", Parent = clockBox,
	})
	local function control(text: string, x: number, w: number, fn, tip: string)
		local b = Kit.make("TextButton", {
			BackgroundColor3 = T.button, BorderSizePixel = 0, Font = T.fontBold, TextSize = 13, TextColor3 = T.text,
			Text = text, Position = UDim2.fromOffset(x, 27), Size = UDim2.fromOffset(w, 22), Parent = clockBox,
		})
		Kit.corner(b, 4)
		b.MouseButton1Click:Connect(fn)
		Kit.tooltip(b, tip)
		return b
	end
	control("-", 200, 22, function()
		Net.control("speed", math.max(1, Store.clock.speed - 1))
	end, "Slower (-)")
	control("+", 226, 22, function()
		Net.control("speed", math.min(#Config.SPEED_SECONDS_PER_HOUR, Store.clock.speed + 1))
	end, "Faster (+)")
	pauseButton = Kit.make("TextButton", {
		BackgroundColor3 = T.button, BorderSizePixel = 0, Font = T.fontBold, TextSize = 12, TextColor3 = T.text,
		Text = "PAUSED", Position = UDim2.fromOffset(252, 4), Size = UDim2.fromOffset(100, 45), Parent = clockBox,
	})
	Kit.corner(pauseButton, 5)
	pauseButton.MouseButton1Click:Connect(function()
		if Store.clock.phase == "lobby" then
			Store.fire("toggleLobby")
		else
			Net.control("pause")
		end
	end)
	Kit.tooltip(pauseButton, "Pause or resume (Space). Only the host controls time.")

	-- row 2: menu ---------------------------------------------------------------
	local row2 = Kit.make("Frame", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 33), Size = UDim2.new(1, -380, 0, 26), Parent = bar,
	})
	Kit.hlist(row2, 4)
	for i, m in TopBar.MENU do
		local b = Kit.make("TextButton", {
			BackgroundColor3 = T.button, BorderSizePixel = 0, Font = T.fontBold, TextSize = 12, TextColor3 = T.text,
			Text = string.format("%s  %s", m.key, m.name), Size = UDim2.fromOffset(0, 24),
			AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = i, Parent = row2,
		})
		Kit.corner(b, 4)
		Kit.padding(b, 0, 8)
		b.MouseButton1Click:Connect(function()
			PanelHost.toggle(m.id)
		end)
		menuButtons[m.id] = b
	end
	local help = Kit.make("TextButton", {
		BackgroundColor3 = T.accent, BorderSizePixel = 0, Font = T.fontBold, TextSize = 12, TextColor3 = T.text,
		Text = "F1  Help", Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 99, Parent = row2,
	})
	Kit.corner(help, 4)
	Kit.padding(help, 0, 8)
	help.MouseButton1Click:Connect(function()
		Store.fire("toggleHelp")
	end)

	Store.on("panel", function(id)
		for mid, b in menuButtons do
			b.BackgroundColor3 = if mid == id then T.accent else T.button
		end
	end)
	for _, topic in { "nation", "clock", "global", "session" } do
		Store.on(topic, update)
	end
	update()
end

return TopBar
