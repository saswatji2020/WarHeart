--[[
	Overlays: map mode bar, game-over screen and the help sheet.
]]

local Kit = require(script.Parent.Kit)
local Store = require(script.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Net)
local MapView = require(script.Parent.Parent.MapView)

local Overlays = {}
local T = Kit.Theme

---------------------------------------------------------------------------
-- Map modes
---------------------------------------------------------------------------

local modeButtons = {}
local supplyThread = nil

local function refreshSupply()
	local data = Net.query("supply")
	if data then
		Store.supply = data
		Store.fire("supply")
	end
end

function Overlays.setMapMode(mode: string)
	Store.setMapMode(mode)
	for id, b in modeButtons do
		b.BackgroundColor3 = if id == mode then T.accent else T.button
	end
	if mode == "supply" and not supplyThread then
		supplyThread = task.spawn(function()
			while Store.mapMode == "supply" do
				refreshSupply()
				task.wait(4)
			end
			supplyThread = nil
		end)
	end
end

function Overlays.cycleMapMode()
	local modes = MapView.MODES
	local i = 1
	for k, m in modes do
		if m.id == Store.mapMode then
			i = k
		end
	end
	Overlays.setMapMode(modes[i % #modes + 1].id)
end

local function buildModeBar(parent)
	local bar = Kit.make("Frame", {
		Name = "MapModes", BackgroundColor3 = T.panel, BackgroundTransparency = 0.05, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -8, 1, -8), Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X, Parent = parent,
	})
	Kit.corner(bar, 8)
	Kit.stroke(bar, T.border)
	Kit.padding(bar, 4)
	Kit.hlist(bar, 4)
	for i, m in MapView.MODES do
		local b = Kit.make("TextButton", {
			BackgroundColor3 = if m.id == Store.mapMode then T.accent else T.button, BorderSizePixel = 0,
			Text = m.name, Font = T.fontBold, TextSize = 11, TextColor3 = T.text, Size = UDim2.fromOffset(0, 26),
			AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = i, Parent = bar,
		})
		Kit.corner(b, 4)
		Kit.padding(b, 0, 8)
		Kit.tooltip(b, m.key .. " (M cycles)")
		b.MouseButton1Click:Connect(function()
			Overlays.setMapMode(m.id)
		end)
		modeButtons[m.id] = b
	end
end

---------------------------------------------------------------------------
-- Game over
---------------------------------------------------------------------------

local gameOverFrame
local function renderGameOver()
	local g = Store.gameOver
	gameOverFrame.Visible = g ~= false and g ~= nil and not Overlays.gameOverDismissed
	if not gameOverFrame.Visible then
		return
	end
	local box = gameOverFrame.Window.Content
	Kit.clear(box)
	Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = "THE CAMPAIGN IS OVER", Font = Enum.Font.GothamBlack, TextSize = 28,
		TextColor3 = T.gold, Size = UDim2.new(1, 0, 0, 40), Parent = box,
	})
	local reason = if g.reason == "domination" then "dominates Varnholt" else "holds the most victory points when time runs out"
	Kit.label(box, string.format("<b>%s</b> %s (%s of all victory points).", g.winner, reason, Kit.pct(g.share or 0)),
		{ TextXAlignment = Enum.TextXAlignment.Center, TextSize = 16 })
	Kit.spacer(box, 6)
	for i, r in g.ranking or {} do
		Kit.stat(box, string.format("%d. %s%s", i, r.name, if r.eliminated then " (defeated)" else ""),
			string.format("%d VP", r.vp), { color = if r.tag == Store.myTag then T.gold else T.text })
	end
	Kit.spacer(box, 8)
	local row = Kit.row(box, 30)
	if Store.isHost() then
		Kit.button(row, "New campaign", function()
			Overlays.gameOverDismissed = false
			Net.control("restart")
		end, { color = Color3.fromRGB(60, 120, 70) })
	else
		Kit.small(row, "The host can start a new campaign.")
	end
	Kit.button(row, "View the map", function()
		Overlays.gameOverDismissed = true
		renderGameOver()
	end)
end

local function buildGameOver(parent)
	gameOverFrame = Kit.make("Frame", {
		Name = "GameOver", BackgroundColor3 = Color3.fromRGB(6, 8, 12), BackgroundTransparency = 0.3,
		Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 30, Parent = parent,
	})
	local window = Kit.make("Frame", {
		Name = "Window", BackgroundColor3 = T.panel, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(520, 0), AutomaticSize = Enum.AutomaticSize.Y,
		Parent = gameOverFrame,
	})
	Kit.corner(window, 10)
	Kit.stroke(window, T.gold, 1.5)
	Kit.padding(window, 16)
	local content = Kit.make("Frame", {
		Name = "Content", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		Parent = window,
	})
	Kit.vlist(content, 4)
	Store.on("global", function()
		local wasOver = gameOverFrame.Visible
		renderGameOver()
		if not wasOver and gameOverFrame.Visible then
			Overlays.gameOverDismissed = false
		end
	end)
	Store.on("reset", function()
		Overlays.gameOverDismissed = false
		gameOverFrame.Visible = false
	end)
