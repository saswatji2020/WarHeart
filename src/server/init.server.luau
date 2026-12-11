--[[
	WarHeart server

	Owns the authoritative world, runs the campaign clock, validates player
	commands and streams the state to clients.

	Remotes (ReplicatedStorage.WarHeartRemotes):
	  Command  (RemoteEvent, client -> server)   name, args
	  Control  (RemoteEvent, client -> server)   action, value   (lobby, speed, pause, ...)
	  Update   (RemoteEvent, server -> client)   kind, payload
	  Query    (RemoteFunction)                  kind, arg -> result
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Simulation = require(Shared.Sim.Simulation)
local Commands = require(Shared.Sim.Commands)
local Views = require(Shared.Sim.Views)
local Events = require(Shared.Sim.Events)
local Relations = require(Shared.Sim.Relations)

Players.CharacterAutoLoads = false

---------------------------------------------------------------------------
-- Remotes
---------------------------------------------------------------------------

local remotes = Instance.new("Folder")
remotes.Name = "WarHeartRemotes"
local CommandRemote = Instance.new("RemoteEvent")
CommandRemote.Name = "Command"
CommandRemote.Parent = remotes
local ControlRemote = Instance.new("RemoteEvent")
ControlRemote.Name = "Control"
ControlRemote.Parent = remotes
local UpdateRemote = Instance.new("RemoteEvent")
UpdateRemote.Name = "Update"
UpdateRemote.Parent = remotes
local QueryRemote = Instance.new("RemoteFunction")
QueryRemote.Name = "Query"
QueryRemote.Parent = remotes
remotes.Parent = ReplicatedStorage

---------------------------------------------------------------------------
-- Session state
---------------------------------------------------------------------------

local NET_TICK = 0.25 -- seconds between division/province deltas
local GLOBAL_TICK = 1.0 -- seconds between nation/war summaries
local DETAIL_MIN_INTERVAL = 0.5 -- seconds between own-nation refreshes per player
local COMMANDS_PER_SECOND = 20

local world
local net
local static
local phase = "lobby" -- lobby | running | over
local hostId: number? = nil
local speed = Config.DEFAULT_SPEED
local paused = true
local accumulator = 0
local seed = Config.MAP_SEED
local deltaSeq = 0 -- lets clients drop deltas older than their snapshot

local assignments: { [number]: string } = {} -- userId -> nation tag
local joinOrder: { number } = {}
local detailDirty: { [number]: boolean } = {}
local detailSent: { [number]: number } = {}
local commandBudget: { [number]: { count: number, window: number } } = {}

local function newCampaign(newSeed: number?)
	seed = newSeed or seed
	world = Simulation.newWorld(seed)
	net = Views.newNetState()
	static = Views.static(world)
	Views.delta(world, net, true) -- prime the cache
	accumulator = 0
	paused = true
	phase = "lobby"
end

local function tagOf(player: Player): string?
	return assignments[player.UserId]
end

local function sessionPayload()
	local list = {}
	for _, userId in joinOrder do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			table.insert(list, {
				userId = userId,
				name = player.DisplayName,
				tag = assignments[userId] or false,
			})
		end
	end
	return {
		phase = phase,
		hostId = hostId or 0,
		players = list,
		speed = speed,
		paused = paused,
		seed = seed,
	}
end

local function clockPayload()
	return { day = world.day, hour = world.hour, speed = speed, paused = paused, phase = phase }
end

local function broadcastSession()
	UpdateRemote:FireAllClients("session", sessionPayload())
	UpdateRemote:FireAllClients("clock", clockPayload())
end

local function notify(player: Player, kind: string, title: string, text: string?)
	UpdateRemote:FireClient(player, "events", { { kind = kind, title = title, text = text or "", day = world.day } })
end

local function markAllDetailsDirty()
	for userId in assignments do
		detailDirty[userId] = true
	end
end

---------------------------------------------------------------------------
-- Nation assignment
---------------------------------------------------------------------------

local function releaseNation(userId: number)
	local tag = assignments[userId]
	if not tag then
		return
	end
	assignments[userId] = nil
	local nation = world.nations[tag]
	if nation then
		nation.isPlayer = false
		nation.playerName = nil
		-- pending requests are now answered by the AI
		nation.pendingInvites = {}
		nation.pendingJoinRequests = {}
		nation.pendingAccessRequests = {}
	end
end

local function takeNation(player: Player, tag: string): (boolean, string?)
	if type(tag) ~= "string" then
		return false, "Invalid nation"
	end
	local nation = world.nations[tag]
	if not nation then
		return false, "Invalid nation"
	end
	if nation.eliminated then
		return false, nation.name .. " no longer exists"
	end
	for userId, t in assignments do
		if t == tag and userId ~= player.UserId then
			return false, nation.name .. " is already led by another player"
		end
	end
	releaseNation(player.UserId)
	assignments[player.UserId] = tag
	nation.isPlayer = true
	nation.playerName = player.DisplayName
	detailDirty[player.UserId] = true
	return true
end

local function pickHost()
	hostId = nil
	for _, userId in joinOrder do
		if Players:GetPlayerByUserId(userId) then
			hostId = userId
			return
		end
	end
end

---------------------------------------------------------------------------
-- Sending state
---------------------------------------------------------------------------

local function sendNationDetail(player: Player)
	local tag = tagOf(player)
	if not tag then
		UpdateRemote:FireClient(player, "nation", false)
		return
	end
	local ok, view = pcall(Views.nationDetail, world, tag)
	if ok then
		UpdateRemote:FireClient(player, "nation", view or false)
	else
		warn("[WarHeart] nation view failed: " .. tostring(view))
	end
	detailDirty[player.UserId] = false
	detailSent[player.UserId] = os.clock()
end

local function routeEvents()
	local events = Events.drain(world)
	if #events == 0 then
		return
	end
	local public = {}
	local private: { [string]: { any } } = {}
	for _, e in events do
		local item = { kind = e.kind, title = e.title, text = e.text, day = e.day }
		if e.tag == nil then
			table.insert(public, item)
		else
			private[e.tag] = private[e.tag] or {}
			table.insert(private[e.tag], item)
		end
	end
	if #public > 0 then
		UpdateRemote:FireAllClients("events", public)
	end
	for _, player in Players:GetPlayers() do
		local tag = tagOf(player)
		if tag and private[tag] then
			UpdateRemote:FireClient(player, "events", private[tag])
			detailDirty[player.UserId] = true
		end
	end
end

---------------------------------------------------------------------------
-- Commands and controls
---------------------------------------------------------------------------

local function allowCommand(player: Player): boolean
	local now = os.clock()
	local b = commandBudget[player.UserId]
	if not b or now - b.window >= 1 then
		b = { count = 0, window = now }
		commandBudget[player.UserId] = b
	end
	b.count += 1
	return b.count <= COMMANDS_PER_SECOND
end

CommandRemote.OnServerEvent:Connect(function(player: Player, name, args)
	if type(name) ~= "string" or #name > 40 then
		return
	end
	if not allowCommand(player) then
		return
	end
	local tag = tagOf(player)
	if not tag then
		notify(player, "warning", "No nation", "Choose a nation first.")
		return
	end
	if phase == "over" then
		notify(player, "warning", "Campaign over", "Start a new campaign to keep playing.")
		return
	end
	if type(args) ~= "table" then
		args = {}
	end
	local ok, err = Commands.execute(world, tag, name, args)
	if not ok then
		notify(player, "warning", "Order refused", err or "That order could not be carried out.")
	end
	detailDirty[player.UserId] = true
	-- diplomacy can change what everyone sees
	if name == "declareWar" or name == "createFaction" or name == "invite" or name == "respondInvite"
		or name == "respondJoin" or name == "leaveFaction" or name == "guarantee" or name == "intervene" then
		markAllDetailsDirty()
	end
	routeEvents()
end)

local function isHost(player: Player): boolean
	return hostId == player.UserId
end

ControlRemote.OnServerEvent:Connect(function(player: Player, action, value)
	if type(action) ~= "string" or not allowCommand(player) then
		return
	end
	if action == "pick" then
		if type(value) == "string" and value == "" then
			releaseNation(player.UserId)
			broadcastSession()
			sendNationDetail(player)
			return
		end
		local ok, err = takeNation(player, value)
		if not ok then
			notify(player, "warning", "Cannot lead that nation", err)
		end
		broadcastSession()
		sendNationDetail(player)
		UpdateRemote:FireAllClients("global", Views.global(world))
	elseif action == "start" then
		if not isHost(player) then
			return notify(player, "warning", "Host only", "Only the host can start the campaign.")
		end
		if phase == "lobby" then
			phase = "running"
			paused = false
			broadcastSession()
		end
	elseif action == "pause" then
		if not isHost(player) then
			return notify(player, "warning", "Host only", "Only the host controls time.")
		end
		if phase == "running" then
			paused = if type(value) == "boolean" then value else not paused
			broadcastSession()
		end
	elseif action == "speed" then
		if not isHost(player) then
			return notify(player, "warning", "Host only", "Only the host controls time.")
		end
		if type(value) == "number" and value % 1 == 0 and value >= 1 and value <= #Config.SPEED_SECONDS_PER_HOUR then
			speed = value
			broadcastSession()
		end
	elseif action == "restart" then
		if not isHost(player) then
			return notify(player, "warning", "Host only", "Only the host can restart the campaign.")
		end
		local newSeed = if type(value) == "number" and value % 1 == 0 and value > 0 and value < 2 ^ 31
			then value
			else math.random(1, 999999)
		newCampaign(newSeed)
		-- keep everyone on the nation they had
		local previous = table.clone(assignments)
		assignments = {}
		for userId, tag in previous do
			local p = Players:GetPlayerByUserId(userId)
			if p then
				takeNation(p, tag)
			end
		end
		UpdateRemote:FireAllClients("reset", nil)
		local full = Views.fullSnapshot(world)
		full.seq = deltaSeq
		for _, p in Players:GetPlayers() do
			UpdateRemote:FireClient(p, "static", static)
			UpdateRemote:FireClient(p, "delta", full)
			sendNationDetail(p)
		end
		UpdateRemote:FireAllClients("global", Views.global(world))
		broadcastSession()
	end
end)

QueryRemote.OnServerInvoke = function(player: Player, kind, arg)
	if type(kind) ~= "string" then
		return nil
	end
	if kind == "snapshot" then
		local full = Views.fullSnapshot(world)
		full.seq = deltaSeq
		return {
			static = static,
			delta = full,
			global = Views.global(world),
			session = sessionPayload(),
			clock = clockPayload(),
			nation = (function()
				local tag = tagOf(player)
				return if tag then Views.nationDetail(world, tag) else false
			end)(),
			userId = player.UserId,
		}
	elseif kind == "division" then
		local tag = tagOf(player) or ""
		if type(arg) ~= "number" then
			return nil
		end
		return Views.divisionDetail(world, tag, arg)
	elseif kind == "paths" then
		-- planned routes of the player's own divisions (others stay hidden)
		local tag = tagOf(player)
		if not tag or type(arg) ~= "table" then
			return nil
		end
		local out = {}
		for i, id in arg do
			if i > 60 then
				break
			end
			local d = type(id) == "number" and world.divisions[id]
			if d and d.nation == tag then
				out[tostring(id)] = table.clone(d.path)
			end
		end
		return out
	elseif kind == "supply" then
		local tag = tagOf(player)
		if not tag then
			return nil
		end
		return Views.supplyMap(world, tag)
	elseif kind == "province" then
		if type(arg) ~= "number" or not world.map.provinces[arg] then
			return nil
		end
		local p = world.map.provinces[arg]
		local st = world.map.states[p.state]
		local tag = tagOf(player)
		return {
			id = p.id,
			owner = p.owner,
			controller = p.controller,
			fort = p.fort,
			terrain = p.terrain,
			vp = p.vp,
			state = st.id,
			stateName = st.name,
			infra = st.infra,
			civ = st.civ,
			mil = st.mil,
			refinery = st.refinery,
			slots = st.slots,
			pop = st.pop,
			resources = { steel = st.resources.steel, oil = st.resources.oil, rubber = st.resources.rubber },
			core = if tag then st.cores[tag] == true else false,
			hostile = if tag then Relations.isAtWar(world, tag, p.controller) else false,
			airZone = st.airZone,
		}
	end
	return nil
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	if table.find(joinOrder, player.UserId) then
		return
	end
	table.insert(joinOrder, player.UserId)
	if not hostId then
		hostId = player.UserId
	end
	broadcastSession()
end
Players.PlayerAdded:Connect(onPlayerAdded)

Players.PlayerRemoving:Connect(function(player: Player)
	releaseNation(player.UserId)
	local i = table.find(joinOrder, player.UserId)
	if i then
		table.remove(joinOrder, i)
	end
	commandBudget[player.UserId] = nil
	detailDirty[player.UserId] = nil
	detailSent[player.UserId] = nil
	if hostId == player.UserId then
		pickHost()
	end
	-- with nobody left, wait paused for the next player
	if #joinOrder == 0 and phase == "running" then
		paused = true
	end
	task.defer(broadcastSession)
end)

---------------------------------------------------------------------------
-- Clock and network loop
---------------------------------------------------------------------------

newCampaign(Config.MAP_SEED)
-- players who joined before this script ran (e.g. in Studio play testing)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

local lastNet, lastGlobal = 0, 0
local lastClockDay, lastClockHour = -1, -1

RunService.Heartbeat:Connect(function(dt: number)
	-- advance the campaign
	if phase == "running" and not paused and not world.gameOver then
		local secondsPerHour = Config.SPEED_SECONDS_PER_HOUR[speed] or 0.125
		accumulator += dt
		local hours = math.floor(accumulator / secondsPerHour)
		if hours > 0 then
			hours = math.min(hours, Config.MAX_HOURS_PER_FRAME)
			accumulator = math.min(accumulator - hours * secondsPerHour, secondsPerHour * 2)
			local dayBefore = world.day
			local ok, err = pcall(Simulation.advanceHours, world, hours)
			if not ok then
				warn("[WarHeart] simulation error: " .. tostring(err))
				paused = true
				broadcastSession()
			end
			if world.day ~= dayBefore then
				markAllDetailsDirty()
			end
			if world.gameOver and phase ~= "over" then
				phase = "over"
				paused = true
				routeEvents()
				UpdateRemote:FireAllClients("global", Views.global(world))
				broadcastSession()
			end
		end
	end

	local now = os.clock()
	if now - lastNet >= NET_TICK then
		lastNet = now
		routeEvents()
		local delta = Views.delta(world, net, false)
		if not Views.isEmptyDelta(delta) then
			deltaSeq += 1
			delta.seq = deltaSeq
			UpdateRemote:FireAllClients("delta", delta)
		end
		if world.day ~= lastClockDay or world.hour ~= lastClockHour then
			lastClockDay, lastClockHour = world.day, world.hour
			UpdateRemote:FireAllClients("clock", clockPayload())
		end
		for _, player in Players:GetPlayers() do
			local userId = player.UserId
			if detailDirty[userId] and now - (detailSent[userId] or 0) >= DETAIL_MIN_INTERVAL then
				sendNationDetail(player)
			end
		end
	end
	if now - lastGlobal >= GLOBAL_TICK then
		lastGlobal = now
		UpdateRemote:FireAllClients("global", Views.global(world))
	end
end)
