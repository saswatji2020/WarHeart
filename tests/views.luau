-- Views test: every payload must be remote-safe; report sizes.
local Loader = require("./loader")
local Simulation = Loader.require("src/shared/Sim/Simulation")
local Views = Loader.require("src/shared/Sim/Views")
local Events = Loader.require("src/shared/Sim/Events")
local serde = require("@lune/serde")

local failures = 0
local function check(v, path)
	if type(v) == "table" then
		local n = #v
		local count, allStr = 0, true
		for k in v do
			count += 1
			if type(k) ~= "string" then allStr = false end
		end
		local isArray = true
		for k in v do
			if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then isArray = false break end
		end
		if not (allStr or (isArray and count == n)) then
			failures += 1
			if failures < 10 then print("NOT REMOTE SAFE:", path) end
		end
		for k, c in v do check(c, path .. "." .. tostring(k)) end
	elseif type(v) == "number" then
		if v ~= v or v == math.huge or v == -math.huge then failures += 1; print("BAD NUMBER", path) end
	elseif type(v) == "function" or type(v) == "userdata" then
		failures += 1; print("BAD TYPE", path)
	end
end
local function size(v) return #serde.encode("json", v) end

local world = Simulation.newWorld()
local st = Views.static(world)
check(st, "static")
print(string.format("static %.1f KB", size(st) / 1024))
local net = Views.newNetState()
local full = Views.delta(world, net, true)
check(full, "full")
print(string.format("full delta %.1f KB (%d divs)", size(full) / 1024, #full.divisions))
Simulation.advanceDays(world, 420)
Events.drain(world)
for h = 1, 4 do
	Simulation.advanceHours(world, 3)
	local d = Views.delta(world, net, false)
	check(d, "delta")
	print(string.format("delta after 3h: %.2f KB provs %d states %d divs %d removed %d", size(d) / 1024, #d.provinces, #d.states, #d.divisions, #d.removed))
end
local g = Views.global(world)
check(g, "global")
print(string.format("global %.1f KB", size(g) / 1024))
for _, tag in world.nationOrder do
	local nd = Views.nationDetail(world, tag)
	check(nd, "detail " .. tag)
	print(string.format("detail %s %.1f KB", tag, size(nd) / 1024))
end
local sm = Views.supplyMap(world, "VAL")
check(sm, "supply")
print(string.format("supply map %.1f KB", size(sm) / 1024))
local t0 = os.clock()
for i = 1, 20 do Views.nationDetail(world, "VAL") end
print(string.format("nationDetail %.2f ms", (os.clock() - t0) / 20 * 1000))
t0 = os.clock()
for i = 1, 20 do Views.global(world) end
print(string.format("global %.2f ms", (os.clock() - t0) / 20 * 1000))
t0 = os.clock()
for i = 1, 20 do Views.delta(world, net, false) end
print(string.format("delta %.2f ms", (os.clock() - t0) / 20 * 1000))
print(failures == 0 and "VIEWS OK" or ("VIEWS FAILED " .. failures))

-- client-side reconstruction must match the server's map exactly
local provinces = Views.unpackProvinces(st)
local mismatch = 0
for i, p in world.map.provinces do
	local q = provinces[i]
	if math.abs(q.x - p.x) > 1e-6 or math.abs(q.z - p.z) > 1e-6 or #q.neighbors ~= #p.neighbors then
		mismatch += 1
	else
		local set = {}
		for _, nb in p.neighbors do set[nb] = true end
		for _, nb in q.neighbors do if not set[nb] then mismatch += 1 break end end
	end
end
print(mismatch == 0 and "UNPACK OK" or ("UNPACK MISMATCH " .. mismatch))
local dd = Views.divisionDetail(world, "VAL", next(world.divisions))
check(dd, "divisionDetail")
print(string.format("division detail %.2f KB", size(dd) / 1024))
