--[[
	Headless smoke test of the whole game: runs the real server script and the
	real client (map, units, every UI panel, input) together in Lune, against
	a place built by Rojo, with Roblox services mocked.

	Property names and enum values are checked by Lune's Roblox library, so a
	misspelled property or a bad value fails here instead of in Studio.

	  rojo build default.project.json -o build/WarHeart.rbxlx
	  lune run tests/clientsmoke.luau [build/WarHeart.rbxlx] [days]
]]

local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")
local process = require("@lune/process")

local placePath = process.args[1] or "build/WarHeart.rbxlx"
local campaignDays = tonumber(process.args[2]) or 120

local Instance, Enum = roblox.Instance, roblox.Enum
local Vector2, Vector3 = roblox.Vector2, roblox.Vector3

---------------------------------------------------------------------------
-- Error collection and a simulated clock
---------------------------------------------------------------------------

local problems = {}
local function problem(kind: string, msg: string)
	table.insert(problems, kind .. ": " .. msg)
	print("!! " .. kind .. ": " .. msg)
end

local now = 0
local fakeOs = setmetatable({
	clock = function()
		return now
	end,
}, { __index = os })

local function fakeWarn(...)
	local parts = {}
	for i = 1, select("#", ...) do
		table.insert(parts, tostring((select(i, ...))))
	end
	problem("warn", table.concat(parts, " "))
end

local function traceback(err)
	return tostring(err) .. "\n" .. debug.traceback(nil, 2)
end

---------------------------------------------------------------------------
-- Signals
---------------------------------------------------------------------------

local Signal = {}
Signal.__index = Signal

function Signal.new(name: string?)
	return setmetatable({ name = name or "?", handlers = {}, waiting = {} }, Signal)
end

function Signal:Connect(fn)
	local entry = { fn = fn }
	local conn = { Connected = true }
	function conn.Disconnect()
		conn.Connected = false
		local i = table.find(self.handlers, entry)
		if i then
			table.remove(self.handlers, i)
		end
	end
	entry.conn = conn
	table.insert(self.handlers, entry)
	return conn
end

function Signal:Once(fn)
	local conn
	conn = self:Connect(function(...)
		conn.Disconnect()
		fn(...)
	end)
	return conn
end

function Signal:Wait()
	table.insert(self.waiting, coroutine.running())
	return coroutine.yield()
end

function Signal:Fire(...)
	local args = table.pack(...)
	for _, entry in table.clone(self.handlers) do
		if entry.conn.Connected then
			task.spawn(function()
				local ok, err = xpcall(entry.fn, traceback, table.unpack(args, 1, args.n))
				if not ok then
					problem("error in " .. self.name .. " handler", tostring(err))
				end
			end)
		end
	end
	local waiting = self.waiting
	self.waiting = {}
	for _, thread in waiting do
		task.spawn(thread, table.unpack(args, 1, args.n))
	end
end

-- per-instance signals, created on first use
local instanceSignals = {}
local function signalOf(inst, name: string)
	local map = instanceSignals[inst]
	if not map then
		map = {}
		instanceSignals[inst] = map
	end
	if not map[name] then
		map[name] = Signal.new(inst.ClassName .. "." .. name)
	end
	return map[name]
end

local function events(className: string, names: { string })
	for _, name in names do
		roblox.implementProperty(className, name, function(inst)
			return signalOf(inst, name)
		end)
	end
end

events("Instance", { "Changed", "ChildAdded", "ChildRemoved", "Destroying", "AncestryChanged" })
events("GuiObject", { "MouseEnter", "MouseLeave", "MouseMoved", "InputBegan", "InputEnded", "InputChanged" })
events("GuiButton", { "MouseButton1Click", "MouseButton2Click", "MouseButton1Down", "MouseButton1Up", "Activated" })
events("TextBox", { "FocusLost", "Focused" })
events("RemoteEvent", { "OnServerEvent", "OnClientEvent" })
events("Players", { "PlayerAdded", "PlayerRemoving" })
events("Player", { "CharacterAdded" })
events("RunService", { "Heartbeat", "RenderStepped", "Stepped" })
events("UserInputService", {
	"InputBegan", "InputEnded", "InputChanged", "TouchTapInWorld", "TouchPan", "TouchPinch", "TouchStarted",
	"TouchEnded", "TouchMoved", "LastInputTypeChanged",
})

