--[[
	Signal: a minimal callback list. Handlers run in order; an error in one
	is reported and does not stop the others.
]]

local Signal = {}
Signal.__index = Signal

function Signal.new()
	return setmetatable({ handlers = {} }, Signal)
end

function Signal:Connect(fn)
	table.insert(self.handlers, fn)
	local handlers = self.handlers
	return {
		Disconnect = function()
			local i = table.find(handlers, fn)
			if i then
				table.remove(handlers, i)
			end
		end,
	}
end

function Signal:Fire(...)
	for _, fn in table.clone(self.handlers) do
		local ok, err = pcall(fn, ...)
		if not ok then
			warn("[WarHeart] " .. tostring(err))
		end
	end
end

return Signal
