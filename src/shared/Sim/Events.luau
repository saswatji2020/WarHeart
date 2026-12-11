--[[
	Events: notifications produced by the simulation. The server drains
	world.events every frame and forwards them to the relevant players.

	kind: "info" | "war" | "peace" | "agenda" | "research" | "construction"
	      | "diplomacy" | "battle" | "military" | "warning"
	tag:  nation the event concerns privately; nil means everyone sees it.
]]

local Events = {}

function Events.push(world, tag: string?, kind: string, title: string, text: string?)
	table.insert(world.events, {
		tag = tag,
		kind = kind,
		title = title,
		text = text or "",
		day = world.day,
	})
	-- keep a short global log for the news feed
	if tag == nil then
		table.insert(world.newsLog, { kind = kind, title = title, text = text or "", day = world.day })
		if #world.newsLog > 40 then
			table.remove(world.newsLog, 1)
		end
	end
end

function Events.drain(world)
	local out = world.events
	world.events = {}
	return out
end

return Events