roblox.implementMethod("Instance", "GetPropertyChangedSignal", function(inst, prop: string)
	return signalOf(inst, "prop:" .. prop)
end)

roblox.implementMethod("Instance", "WaitForChild", function(inst, name: string, timeout: number?)
	for _ = 1, 300 do
		local child = inst:FindFirstChild(name)
		if child then
			return child
		end
		task.wait(0.01)
	end
	if timeout then
		return nil
	end
	problem("infinite yield", inst:GetFullName() .. ":WaitForChild(\"" .. name .. "\")")
	return nil
end)

---------------------------------------------------------------------------
-- Remotes (one server, one client, same process)
---------------------------------------------------------------------------

-- Copies a value the way a remote would, and reports what Roblox would mangle.
local function remoteCopy(v, path: string)
	local t = typeof(v)
	if t == "function" or t == "thread" then
		problem("remote", "cannot send a " .. t .. " at " .. path)
		return nil
	elseif t ~= "table" then
		return v
	end
	local n = #v
	local hasArray = n > 0
	local out = {}
	for k, val in v do
		if type(k) == "number" then
			if not hasArray or k ~= math.floor(k) or k < 1 or k > n then
				problem("remote", "non-sequential number key " .. tostring(k) .. " at " .. path)
			end
		elseif type(k) == "string" then
			if hasArray then
				problem("remote", "mixed table (array + key '" .. k .. "') at " .. path)
			end
		else
			problem("remote", "unsupported key type " .. typeof(k) .. " at " .. path)
		end
		out[k] = remoteCopy(val, path .. "." .. tostring(k))
	end
	return out
end

local function copyArgs(path: string, ...)
	local args = table.pack(...)
	for i = 1, args.n do
		args[i] = remoteCopy(args[i], path .. "[" .. i .. "]")
	end
	return args
end

local localPlayer -- set below

roblox.implementMethod("RemoteEvent", "FireServer", function(inst, ...)
	local args = copyArgs(inst.Name .. ":FireServer", ...)
	signalOf(inst, "OnServerEvent"):Fire(localPlayer, table.unpack(args, 1, args.n))
end)
roblox.implementMethod("RemoteEvent", "FireClient", function(inst, player, ...)
	assert(player == localPlayer, "FireClient to an unknown player")
	local args = copyArgs(inst.Name .. ":FireClient", ...)
	signalOf(inst, "OnClientEvent"):Fire(table.unpack(args, 1, args.n))
end)
roblox.implementMethod("RemoteEvent", "FireAllClients", function(inst, ...)
	local args = copyArgs(inst.Name .. ":FireAllClients", ...)
	signalOf(inst, "OnClientEvent"):Fire(table.unpack(args, 1, args.n))
end)

local invokeHandlers = {}
roblox.implementProperty("RemoteFunction", "OnServerInvoke", function(inst)
	return invokeHandlers[inst]
end, function(inst, fn)
	invokeHandlers[inst] = fn
end)
roblox.implementMethod("RemoteFunction", "InvokeServer", function(inst, ...)
	local handler = invokeHandlers[inst]
	if not handler then
		error("no OnServerInvoke")
	end
	local args = copyArgs(inst.Name .. ":InvokeServer", ...)
	local result = handler(localPlayer, table.unpack(args, 1, args.n))
	return remoteCopy(result, inst.Name .. " result")
end)

---------------------------------------------------------------------------
-- Services and engine behaviour
---------------------------------------------------------------------------

roblox.implementMethod("Players", "GetPlayers", function(inst)
	local out = {}
	for _, c in inst:GetChildren() do
		if c:IsA("Player") then
			table.insert(out, c)
		end
	end
	return out
end)
roblox.implementMethod("Players", "GetPlayerByUserId", function(inst, id)
	for _, c in inst:GetChildren() do
		if c:IsA("Player") and c.UserId == id then
			return c
		end
	end
	return nil
end)
roblox.implementMethod("Player", "Kick", function(_inst, msg)
	problem("kick", tostring(msg))
end)

local renderSteps = {}
roblox.implementMethod("RunService", "BindToRenderStep", function(_inst, name, priority, fn)
	renderSteps[name] = { priority = priority, fn = fn }
end)
roblox.implementMethod("RunService", "UnbindFromRenderStep", function(_inst, name)
	renderSteps[name] = nil
end)
roblox.implementMethod("RunService", "IsClient", function()
	return true
end)
roblox.implementMethod("RunService", "IsServer", function()
	return true
end)
roblox.implementMethod("RunService", "IsStudio", function()
	return true
end)

