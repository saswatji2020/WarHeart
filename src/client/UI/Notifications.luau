--[[
	Notifications: toasts for events, plus a log of recent ones (L).
]]

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("WarHeart")
local Config = require(Shared.Config)
local Util = require(Shared.Sim.Util)
local Kit = require(script.Parent.Kit)
local Store = require(script.Parent.Parent.Store)

local Notifications = {}
local T = Kit.Theme

local feed
local log = {}
local MAX_TOASTS = 6
local LIFETIME = 9

local KIND_COLORS = {
	war = Color3.fromRGB(200, 60, 50),
	peace = Color3.fromRGB(90, 170, 110),
	battle = Color3.fromRGB(210, 120, 60),
	military = Color3.fromRGB(110, 150, 210),
	diplomacy = Color3.fromRGB(170, 120, 210),
	agenda = Color3.fromRGB(220, 180, 80),
	research = Color3.fromRGB(90, 170, 220),
	construction = Color3.fromRGB(200, 170, 110),
	warning = Color3.fromRGB(230, 170, 60),
	info = Color3.fromRGB(150, 150, 150),
}

-- Frequent private notices that are not worth a toast.
local QUIET = { construction = true }

local function toast(e)
	local color = KIND_COLORS[e.kind] or KIND_COLORS.info
	local f = Kit.make("Frame", {
		BackgroundColor3 = T.panel, BackgroundTransparency = 0.05, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = -os.clock() * 1000,
		Parent = feed,
	})
	Kit.corner(f, 6)
	Kit.stroke(f, color, 1)
	Kit.padding(f, 6, 10)
	Kit.vlist(f, 2)
	Kit.make("Frame", {
		BackgroundColor3 = color, BorderSizePixel = 0, Size = UDim2.new(0, 3, 1, 0), Position = UDim2.fromOffset(-10, 0),
		Parent = f,
	})
	Kit.label(f, string.format("<b>%s</b>", e.title), { TextSize = 13, TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.5) })
	if e.text and e.text ~= "" then
		Kit.label(f, e.text, { TextSize = 12, TextColor3 = T.text })
	end
	local toasts = {}
	for _, c in feed:GetChildren() do
		if c:IsA("Frame") then
			table.insert(toasts, c)
		end
	end
	table.sort(toasts, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for i = MAX_TOASTS + 1, #toasts do
		toasts[i]:Destroy()
	end
	task.delay(LIFETIME, function()
		if f.Parent then
			local tween = TweenService:Create(f, TweenInfo.new(0.4), { BackgroundTransparency = 1 })
			tween:Play()
			tween.Completed:Wait()
			f:Destroy()
		end
	end)
end

function Notifications.push(events)
	for _, e in events do
		table.insert(log, e)
		if #log > 80 then
			table.remove(log, 1)
		end
		if not QUIET[e.kind] then
			toast(e)
		end
	end
end

function Notifications.logPanel()
	return {
		id = "log",
		title = "Event log",
		needsNation = false,
		build = function(content)
			if #log == 0 then
				Kit.small(content, "Nothing has happened yet.")
			end
			for i = #log, 1, -1 do
				local e = log[i]
				local color = KIND_COLORS[e.kind] or KIND_COLORS.info
				local box = Kit.box(content)
				Kit.label(box, string.format("%s  <b>%s</b>", Kit.colorText(Util.formatDate(e.day or 0, nil, Config.START_YEAR), T.dim),
					Kit.colorText(e.title, color:Lerp(Color3.new(1, 1, 1), 0.4))), { TextSize = 13 })
				if e.text ~= "" then
					Kit.small(box, e.text, { TextColor3 = T.text })
				end
			end
		end,
	}
end

function Notifications.init(parent: Instance)
	feed = Kit.make("Frame", {
		Name = "Feed", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 70), Size = UDim2.fromOffset(310, 0), AutomaticSize = Enum.AutomaticSize.Y,
		Parent = parent,
	})
	Kit.vlist(feed, 6)
	Store.on("events", Notifications.push)
end

return Notifications
