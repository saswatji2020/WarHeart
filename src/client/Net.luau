--[[
	Net: talks to the server and feeds the Store.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Store = require(script.Parent.Store)

local Net = {}

local remotes
local CommandRemote, ControlRemote, UpdateRemote, QueryRemote

local handlers = {
	static = function(payload)
		Store.applyStatic(payload)
	end,
	delta = function(payload)
		Store.applyDelta(payload)
	end,
	global = function(payload)
		Store.applyGlobal(payload)
	end,
	nation = function(payload)
		Store.applyNation(payload)
	end,
	session = function(payload)
		Store.applySession(payload)
	end,
	clock = function(payload)
		Store.applyClock(payload)
	end,
	events = function(payload)
		Store.fire("events", payload)
	end,
	reset = function()
		Store.deltaSeq = 0
		Store.selection = { divisions = {}, province = nil }
		Store.supply = nil
		Store.fire("reset")
	end,
}

function Net.init()
	remotes = ReplicatedStorage:WaitForChild("WarHeartRemotes")
	CommandRemote = remotes:WaitForChild("Command")
	ControlRemote = remotes:WaitForChild("Control")
	UpdateRemote = remotes:WaitForChild("Update")
	QueryRemote = remotes:WaitForChild("Query")
	Store.userId = Players.LocalPlayer.UserId

	-- updates that arrive before the snapshot are held back, then replayed
	local pending = {}
	local ready = false
	UpdateRemote.OnClientEvent:Connect(function(kind, payload)
		if not ready then
			table.insert(pending, { kind, payload })
			return
		end
		local h = handlers[kind]
		if h then
			h(payload)
		end
	end)

	local snapshot
	for attempt = 1, 10 do
		local ok, result = pcall(function()
			return QueryRemote:InvokeServer("snapshot")
		end)
		if ok and result then
			snapshot = result
			break
		end
		task.wait(attempt * 0.5)
	end
	if not snapshot then
		error("WarHeart: could not load the campaign from the server")
	end
	Store.applyStatic(snapshot.static)
	Store.deltaSeq = snapshot.delta.seq or 0
	snapshot.delta.full = true
	Store.applyDelta(snapshot.delta)
	Store.applyGlobal(snapshot.global)
	Store.applySession(snapshot.session)
	Store.applyClock(snapshot.clock)
	Store.applyNation(snapshot.nation)
	ready = true
	Store.ready = true
	for _, item in pending do
		local h = handlers[item[1]]
		-- the snapshot already contains the static map and older deltas
		if h and item[1] ~= "static" then
			h(item[2])
		end
	end
	pending = {}
	Store.fire("ready")
end

function Net.command(name: string, args)
	CommandRemote:FireServer(name, args or {})
end

function Net.control(action: string, value)
	ControlRemote:FireServer(action, value)
end

function Net.query(kind: string, arg)
	local ok, result = pcall(function()
		return QueryRemote:InvokeServer(kind, arg)
	end)
	if ok then
		return result
	end
	return nil
end

return Net