local keysDown = {}
local mouseLocation = Vector2.new(640, 400)
local focusedBox = nil
roblox.implementMethod("UserInputService", "IsKeyDown", function(_inst, key)
	return keysDown[key] == true
end)
roblox.implementMethod("UserInputService", "GetMouseLocation", function()
	return mouseLocation
end)
roblox.implementMethod("UserInputService", "GetFocusedTextBox", function()
	return focusedBox
end)
roblox.implementMethod("TextBox", "CaptureFocus", function(inst)
	focusedBox = inst
end)
roblox.implementMethod("TextBox", "ReleaseFocus", function(inst)
	if focusedBox == inst then
		focusedBox = nil
	end
	signalOf(inst, "FocusLost"):Fire(true)
end)
roblox.implementMethod("TextBox", "IsFocused", function(inst)
	return focusedBox == inst
end)

roblox.implementMethod("TweenService", "Create", function(_inst, target, _info, goals)
	local completed = Signal.new("Tween.Completed")
	local tween = { Completed = completed }
	function tween.Play()
		task.defer(function()
			if target.Parent ~= nil or true then
				for k, v in goals do
					target[k] = v
				end
			end
			completed:Fire(Enum.PlaybackState.Completed)
		end)
	end
	function tween.Cancel() end
	function tween.Pause() end
	return tween
end)

roblox.implementMethod("StarterGui", "SetCoreGuiEnabled", function() end)
roblox.implementMethod("StarterGui", "SetCore", function() end)
roblox.implementMethod("GuiService", "GetGuiInset", function()
	return Vector2.new(0, 36), Vector2.new(0, 0)
end)
roblox.implementMethod("BasePlayerGui", "GetGuiObjectsAtPosition", function()
	return {}
end)

local VIEWPORT = Vector2.new(1280, 720)
roblox.implementMethod("Camera", "ViewportPointToRay", function(cam, x, y)
	return roblox.Ray.new(cam.CFrame.Position, Vector3.new((x - 640) / 640, -1, (y - 360) / 360).Unit)
end)
roblox.implementMethod("Camera", "ScreenPointToRay", function(cam, x, y)
	return roblox.Ray.new(cam.CFrame.Position, Vector3.new((x - 640) / 640, -1, (y - 324) / 360).Unit)
end)
roblox.implementMethod("Camera", "WorldToViewportPoint", function(cam, pos)
	local rel = pos - cam.CFrame.Position
	return Vector3.new(640 + rel.X * 4, 360 + rel.Z * 4, rel.Magnitude), true
end)

-- Rays hit the province whose hex part is nearest to the ray's ground point.
local hexIndex = nil
roblox.implementMethod("WorldRoot", "Raycast", function(_inst, origin, direction, params)
	local folder = params and params.FilterDescendantsInstances and params.FilterDescendantsInstances[1]
	if not folder then
		return nil
	end
	if not hexIndex or hexIndex.folder ~= folder then
		hexIndex = { folder = folder, parts = folder:GetChildren() }
	end
	if direction.Y >= 0 then
		return nil
	end
	local t = -origin.Y / direction.Y
	local ground = origin + direction * t
	local best, bestD = nil, 6
	for _, part in hexIndex.parts do
		local p = part.CFrame.Position
		local d = (Vector3.new(p.X, 0, p.Z) - Vector3.new(ground.X, 0, ground.Z)).Magnitude
		if d < bestD then
			best, bestD = part, d
		end
	end
	if best then
		return { Instance = best, Position = ground, Normal = Vector3.yAxis }
	end
	return nil
end)

local TweenInfoMock = {
	new = function(...)
		return { args = table.pack(...) }
	end,
}
local RaycastParamsMock = {
	new = function()
		return { FilterType = Enum.RaycastFilterType.Exclude, FilterDescendantsInstances = {} }
	end,
}

---------------------------------------------------------------------------
-- The place
---------------------------------------------------------------------------

if not fs.isFile(placePath) then
	print("Build the place first: rojo build default.project.json -o " .. placePath)
	process.exit(2)
