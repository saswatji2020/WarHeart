local Loader = require("./loader")
local MapGen = Loader.require("src/shared/Sim/MapGen")
local t0 = os.clock()
local map = MapGen.generate()
print("gen time", os.clock() - t0)
print("provinces", #map.provinces, "states", #map.states, "zones", #map.airZones)
local counts, terr = {}, {}
for _, p in map.provinces do
	counts[p.initialOwner] = (counts[p.initialOwner] or 0) + 1
	terr[p.terrain] = (terr[p.terrain] or 0) + 1
end
for k, v in counts do print("nation", k, v) end
for k, v in terr do print("terrain", k, v) end
local res = {}
for _, s in map.states do
	res[s.initialOwner] = res[s.initialOwner] or {steel=0,oil=0,rubber=0,states=0,pop=0}
	local r = res[s.initialOwner]
	r.steel += s.resources.steel; r.oil += s.resources.oil; r.rubber += s.resources.rubber; r.states += 1; r.pop += s.pop
end
for k, r in res do print(k, "states", r.states, "pop", r.pop, "steel", r.steel, "oil", r.oil, "rubber", r.rubber) end
-- ASCII render
local W, H = map.width, map.height
local grid = {}
for _, p in map.provinces do grid[p.row * W + p.col] = p end
for r = 0, H - 1 do
	local line = (r % 2 == 1) and " " or ""
	for c = 0, W - 1 do
		local p = grid[r * W + c]
		line ..= (p and string.sub(p.initialOwner, 1, 1) or "~") .. " "
	end
	print(line)
end
