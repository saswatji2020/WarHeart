--[[
	Util: small pure helpers shared by the simulation, server and client.
]]

local Util = {}

function Util.clamp(x: number, lo: number, hi: number): number
	if x < lo then
		return lo
	elseif x > hi then
		return hi
	end
	return x
end

function Util.round(x: number, decimals: number?): number
	local m = 10 ^ (decimals or 0)
	return math.floor(x * m + 0.5) / m
end

function Util.lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

function Util.count(t): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

function Util.keys(t)
	local out = {}
	for k in t do
		table.insert(out, k)
	end
	return out
end

function Util.sortedKeys(t)
	local out = Util.keys(t)
	table.sort(out, function(a, b)
		return tostring(a) < tostring(b)
	end)
	return out
end

function Util.contains(list, value): boolean
	for _, v in list do
		if v == value then
			return true
		end
	end
	return false
end

function Util.removeValue(list, value): boolean
	for i, v in list do
		if v == value then
			table.remove(list, i)
			return true
		end
	end
	return false
end

function Util.deepCopy(t)
	if type(t) ~= "table" then
		return t
	end
	local out = {}
	for k, v in t do
		out[k] = Util.deepCopy(v)
	end
	return out
end

function Util.sum(list, fn): number
	local s = 0
	for _, v in list do
		s += if fn then fn(v) else v
	end
	return s
end

-- Format big numbers: 1234567 -> "1.23M"
function Util.formatNumber(n: number): string
	local a = math.abs(n)
	if a >= 1e6 then
		return string.format("%.2fM", n / 1e6)
	elseif a >= 1e4 then
		return string.format("%.1fK", n / 1e3)
	elseif a >= 100 or n == math.floor(n) then
		return tostring(math.floor(n + 0.5))
	end
	return string.format("%.1f", n)
end

function Util.percent(x: number, decimals: number?): string
	return string.format("%." .. tostring(decimals or 0) .. "f%%", x * 100)
end

function Util.signedPercent(x: number): string
	local s = string.format("%.0f%%", x * 100)
	if x > 0 then
		s = "+" .. s
	end
	return s
end

---------------------------------------------------------------------------
-- Calendar: the game uses the fictional "After Concord" (AC) era with a
-- simple 365-day year and ordinary month names.
---------------------------------------------------------------------------

local MONTH_NAMES = {
	"Jan", "Feb", "Mar", "Apr", "May", "Jun",
	"Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
}
local MONTH_DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

Util.MONTH_NAMES = MONTH_NAMES

-- day 0 = 1 Jan of startYear
function Util.dateFromDay(day: number, startYear: number)
	local year = startYear + math.floor(day / 365)
	local doy = day % 365
	local month = 1
	while doy >= MONTH_DAYS[month] do
		doy -= MONTH_DAYS[month]
		month += 1
	end
	return { year = year, month = month, day = doy + 1 }
end

function Util.formatDate(day: number, hour: number?, startYear: number): string
	local d = Util.dateFromDay(day, startYear)
	local s = string.format("%d %s %d AC", d.day, MONTH_NAMES[d.month], d.year)
	if hour then
		s = string.format("%02d:00, ", hour) .. s
	end
	return s
end

function Util.yearOf(day: number, startYear: number): number
	return startYear + day / 365
end

return Util
