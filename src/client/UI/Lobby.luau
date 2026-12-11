--[[
	Lobby: choose a nation, see who is playing, and (as host) start or
	restart the campaign. Opens automatically while you have no nation.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local NationsData = require(Shared.Data.Nations)
local Ideologies = require(Shared.Data.Ideologies)
local Kit = require(script.Parent.Kit)
local Store = require(script.Parent.Parent.Store)
local Net = require(script.Parent.Parent.Net)

local Lobby = {}
local T = Kit.Theme

local overlay, cards, footer, statusLabel
local visible = false

local dataByTag = {}
for _, d in NationsData.list do
	dataByTag[d.tag] = d
end

local function playerFor(tag: string)
	for _, p in Store.session.players do
		if p.tag == tag then
			return p
		end
	end
	return nil
end

local function render()
	if not overlay then
		return
	end
	overlay.Visible = visible
	if not visible then
		return
	end
	local focused = game:GetService("UserInputService"):GetFocusedTextBox()
	if focused and focused:IsDescendantOf(overlay) then
		return
	end
	Kit.clear(cards)
	for _, tag in Store.nationOrder do
		local n = Store.nation(tag)
		local data = dataByTag[tag]
		local taken = playerFor(tag)
		local mine = Store.myTag == tag
		local card = Kit.make("Frame", {
			BackgroundColor3 = if mine then Color3.fromRGB(56, 52, 40) else T.panel2, BorderSizePixel = 0,
			Parent = cards,
		})
		Kit.corner(card, 8)
		Kit.stroke(card, if mine then T.gold else T.border, if mine then 2 else 1)
		Kit.padding(card, 8)
		Kit.vlist(card, 3)
		local head = Kit.row(card, 26)
		Kit.make("Frame", {
			BackgroundColor3 = Store.color(tag), Size = UDim2.fromOffset(34, 22), BorderSizePixel = 0, Parent = head,
		})
		Kit.label(head, string.format("<b>%s</b>", n.name), { Size = UDim2.new(1, -40, 1, 0),
			AutomaticSize = Enum.AutomaticSize.None, TextSize = 15 })
		local ideology = Ideologies[n.ideology]
		Kit.small(card, string.format("%s · %s · led by %s", if n.major then "Major power" else "Minor nation",
			ideology and ideology.name or n.ideology, n.leader or "?"))
		if data and data.desc then
			Kit.small(card, data.desc)
		end
		Kit.small(card, string.format("%d civ / %d mil factories · %d divisions · %d provinces",
			n.civ or 0, n.mil or 0, n.divisions or 0, n.provinces or 0))
		if n.eliminated then
			Kit.label(card, Kit.colorText("Defeated", T.bad))
		elseif taken and not mine then
			Kit.label(card, Kit.colorText("Led by " .. taken.name, T.blue))
		elseif mine then
			Kit.button(card, "Leave (become spectator)", function()
				Net.control("pick", "")
			end, { textSize = 12 })
		else
			Kit.button(card, "Lead " .. n.name, function()
				Net.control("pick", tag)
			end, { color = Color3.fromRGB(60, 110, 70) })
		end
	end

	Kit.clear(footer)
	local names = {}
	for _, p in Store.session.players do
		table.insert(names, string.format("%s%s%s", p.name, if p.tag then " (" .. p.tag .. ")" else "",
			if p.userId == Store.session.hostId then " ★" else ""))
	end
	Kit.label(footer, "<b>Players:</b> " .. table.concat(names, ", "), { Size = UDim2.new(0.55, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.None })
	local phase = Store.session.phase
	if Store.isHost() then
		if phase == "lobby" then
			Kit.button(footer, "Start campaign", function()
				Net.control("start")
				visible = false
				render()
			end, { color = Color3.fromRGB(60, 120, 70) })
		end
		local seedBox = Kit.textbox(footer, "", "Map seed (blank = random)", { Size = UDim2.fromOffset(170, 28) })
		Kit.button(footer, "New map", function()
			Net.control("restart", tonumber(seedBox.Text))
		end, { tooltip = "Restart the campaign on a new continent. Everyone keeps their nation." })
	else
		Kit.small(footer, if phase == "lobby" then "Waiting for the host to start the campaign." else "")
	end
	if phase ~= "lobby" and Store.myTag then
		Kit.button(footer, "Close", function()
			visible = false
			render()
		end)
	end
	statusLabel.Text = if phase == "lobby" then "Choose the nation you will lead. Up to eight players; the AI leads the rest."
		elseif phase == "over" then "The campaign is over."
		else "The campaign is under way. Take over any nation not led by a player."
end

function Lobby.show(on: boolean)
	visible = on
	render()
end

function Lobby.toggle()
	Lobby.show(not visible)
end

function Lobby.isVisible(): boolean
	return visible
end

function Lobby.init(parent: Instance)
	overlay = Kit.make("Frame", {
		Name = "Lobby", BackgroundColor3 = Color3.fromRGB(8, 10, 14), BackgroundTransparency = 0.25,
		Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 20, Parent = parent,
	})
	local window = Kit.make("Frame", {
		BackgroundColor3 = T.panel, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52), Size = UDim2.new(0.9, 0, 0.84, 0), Parent = overlay,
	})
	Kit.make("UISizeConstraint", { MaxSize = Vector2.new(1180, 820), Parent = window })
	Kit.corner(window, 10)
	Kit.stroke(window, T.gold, 1.5)
	Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = "WARHEART", Font = Enum.Font.GothamBlack, TextSize = 34, TextColor3 = T.gold,
		Position = UDim2.fromOffset(20, 12), Size = UDim2.new(1, -40, 0, 40), TextXAlignment = Enum.TextXAlignment.Left,
		Parent = window,
	})
	statusLabel = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = "", Font = T.font, TextSize = 14, TextColor3 = T.dim,
		Position = UDim2.fromOffset(22, 52), Size = UDim2.new(1, -44, 0, 20), TextXAlignment = Enum.TextXAlignment.Left,
		Parent = window,
	})
	local scroll = Kit.make("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(16, 80),
		Size = UDim2.new(1, -32, 1, -140), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6, Parent = window,
	})
	cards = Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, -10, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = scroll,
	})
	Kit.make("UIGridLayout", {
		CellSize = UDim2.new(0.25, -8, 0, 190), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = cards,
	})
	footer = Kit.make("Frame", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 16, 1, -52), Size = UDim2.new(1, -32, 0, 40), Parent = window,
	})
	Kit.hlist(footer, 8)

	Store.on("session", function()
		if not Store.myTag and Store.ready then
			visible = true
		end
		render()
	end)
	Store.on("global", function()
		if visible then
			render()
		end
	end)
	Store.on("toggleLobby", Lobby.toggle)
	visible = Store.myTag == nil
	render()
end

return Lobby
