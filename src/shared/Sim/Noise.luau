--[[
	Noise: seeded 2D value noise with fractal (fBm) layering.
]]

local Rng = require(script.Parent.Rng)

local Noise = {}
Noise.__index = Noise

function Noise.new(seed: number)
	local rng = Rng.new(seed)
	local perm = {}
	for i = 0, 255 do
		perm[i] = i
	end
	for i = 255, 1, -1 do
		local j = rng:int(0, i)
		perm[i], perm[j] = perm[j], perm[i]
	end
	local values = {}
	for i = 0, 255 do
		values[i] = rng:next()
	end
	return setmetatable({ perm = perm, values = values }, Noise)
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

function Noise:lattice(ix: number, iy: number): number
	local p = self.perm
	return self.values[p[(p[ix % 256] + iy) % 256]]
end

function Noise:value(x: number, y: number): number
	local ix, iy = math.floor(x), math.floor(y)
	local fx, fy = x - ix, y - iy
	local sx, sy = smooth(fx), smooth(fy)
	local a = self:lattice(ix, iy)
	local b = self:lattice(ix + 1, iy)
	local c = self:lattice(ix, iy + 1)
	local d = self:lattice(ix + 1, iy + 1)
	local top = a + (b - a) * sx
	local bottom = c + (d - c) * sx
	return top + (bottom - top) * sy
end

-- Fractal noise in roughly [0, 1]
function Noise:fbm(x: number, y: number, octaves: number?): number
	local total, amp, freq, norm = 0, 1, 1, 0
	for o = 1, octaves or 4 do
		total += self:value(x * freq + o * 31.7, y * freq + o * 17.3) * amp
		norm += amp
		amp *= 0.5
		freq *= 2
	end
	return total / norm
end

return Noise
