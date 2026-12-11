--[[
	Input: mouse, touch and keyboard controls for the map.

	  left click       select a province (counters select divisions)
	  left drag        box-select your own divisions (Shift adds)
	  right click      move the selected divisions (Shift: waypoint, Ctrl: rail)
	  keys             see Overlays HELP
]]

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Terrain = require(Shared.Data.TerrainTypes)
local Store = require(script.Parent.Store)
local Net = require(script.Parent.Net)
local MapView = require(script.Parent.MapView)
local Units = require(script.Parent.Units)
local CameraController = require(script.Parent.CameraController)
local Kit = require(script.Parent.UI.Kit)
local PanelHost = require(script.Parent.UI.PanelHost)
local TopBar = require(script.Parent.UI.TopBar)
local Lobby = require(script.Parent.UI.Lobby)
local Overlays = require(script.Parent.UI.Overlays)
local SelectionPanel = require(script.Parent.UI.SelectionPanel)

local Input = {}
local T = Kit.Theme

local DRAG_THRESHOLD = 6

local hoverId = nil
local hoverLabel
local dragBox
local dragStart: Vector2? = nil

local KEY_PANELS = {
	[Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5, [Enum.KeyCode.Six] = 6, [Enum.KeyCode.Seven] = 7, [Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9, [Enum.KeyCode.Zero] = 10,
}

local function shiftDown(): boolean
	return UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
end

local function ctrlDown(): boolean
	return UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
end

---------------------------------------------------------------------------
-- Picking provinces
---------------------------------------------------------------------------

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

local function provinceAtRay(ray: Ray): number?
	local folder = MapView.hexFolder()
	if not folder then
		return nil
	end
	rayParams.FilterDescendantsInstances = { folder }
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 2000, rayParams)
	if hit and hit.Instance then
		return hit.Instance:GetAttribute("Province")
	end
	return nil
end

-- viewport coordinates (as GetMouseLocation and WorldToViewportPoint use)
local function provinceAtViewport(pos: Vector2): number?
	return provinceAtRay(workspace.CurrentCamera:ViewportPointToRay(pos.X, pos.Y))
end

-- screen coordinates below the top inset (as input positions use)
local function provinceAtScreen(pos: Vector2): number?
	return provinceAtRay(workspace.CurrentCamera:ScreenPointToRay(pos.X, pos.Y))
end

local function mouseOverGui(pos: Vector2): boolean
	local player = game:GetService("Players").LocalPlayer
	local gui = player:FindFirstChild("PlayerGui")
	if not gui then
		return false
	end
	local inset = game:GetService("GuiService"):GetGuiInset()
	for _, obj in gui:GetGuiObjectsAtPosition(pos.X, pos.Y - inset.Y) do
		if obj.Visible and obj.BackgroundTransparency < 1 and obj:FindFirstAncestorOfClass("ScreenGui") then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Orders
---------------------------------------------------------------------------

local function ownSelected()
	local ids = {}
	for _, id in Store.selection.divisions do
		local d = Store.divisions[id]
		if d and d.nation == Store.myTag then
			table.insert(ids, id)
		end
	end
	return ids
end

local pathsDirty = false
local function refreshPaths()
	pathsDirty = true
end

function Input.moveSelectedTo(provId: number)
	local ids = ownSelected()
	if #ids == 0 then
		return
	end
	Net.command("move", { divisions = ids, target = provId, append = shiftDown(), strat = ctrlDown() })
	task.delay(0.35, refreshPaths)
end

local function selectProvince(provId: number?)
	if provId then
		Store.setSelection({}, provId)
	else
		Store.setSelection({}, nil)
	end
end

local function boxSelect(a: Vector2, b: Vector2)
	local minX, maxX = math.min(a.X, b.X), math.max(a.X, b.X)
	local minY, maxY = math.min(a.Y, b.Y), math.max(a.Y, b.Y)
	local ids = if shiftDown() then table.clone(Store.selection.divisions) else {}
	for _, c in Units.counterScreenPositions() do
		if c.x >= minX and c.x <= maxX and c.y >= minY and c.y <= maxY then
			for _, d in c.group.divisions do
				if not table.find(ids, d.id) then
					table.insert(ids, d.id)
				end
			end
		end
	end
	Store.setSelection(ids, nil)
end

local function focusSelection()
	local sel = Store.selection
	local target = nil
	if #sel.divisions > 0 then
		local d = Store.divisions[sel.divisions[1]]
		target = d and d.location
	elseif sel.province then
		target = sel.province
	elseif Store.me then
		target = Store.me.capital
	end
	local p = target and Store.provinces[target]
	if p then
		CameraController.focusOn(Vector3.new(p.x, 0, p.z))
	end
end

---------------------------------------------------------------------------
-- Hover label
---------------------------------------------------------------------------

local function updateHoverLabel(mouse: Vector2)
	local p = hoverId and Store.provinces[hoverId]
	if not p then
		hoverLabel.Visible = false
		return
	end
	local st = Store.states[p.state]
	local terrain = Terrain[p.terrain]
	local owner = Store.nationName(p.controller)
	local text = string.format("<b>%s</b>  %s\n%s · %s", p.name or ("Province " .. p.id), st and st.name or "",
		owner, terrain and terrain.name or p.terrain)
	if p.owner ~= p.controller then
		text ..= string.format(" · occupied (owner: %s)", Store.nationName(p.owner))
	end
	local n = #Store.divisionsAt(p.id)
	if n > 0 then
		text ..= string.format(" · %d division%s", n, if n == 1 then "" else "s")
	end
	if Store.battles[p.id] then
		text ..= " · battle"
	end
	hoverLabel.Text = text
	hoverLabel.Position = UDim2.fromOffset(mouse.X + 16, mouse.Y + 14)
	hoverLabel.Visible = true
end

---------------------------------------------------------------------------
-- Keys
---------------------------------------------------------------------------

local function onKey(key: Enum.KeyCode)
	local K = Enum.KeyCode
	if key == K.F1 then
		Store.fire("toggleHelp")
	elseif key == K.Tab then
		Store.fire("toggleLobby")
	elseif key == K.Escape then
		if Overlays.helpVisible() then
			Store.fire("toggleHelp")
		elseif Lobby.isVisible() and Store.myTag then
			Lobby.show(false)
		elseif PanelHost.current then
			PanelHost.close()
		else
			Store.setSelection({}, nil)
		end
	elseif KEY_PANELS[key] then
		local m = TopBar.MENU[KEY_PANELS[key]]
		if m then
			PanelHost.toggle(m.id)
		end
	elseif key == K.L then
		PanelHost.toggle("log")
	elseif key == K.M then
		Overlays.cycleMapMode()
	elseif key == K.F then
		focusSelection()
	elseif key == K.Space then
		if Store.isHost() and Store.clock.phase == "running" then
			Net.control("pause")
		end
	elseif key == K.Equals or key == K.KeypadPlus then
		if Store.isHost() then
			Net.control("speed", math.min(#Config.SPEED_SECONDS_PER_HOUR, Store.clock.speed + 1))
		end
	elseif key == K.Minus or key == K.KeypadMinus then
		if Store.isHost() then
			Net.control("speed", math.max(1, Store.clock.speed - 1))
		end
	elseif key == K.H then
		local ids = ownSelected()
		if #ids > 0 then
			Net.command("halt", { divisions = ids })
			task.delay(0.35, refreshPaths)
		end
	elseif key == K.C then
		local ids = ownSelected()
		if #ids > 0 then
			local n = Store.me and #Store.me.armies or 0
			Net.command("createArmy", { divisions = ids, name = string.format("%d. Army", n + 1) })
		end
	elseif key == K.Delete or key == K.Backspace then
		SelectionPanel.requestDisband(ownSelected())
	end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

function Input.init(parent: Instance)
	hoverLabel = Kit.make("TextLabel", {
		Name = "Hover", BackgroundColor3 = T.bg, BackgroundTransparency = 0.1, BorderSizePixel = 0,
		Font = T.font, TextSize = 12, TextColor3 = T.text, RichText = true, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, Visible = false, ZIndex = 20,
		Parent = parent,
	})
	Kit.corner(hoverLabel, 4)
	Kit.padding(hoverLabel, 4, 8)

	dragBox = Kit.make("Frame", {
		Name = "DragBox", BackgroundColor3 = Color3.fromRGB(255, 230, 140), BackgroundTransparency = 0.85,
		BorderSizePixel = 0, Visible = false, ZIndex = 15, Parent = parent,
	})
	Kit.stroke(dragBox, Color3.fromRGB(255, 230, 140), 1)

	-- hover
	local lastHover = 0
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		if now - lastHover < 0.05 then
			return
		end
		lastHover = now
		local mouse = UserInputService:GetMouseLocation()
		local id = nil
		if not UserInputService.TouchEnabled or UserInputService.MouseEnabled then
			if not mouseOverGui(mouse) then
				id = provinceAtViewport(mouse)
			end
		end
		if id ~= hoverId then
			hoverId = id
			MapView.setHover(id)
		end
		updateHoverLabel(mouse)
		if dragStart then
			local a, b = dragStart, mouse
			local dist = (b - a).Magnitude
			dragBox.Visible = dist > DRAG_THRESHOLD
			dragBox.Position = UDim2.fromOffset(math.min(a.X, b.X), math.min(a.Y, b.Y))
			dragBox.Size = UDim2.fromOffset(math.abs(b.X - a.X), math.abs(b.Y - a.Y))
		end
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.Keyboard then
			if processed or UserInputService:GetFocusedTextBox() then
				return
			end
			onKey(input.KeyCode)
			return
		end
		if processed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			local mouse = UserInputService:GetMouseLocation()
			if not mouseOverGui(mouse) then
				dragStart = mouse
			end
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			local mouse = UserInputService:GetMouseLocation()
			local id = if mouseOverGui(mouse) then nil else provinceAtViewport(mouse)
			if id and #ownSelected() > 0 then
				Input.moveSelectedTo(id)
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 or not dragStart then
			return
		end
		local start = dragStart
		dragStart = nil
		dragBox.Visible = false
		local now = UserInputService:GetMouseLocation()
		if (now - start).Magnitude > DRAG_THRESHOLD then
			boxSelect(start, now)
		else
			selectProvince(provinceAtViewport(now))
		end
	end)

	-- touch: tap selects, or issues the pending move order
	UserInputService.TouchTapInWorld:Connect(function(pos, processed)
		if processed then
			return
		end
		local id = provinceAtScreen(pos)
		if SelectionPanel.awaitingMoveTarget then
			SelectionPanel.awaitingMoveTarget = false
			if id then
				Input.moveSelectedTo(id)
			end
			SelectionPanel.refresh()
			return
		end
		selectProvince(id)
	end)

	-- planned routes of the selected divisions
	Store.on("selection", refreshPaths)
	local lastDivisions = 0
	Store.on("divisions", function()
		if os.clock() - lastDivisions > 1 then
			lastDivisions = os.clock()
			refreshPaths()
		end
	end)
	Store.on("reset", function()
		MapView.drawPaths({})
	end)
	local busy = false
	RunService.Heartbeat:Connect(function()
		if not pathsDirty or busy then
			return
		end
		pathsDirty = false
		local ids = ownSelected()
		if #ids == 0 then
			MapView.drawPaths({})
			return
		end
		busy = true
		task.spawn(function()
			local paths = Net.query("paths", ids)
			busy = false
			MapView.drawPaths(paths or {})
		end)
	end)
end

return Input