end
local game = roblox.deserializePlace(fs.readFile(placePath))
local workspace = game:GetService("Workspace")
-- Lune keeps read-only engine properties as plain values: set them up front.
local camera = Instance.new("Camera")
camera.ViewportSize = VIEWPORT
camera.Parent = workspace
workspace.CurrentCamera = camera

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

localPlayer = Instance.new("Player")
localPlayer.Name = "Tester"
localPlayer.DisplayName = "Tester"
localPlayer.UserId = 1001
Players.LocalPlayer = localPlayer
UserInputService.TouchEnabled = false
UserInputService.MouseEnabled = true
UserInputService.KeyboardEnabled = true

-- Instance.new for scripts: give GUI objects the layout values the engine
-- would compute.
local InstanceMock = {
	new = function(className: string, parent)
		local inst = Instance.new(className)
		if inst:IsA("GuiBase2d") then
			inst.AbsoluteSize = Vector2.new(200, 40)
			inst.AbsolutePosition = Vector2.zero
		end
		if parent then
			inst.Parent = parent
		end
		return inst
	end,
}
local playerGui = Instance.new("PlayerGui")
playerGui.Parent = localPlayer
localPlayer.Parent = Players

local moduleCache = {}
local runScript

local function scriptEnv(inst)
	return {
		script = inst,
		game = game,
		workspace = workspace,
		Instance = InstanceMock,
		Enum = Enum,
		Vector2 = Vector2,
		Vector3 = Vector3,
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		UDim = roblox.UDim,
		UDim2 = roblox.UDim2,
		Ray = roblox.Ray,
		Rect = roblox.Rect,
		NumberRange = roblox.NumberRange,
		NumberSequence = roblox.NumberSequence,
		NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
		ColorSequence = roblox.ColorSequence,
		ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		BrickColor = roblox.BrickColor,
		Font = roblox.Font,
		TweenInfo = TweenInfoMock,
		RaycastParams = RaycastParamsMock,
		task = task,
		os = fakeOs,
		warn = fakeWarn,
		require = function(target)
			if typeof(target) == "Instance" and target:IsA("ModuleScript") then
				return runScript(target)
			end
			error("require of a non-ModuleScript: " .. tostring(target))
		end,
	}
end

runScript = function(inst)
	local key = inst:GetFullName()
	if inst:IsA("ModuleScript") and moduleCache[key] ~= nil then
		return moduleCache[key]
	end
	local chunk = luau.load(inst.Source, { debugName = key, environment = scriptEnv(inst) })
	local result = chunk()
	if inst:IsA("ModuleScript") then
		moduleCache[key] = result
	end
	return result
end

local function client(path: string)
	local inst = game:GetService("StarterPlayer").StarterPlayerScripts.WarHeartClient
	for part in string.gmatch(path, "[^%.]+") do
		inst = inst[part]
	end
	return runScript(inst)
end

---------------------------------------------------------------------------
-- Driving frames and input
---------------------------------------------------------------------------

local function frame(dt: number?)
	dt = dt or 1 / 30
	now += dt
	signalOf(RunService, "Stepped"):Fire(now, dt)
	signalOf(RunService, "Heartbeat"):Fire(dt)
	local steps = {}
	for _, s in renderSteps do
		table.insert(steps, s)
	end
	table.sort(steps, function(a, b)
		return a.priority < b.priority
	end)
	for _, s in steps do
		local ok, err = xpcall(s.fn, traceback, dt)
		if not ok then
			problem("render step", tostring(err))
		end
	end
	signalOf(RunService, "RenderStepped"):Fire(dt)
	task.wait()
end

local function frames(n: number, dt: number?)
	for _ = 1, n do
		frame(dt)
	end
end

local function key(code)
	local input = { UserInputType = Enum.UserInputType.Keyboard, KeyCode = code, Position = Vector3.zero }
	keysDown[code] = true
	signalOf(UserInputService, "InputBegan"):Fire(input, false)
	frame()
	keysDown[code] = nil
	signalOf(UserInputService, "InputEnded"):Fire(input, false)
	frame()
end

local function mouse(button, at: Vector2, release: Vector2?)
	mouseLocation = at
	local input = { UserInputType = button, Position = Vector3.new(at.X, at.Y - 36, 0) }
	signalOf(UserInputService, "InputBegan"):Fire(input, false)
	frame()
	mouseLocation = release or at
	frame()
	signalOf(UserInputService, "InputEnded"):Fire(input, false)
	frame()