end

---------------------------------------------------------------------------
-- Help
---------------------------------------------------------------------------

local HELP = {
	{ "Goal", "Lead your nation through a ten-year struggle for the continent of Varnholt. An alliance holding 60% of all victory points wins at once, as long as at least a tenth of them were won in war; otherwise the strongest bloc on 1 Jan 942 AC wins. A nation capitulates when enemies hold enough of its victory points." },
	{ "Camera", "WASD or arrow keys to pan, mouse wheel or Q/E to zoom, middle mouse to drag. On touch: drag to pan, pinch to zoom." },
	{ "Selecting", "Click a unit counter to select those divisions (Shift adds). Drag a box with the left mouse button to select several. Click a province to inspect it." },
	{ "Orders", "Right-click a province to move the selection there; moving into enemy land attacks it. Shift+right-click adds a waypoint. Ctrl+right-click redeploys by rail through friendly territory (fast, but no organisation on arrival). H halts, C forms an army, Delete disbands (press twice)." },
	{ "Armies", "Group divisions into armies (up to 24) in the Army panel and give them a general and an order: Hold spreads them along a border and retakes lost ground, Advance pushes into the enemy, attacking where the odds are good." },
	{ "Combat", "Divisions fight with soft and hard attack against the enemy's defence (or breakthrough when attacking). Organisation is the will to fight: a division at zero organisation retreats, or is destroyed if surrounded. Terrain, forts, entrenchment, supply, air superiority, generals and experience all matter. Attacking from several sides helps." },
	{ "Economy", "Civilian factories build things and pay for consumer goods and imports. Military factories produce equipment in production lines that grow more efficient over time. Lines need steel, oil and rubber: trade for what you lack." },
	{ "Manpower and equipment", "Recruit divisions from templates in Recruit & Deploy. Training needs manpower and equipment. Conscription laws raise your manpower; reinforcements also use equipment, so keep production running." },
	{ "Politics", "Political capital buys laws, advisors, decisions and diplomacy. Stability and war resolve limit what laws you can pass. Work through your National Agenda for permanent bonuses and national goals." },
	{ "Diplomacy", "Justify a war goal before declaring war (Republics need high world tension). Alliances and guarantees can drag others in. When an aggressor grows too strong, others may intervene against it." },
	{ "Keys", "1 Politics · 2 Agenda · 3 Research · 4 Diplomacy · 5 Trade · 6 Construction · 7 Production · 8 Recruit · 9 Army · 0 Air · L Event log · M Map mode · Tab Lobby · Space Pause · +/- Speed · F Focus · Esc Close · F1 Help" },
}

local helpFrame
local function buildHelp(parent)
	helpFrame = Kit.make("Frame", {
		Name = "Help", BackgroundColor3 = Color3.fromRGB(6, 8, 12), BackgroundTransparency = 0.35,
		Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 40, Parent = parent,
	})
	local window = Kit.make("ScrollingFrame", {
		BackgroundColor3 = T.panel, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.7, 0, 0.8, 0), CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6, Parent = helpFrame,
	})
	Kit.make("UISizeConstraint", { MaxSize = Vector2.new(820, 900), Parent = window })
	Kit.corner(window, 10)
	Kit.stroke(window, T.gold, 1.5)
	Kit.padding(window, 16)
	Kit.vlist(window, 8)
	Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = "HOW TO PLAY WARHEART", Font = Enum.Font.GothamBlack, TextSize = 24,
		TextColor3 = T.gold, Size = UDim2.new(1, 0, 0, 32), TextXAlignment = Enum.TextXAlignment.Left, Parent = window,
	})
	for _, section in HELP do
		local box = Kit.box(window)
		Kit.label(box, string.format("<b>%s</b>", section[1]), { TextColor3 = T.gold })
		Kit.label(box, section[2], { TextSize = 13 })
	end
	Kit.button(window, "Close (F1)", function()
		helpFrame.Visible = false
	end)
	Store.on("toggleHelp", Overlays.toggleHelp)
end

function Overlays.toggleHelp()
	helpFrame.Visible = not helpFrame.Visible
end

function Overlays.helpVisible(): boolean
	return helpFrame.Visible
end

function Overlays.init(parent: Instance)
	buildModeBar(parent)
	buildGameOver(parent)
	buildHelp(parent)
end

return Overlays
