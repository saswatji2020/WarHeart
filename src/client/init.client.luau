--[[
	WarHeart client entry point.

	Builds the map from the server's snapshot, then sets up the camera, unit
	counters, interface and controls.
]]

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local Lighting = game:GetService("Lighting")

local Store = require(script.Store)
local Net = require(script.Net)
local MapView = require(script.MapView)
local Units = require(script.Units)
local CameraController = require(script.CameraController)
local Input = require(script.Input)
local UI = script.UI
local Kit = require(UI.Kit)
local PanelHost = require(UI.PanelHost)
local TopBar = require(UI.TopBar)
local Lobby = require(UI.Lobby)
local Notifications = require(UI.Notifications)
local SelectionPanel = require(UI.SelectionPanel)
local Overlays = require(UI.Overlays)

local player = Players.LocalPlayer

-- The game is played from a map table: no avatar, backpack or health bar.
local function quietCoreGui()
	for _ = 1, 10 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		end)
		if ok then
			return
		end
		task.wait(0.5)
	end
end
task.spawn(quietCoreGui)

Lighting.ClockTime = 13.5
Lighting.Brightness = 2
Lighting.GlobalShadows = false
Lighting.Ambient = Color3.fromRGB(110, 110, 120)
Lighting.OutdoorAmbient = Color3.fromRGB(140, 140, 150)
Lighting.FogEnd = 100000

-- Loading screen while the snapshot downloads.
local screen = Instance.new("ScreenGui")
screen.Name = "WarHeartUI"
screen.IgnoreGuiInset = true
screen.ResetOnSpawn = false
screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screen.DisplayOrder = 5
screen.Parent = player:WaitForChild("PlayerGui")

local loading = Kit.make("Frame", {
	Name = "Loading", BackgroundColor3 = Kit.Theme.bg, Size = UDim2.fromScale(1, 1), ZIndex = 100, Parent = screen,
})
Kit.make("TextLabel", {
	BackgroundTransparency = 1, Text = "WARHEART", Font = Enum.Font.GothamBlack, TextSize = 48,
	TextColor3 = Kit.Theme.gold, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.45),
	Size = UDim2.fromOffset(600, 60), ZIndex = 101, Parent = loading,
})
local loadingText = Kit.make("TextLabel", {
	BackgroundTransparency = 1, Text = "Drawing the map of Varnholt...", Font = Kit.Theme.font, TextSize = 16,
	TextColor3 = Kit.Theme.dim, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.53),
	Size = UDim2.fromOffset(600, 30), ZIndex = 101, Parent = loading,
})

local ok, err = pcall(Net.init)
if not ok then
	loadingText.Text = "Could not reach the campaign server. Rejoin to try again."
	loadingText.TextColor3 = Kit.Theme.bad
	error(err)
end

---------------------------------------------------------------------------
-- Map and camera
---------------------------------------------------------------------------

local function frameMap()
	local minX, maxX, minZ, maxZ = MapView.bounds()
	CameraController.setBounds(minX, maxX, minZ, maxZ)
	local capital = Store.me and Store.provinces[Store.me.capital]
	if capital then
		CameraController.focusOn(Vector3.new(capital.x, 0, capital.z), 90)
	else
		CameraController.focusOn(Vector3.new((minX + maxX) / 2, 0, (minZ + maxZ) / 2), 220)
	end
end

MapView.init()
MapView.build()
CameraController.init()
frameMap()
Units.init()

Store.on("static", function()
	MapView.build()
	Units.reset()
	frameMap()
end)

-- Move the camera to the capital when the player first takes a nation.
local lastTag = Store.myTag
Store.on("nation", function()
	if Store.myTag ~= lastTag then
		lastTag = Store.myTag
		local capital = Store.me and Store.provinces[Store.me.capital]
		if capital then
			CameraController.focusOn(Vector3.new(capital.x, 0, capital.z), 90)
		end
		MapView.recolorAll()
	end
end)

---------------------------------------------------------------------------
-- Interface
---------------------------------------------------------------------------

PanelHost.init(screen)
for _, name in { "Politics", "Agenda", "Research", "Diplomacy", "Trade", "Construction", "Production", "Recruit", "Army", "Air" } do
	PanelHost.register(require(UI.Panels[name]))
end
PanelHost.register(Notifications.logPanel())

TopBar.init(screen)
SelectionPanel.init(screen)
Overlays.init(screen)
Notifications.init(screen)
Lobby.init(screen)
Input.init(screen)

Store.on("reset", function()
	PanelHost.refresh()
end)

loading:Destroy()
