--[[
	PanelHost: the left-hand menu panel. One panel is open at a time; its
	content is rebuilt (keeping the scroll position) whenever the data it
	shows changes, at most a few times a second.
]]

local RunService = game:GetService("RunService")

local Kit = require(script.Parent.Kit)
local Store = require(script.Parent.Parent.Store)

local PanelHost = {
	panels = {}, -- id -> definition
	order = {},
	current = nil,
	state = {}, -- id -> persistent table (tabs, selections)
}

local T = Kit.Theme
local frame, titleLabel, scroll, content
local dirty = false
local lastBuild = 0

function PanelHost.register(def)
	PanelHost.panels[def.id] = def
	table.insert(PanelHost.order, def.id)
	PanelHost.state[def.id] = {}
end

local function build()
	dirty = false
	lastBuild = os.clock()
	local def = PanelHost.current and PanelHost.panels[PanelHost.current]
	if not def then
		frame.Visible = false
		return
	end
	frame.Visible = true
	titleLabel.Text = string.upper(def.title)
	local canvas = scroll.CanvasPosition
	Kit.clear(content)
	if not Store.me and def.needsNation ~= false then
		Kit.label(content, "Choose a nation to lead first (press <b>Tab</b> for the lobby).", { TextColor3 = T.dim })
		return
	end
	local ok, err = pcall(def.build, content, PanelHost.state[def.id], PanelHost.refresh)
	if not ok then
		Kit.label(content, "Something went wrong showing this panel.", { TextColor3 = T.bad })
		warn("[WarHeart] panel " .. def.id .. ": " .. tostring(err))
	end
	task.defer(function()
		scroll.CanvasPosition = canvas
	end)
end

function PanelHost.refresh()
	dirty = true
end

function PanelHost.open(id: string)
	if PanelHost.current ~= id then
		PanelHost.current = id
		frame.Visible = true
		scroll.CanvasPosition = Vector2.zero
		build()
		Store.fire("panel", id)
	end
end

function PanelHost.close()
	PanelHost.current = nil
	frame.Visible = false
	Store.fire("panel", nil)
end

function PanelHost.toggle(id: string)
	if PanelHost.current == id then
		PanelHost.close()
	else
		PanelHost.open(id)
	end
end

function PanelHost.init(parent: Instance)
	frame = Kit.make("Frame", {
		Name = "MenuPanel", BackgroundColor3 = T.panel, BackgroundTransparency = 0.04, BorderSizePixel = 0,
		Position = UDim2.fromOffset(8, 66), Size = UDim2.new(0, 450, 1, -74), Visible = false, Parent = parent,
	})
	Kit.corner(frame, 8)
	Kit.stroke(frame, T.border)
	local header = Kit.make("Frame", {
		BackgroundColor3 = T.bg, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 36), Parent = frame,
	})
	Kit.corner(header, 8)
	titleLabel = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Font = T.fontBold, TextSize = 15, TextColor3 = T.gold,
		TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -60, 1, 0), Text = "", Parent = header,
	})
	local close = Kit.make("TextButton", {
		BackgroundColor3 = T.button, Text = "X", Font = T.fontBold, TextSize = 14, TextColor3 = T.text,
		Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -32, 0, 5), BorderSizePixel = 0, Parent = header,
	})
	Kit.corner(close, 5)
	close.MouseButton1Click:Connect(PanelHost.close)
	scroll = Kit.make("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 40),
		Size = UDim2.new(1, 0, 1, -44), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6, ScrollBarImageColor3 = T.border, ScrollingDirection = Enum.ScrollingDirection.Y,
		Parent = frame,
	})
	content = Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, -14, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(8, 0), Parent = scroll,
	})
	Kit.vlist(content, 6)
	Kit.make("UIPadding", { PaddingBottom = UDim.new(0, 12), Parent = content })

	for _, topic in { "nation", "global", "session" } do
		Store.on(topic, PanelHost.refresh)
	end
	Store.on("selection", function()
		local def = PanelHost.current and PanelHost.panels[PanelHost.current]
		if def and def.watchSelection then
			PanelHost.refresh()
		end
	end)
	RunService.Heartbeat:Connect(function()
		if dirty and PanelHost.current and os.clock() - lastBuild > 0.4 then
			-- don't rebuild while the player is typing into the panel
			local focused = game:GetService("UserInputService"):GetFocusedTextBox()
			if focused and focused:IsDescendantOf(frame) then
				return
			end
			build()
		end
	end)
end

return PanelHost