end

local function buttonsUnder(root)
	local out = {}
	if not root then
		return out
	end
	for _, d in root:GetDescendants() do
		if d:IsA("GuiButton") then
			table.insert(out, d)
		end
	end
	return out
end

-- Destroyed instances lose their connections in Roblox, so stop firing once
-- the button has left the tree.
-- Position of an object in the tree by child order, stable across rebuilds.
local function indexPath(inst): string
	local parts = {}
	while inst and inst.Parent do
		table.insert(parts, 1, tostring(table.find(inst.Parent:GetChildren(), inst)))
		inst = inst.Parent
	end
	return table.concat(parts, "/")
end

local function click(button)
	for _, name in { "MouseEnter", "MouseButton1Click", "Activated", "MouseLeave" } do
		if button.Parent == nil then
			return
		end
		signalOf(button, name):Fire()
	end
end

-- Clicks up to `limit` buttons under a root, re-reading the root after every
-- click since panels rebuild. Buttons whose text matches `skip` are left alone.
local function clickAround(getRoot, limit: number, skip: { string }?)
	local clicked = 0
	local seen = {}
	for _ = 1, limit do
		frames(14) -- let the panel rebuild
		local target = nil
		for _, b in buttonsUnder(getRoot()) do
			local text = if b:IsA("TextButton") then b.Text else b.Name
			local id = indexPath(b) .. "|" .. text
			local skipped = false
			for _, s in skip or {} do
				if string.find(string.lower(text), s, 1, true) then
					skipped = true
				end
			end
			if not skipped and not seen[id] and b.Visible then
				target = b
				seen[id] = true
				break
			end
		end
		if not target then
			break
		end
		click(target)
		clicked += 1
	end
	return clicked
end

---------------------------------------------------------------------------
-- The test
---------------------------------------------------------------------------

local t0 = os.clock()
print("Starting server...")
task.spawn(function()
	local ok, err = xpcall(runScript, traceback, game:GetService("ServerScriptService").WarHeartServer)
	if not ok then
		problem("server script", tostring(err))
	end
end)
frames(2)
signalOf(Players, "PlayerAdded"):Fire(localPlayer)
frames(2)

print("Starting client...")
local clientDone = false
task.spawn(function()
	local ok, err = xpcall(runScript, traceback, game:GetService("StarterPlayer").StarterPlayerScripts.WarHeartClient)
	if not ok then
		problem("client script", tostring(err))
	end
	clientDone = true
end)
for _ = 1, 200 do
	if clientDone then
		break
	end
	frame()
end
assert(clientDone, "client never finished starting")

