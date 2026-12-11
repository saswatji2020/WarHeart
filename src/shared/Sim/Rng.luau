--[[
	Rng: a small deterministic xorshift32 random generator.

	Roblox's Random is deterministic too, but using our own generator means the
	server, the clients and the offline test runner all produce exactly the same
	map and combat rolls for a given seed.
]]

local Rng = {}
Rng.__index = Rng

local TWO_32 = 4294967296

function Rng.new(seed: number)
	local s = math.floor(math.abs(seed or 1)) % TWO_32
	if s == 0 then
		s = 2463534242
	end
	local self = setmetatable({ state = s }, Rng)
	-- warm up so nearby seeds diverge quickly
	for _ = 1, 8 do
		self:nextUInt()
	end
	return self
end

function Rng:nextUInt(): number
	local x = self.state
	x = bit32.bxor(x, bit32.lshift(x, 13))
	x = bit32.bxor(x, bit32.rshift(x, 17))
	x = bit32.bxor(x, bit32.lshift(x, 5))
	self.state = x
	return x
end

-- Float in [0, 1)
function Rng:next(): number
	return self:nextUInt() / TWO_32
end

-- Float in [a, b)
function Rng:range(a: number, b: number): number
	return a + (b - a) * self:next()
end

-- Integer in [a, b]
function Rng:int(a: number, b: number): number
	return a + math.floor(self:next() * (b - a + 1))
end

function Rng:chance(p: number): boolean
	return self:next() < p
end

function Rng:pick(list)
	if #list == 0 then
		return nil
	end
	return list[self:int(1, #list)]
end

function Rng:shuffle(list)
	for i = #list, 2, -1 do
		local j = self:int(1, i)
		list[i], list[j] = list[j], list[i]
	end
	return list
end

-- Snapshot / restore (for save games)
function Rng:getState(): number
	return self.state
end

function Rng.fromState(state: number)
	return setmetatable({ state = state }, Rng)
end

return Rng