local Store = client("Store")
local Net = client("Net")
local PanelHost = client("UI.PanelHost")
local Overlays = client("UI.Overlays")
local Lobby = client("UI.Lobby")
local ui = playerGui:FindFirstChild("WarHeartUI")
assert(ui, "no WarHeartUI ScreenGui")
assert(Store.ready, "store not ready")
print(string.format("Client ready: %d provinces, %d map parts, %d GUI objects (%.1fs)",
	(function()
		local n = 0
		for _ in Store.provinces do
			n += 1
		end
		return n
	end)(), #workspace.WarHeartMap.Provinces:GetChildren(), #ui:GetDescendants(), os.clock() - t0))
assert(Lobby.isVisible(), "lobby should open for a player without a nation")

-- Lobby: try its buttons (not leaving, the host-only reset or start yet)
local lobbyClicks = clickAround(function()
	return ui:FindFirstChild("Lobby")
end, 20, { "leave", "new map", "start" })
print("lobby buttons clicked: " .. lobbyClicks)

local tag = Store.myTag or "VAL"
if Store.myTag ~= tag then
	Net.control("pick", tag)
	frames(10)
end
assert(Store.myTag == tag and Store.me, "could not take a nation")
print("Playing as " .. tag .. ": " .. Store.me.name)
Net.control("start")
frames(10)
assert(Store.clock.phase == "running", "campaign did not start (phase " .. tostring(Store.clock.phase) .. ")")
Lobby.show(false)
Net.control("speed", 5)
Net.control("pause", false)
frames(30)

-- Keys
local K = Enum.KeyCode
for _, code in { K.F1, K.F1, K.Tab, K.Tab, K.M, K.M, K.M, K.M, K.M, K.M, K.M, K.L, K.L, K.F, K.Escape, K.Minus, K.Equals } do
	key(code)
end

-- Every menu panel: open it and press its buttons
for _, id in table.clone(PanelHost.order) do
	PanelHost.open(id)
	frames(15)
	local n = clickAround(function()
		return ui:FindFirstChild("MenuPanel")
	end, 60, { "disband", "leave", "restart" })
	print(string.format("panel %-12s %2d buttons clicked", id, n))
end
PanelHost.close()

-- Map modes
for _, b in buttonsUnder(ui:FindFirstChild("MapModes")) do
	click(b)
	frames(10)
end
Overlays.setMapMode("political")

-- Selecting divisions and giving orders
local mine = Store.myDivisions()
print("own divisions: " .. #mine)
assert(#mine > 0, "no divisions")
local ids = {}
for i = 1, math.min(6, #mine) do
	table.insert(ids, mine[i].id)
end
Store.setSelection({ ids[1] }, nil)
frames(20)
Store.setSelection(ids, nil)
frames(20)
local capital = Store.provinces[Store.me.capital]
local nb = capital.neighbors[1]
Net.command("move", { divisions = ids, target = nb })
frames(30)
clickAround(function()
	return ui:FindFirstChild("Selection")
end, 6, { "disband" })
key(K.H)
key(K.C)

-- Mouse: click a province, drag a box, right-click a move
mouse(Enum.UserInputType.MouseButton1, Vector2.new(640, 400))
mouse(Enum.UserInputType.MouseButton1, Vector2.new(100, 100), Vector2.new(1200, 700))
Store.setSelection(ids, nil)
frames(5)
mouse(Enum.UserInputType.MouseButton2, Vector2.new(660, 380))
Store.setSelection({}, Store.me.capital)
frames(20)
clickAround(function()
	return ui:FindFirstChild("Selection")
end, 3)

-- Let the campaign run with the client watching, panels open
print(string.format("Running %d days...", campaignDays))
local startDay = Store.clock.day
local t1 = os.clock()
local panelCycle = table.clone(PanelHost.order)
local p = 0
while Store.clock.day - startDay < campaignDays and not Store.gameOver do
	frames(30)
	p += 1
	if p % 10 == 0 then
		PanelHost.open(panelCycle[(p // 10) % #panelCycle + 1])
	end
	if p % 25 == 0 then
		local own = Store.myDivisions()
		if #own > 0 then
			Store.setSelection({ own[1].id }, nil)
		end
	end
	if Store.clock.paused then
		Net.control("pause", false)
	end
end
print(string.format("Reached day %d (%.1fs real); %d divisions known, %d battles, %d wars",
	Store.clock.day, os.clock() - t1, (function()
		local n = 0
		for _ in Store.divisions do
			n += 1
		end
		return n
	end)(), (function()
		local n = 0
		for _ in Store.battles do
			n += 1
		end
		return n
	end)(), #Store.wars))

if Store.gameOver then
	local g = Store.gameOver
	local members = {}
	for _, n in Store.nations do
		if n.faction and n.faction ~= 0 then
			table.insert(members, n.tag .. "(f" .. n.faction .. ")")
		end
	end
	print(string.format("Campaign ended on day %d: %s, %s with %.0f%%; alliance members: %s", Store.clock.day,
		g.reason, g.winner, (g.share or 0) * 100, table.concat(members, " ")))
end

-- Game over screen (local only)
Store.gameOver = {
	reason = "time", winner = "Test Alliance", share = 0.5, day = Store.clock.day,
	ranking = { { tag = tag, name = Store.me.name, vp = 10, eliminated = false } },
}
Store.fire("global")
frames(5)
assert(ui.GameOver.Visible, "game-over screen did not show")
Store.gameOver = false

-- A new campaign rebuilds the map
print("Restarting with a new map...")
Net.control("restart", 4242)
frames(40)
assert(Store.static and Store.static.seed == 4242, "restart did not deliver the new map")
assert(Store.myTag == tag, "player lost their nation on restart")
frames(20)

print(string.format("\n%d problem(s) in %.1fs", #problems, os.clock() - t0))
for i, p in problems do
	if i > 40 then
		print("...")
		break
	end
	print(" - " .. string.sub(p, 1, 600))
end
process.exit(if #problems == 0 then 0 else 1)
