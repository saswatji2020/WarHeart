--[[
	MapGen: deterministic generation of the continent of Varnholt.

	The same seed always yields the same map, so clients can rebuild the static
	geometry locally and the server only has to stream ownership changes.

	Output (map):
	  provinces[id] = { id, col, row, x, z, terrain, neighbors, coastal, state,
	                    pop, vp, name?, initialOwner }
	  states[id]    = { id, name, provinces, capital, pop, slots, infra,
	                    resources, initialOwner, airZone, center }
	  airZones[id]  = { id, name, states, neighbors, center }
	  capitals[tag] = provinceId
]]

local Config = require(script.Parent.Parent.Config)
local NationsData = require(script.Parent.Parent.Data.Nations)
local Terrain = require(script.Parent.Parent.Data.TerrainTypes)
local Rng = require(script.Parent.Rng)
local Noise = require(script.Parent.Noise)
local Pathfinding = require(script.Parent.Pathfinding)

local MapGen = {}

local SQRT3 = math.sqrt(3)

-- odd-r offset neighbour directions: [rowParity][i] = {dcol, drow}
local DIRS = {
	[0] = { { 1, 0 }, { 0, -1 }, { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, 1 } },
	[1] = { { 1, 0 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { 0, 1 }, { 1, 1 } },
}

function MapGen.hexToWorld(col: number, row: number, radius: number)
	local x = radius * SQRT3 * (col + 0.5 * (row % 2))
	local z = radius * 1.5 * row
	return x, z
end

local function cellNeighbors(col, row, W, H)
	local out = {}
	for _, d in DIRS[row % 2] do
		local c, r = col + d[1], row + d[2]
		if c >= 0 and c < W and r >= 0 and r < H then
			table.insert(out, { c, r })
		end
	end
	return out
end

local function capitalize(s: string): string
	return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

local function makeName(rng, syllables, used)
	for _ = 1, 40 do
		local n = rng:int(2, 3)
		local parts = {}
		for i = 1, n do
			parts[i] = rng:pick(syllables)
		end
		local name = capitalize(table.concat(parts))
		if #name >= 4 and #name <= 12 and not used[name] then
			used[name] = true
			return name
		end
	end
	local fallback = capitalize(rng:pick(syllables)) .. tostring(rng:int(10, 99))
	used[fallback] = true
	return fallback
end

function MapGen.generate(seed: number?)
	seed = seed or Config.MAP_SEED
	local W, H = Config.MAP_WIDTH, Config.MAP_HEIGHT
	local R = Config.HEX_RADIUS
	local rng = Rng.new(seed)
	local landNoise = Noise.new(seed + 101)
	local elevNoise = Noise.new(seed + 202)
	local moistNoise = Noise.new(seed + 303)

	local nations = NationsData.list

	local function key(c, r)
		return r * W + c
	end

	local function anchorInfluence(nx, ny, sigma)
		local out = {}
		for _, n in nations do
			local dx, dy = nx - n.anchor[1], ny - n.anchor[2]
			out[n.tag] = math.exp(-(dx * dx + dy * dy) / sigma)
		end
		return out
	end

	-- 1. Land mask ---------------------------------------------------------
	local values = {}
	local cells = {}
	for r = 0, H - 1 do
		for c = 0, W - 1 do
			local nx, ny = c / (W - 1), r / (H - 1)
			local base = landNoise:fbm(nx * 3.2, ny * 3.2, 4)
			local dx, dy = (nx - 0.5) / 0.5, (ny - 0.5) / 0.5
			local d = math.sqrt(dx * dx * 0.85 + dy * dy)
			local v = base - 0.85 * d ^ 2.4
			local infl = anchorInfluence(nx, ny, 0.004)
			for _, w in infl do
				v += 0.35 * w
			end
			values[key(c, r)] = v
			table.insert(cells, { c, r, v })
		end
	end
	table.sort(cells, function(a, b)
		return a[3] > b[3]
	end)
	local landCount = math.floor(#cells * Config.LAND_FRACTION)
	local isLand = {}
	for i = 1, landCount do
		isLand[key(cells[i][1], cells[i][2])] = true
	end

	-- keep only the largest land component
	local comp = {}
	local bestComp, bestSize = nil, 0
	local compId = 0
	for r = 0, H - 1 do
		for c = 0, W - 1 do
			local k = key(c, r)
			if isLand[k] and not comp[k] then
				compId += 1
				local size = 0
				local stack = { { c, r } }
				comp[k] = compId
				while #stack > 0 do
					local cur = table.remove(stack)
					size += 1
					for _, nb in cellNeighbors(cur[1], cur[2], W, H) do
						local nk = key(nb[1], nb[2])
						if isLand[nk] and not comp[nk] then
							comp[nk] = compId
							table.insert(stack, nb)
						end
					end
				end
				if size > bestSize then
					bestSize, bestComp = size, compId
				end
			end
		end
	end
	for k in isLand do
		if comp[k] ~= bestComp then
			isLand[k] = nil
		end
	end
	-- fill inland lakes (water not connected to the map edge)
	local ocean = {}
	local stack = {}
	for r = 0, H - 1 do
		for c = 0, W - 1 do
			if (r == 0 or c == 0 or r == H - 1 or c == W - 1) and not isLand[key(c, r)] then
				ocean[key(c, r)] = true
				table.insert(stack, { c, r })
			end
		end
	end
	while #stack > 0 do
		local cur = table.remove(stack)
		for _, nb in cellNeighbors(cur[1], cur[2], W, H) do
			local nk = key(nb[1], nb[2])
			if not isLand[nk] and not ocean[nk] then
				ocean[nk] = true
				table.insert(stack, nb)
			end
		end
	end
	for r = 0, H - 1 do
		for c = 0, W - 1 do
			local k = key(c, r)
			if not isLand[k] and not ocean[k] then
				isLand[k] = true
			end
		end
	end

	-- 2. Provinces -------------------------------------------------------------
	local provinces = {}
	local cellToProv = {}
	for r = 0, H - 1 do
		for c = 0, W - 1 do
			local k = key(c, r)
			if isLand[k] then
				local id = #provinces + 1
				local x, z = MapGen.hexToWorld(c, r, R)
				provinces[id] = {
					id = id,
					col = c,
					row = r,
					x = x,
					z = z,
					neighbors = {},
					coastal = false,
					vp = 0,
				}
				cellToProv[k] = id
			end
		end
	end
	for _, p in provinces do
		local nbCount = 0
		for _, nb in cellNeighbors(p.col, p.row, W, H) do
			local nid = cellToProv[key(nb[1], nb[2])]
			if nid then
				table.insert(p.neighbors, nid)
				nbCount += 1
			end
		end
		p.coastal = nbCount < 6
	end

	-- 3. Terrain ------------------------------------------------------------------
	local elev, moist = {}, {}
	for _, p in provinces do
		local nx, ny = p.col / (W - 1), p.row / (H - 1)
		local e = elevNoise:fbm(nx * 4.5, ny * 4.5, 4)
		local m = moistNoise:fbm(nx * 4, ny * 4, 3)
		local infl = anchorInfluence(nx, ny, 0.02)
		for _, n in nations do
			e += (n.bias.elevation or 0) * infl[n.tag]
			m += (n.bias.moisture or 0) * infl[n.tag]
		end
		if p.coastal then
			e -= 0.06
		end
		elev[p.id], moist[p.id] = e, m
	end
	local byElev = {}
	for _, p in provinces do
		table.insert(byElev, p.id)
	end
	table.sort(byElev, function(a, b)
		return elev[a] > elev[b]
	end)
	local n = #byElev
	local medianElev = elev[byElev[math.floor(n / 2)]]
	for i, id in byElev do
		local frac = i / n
		if frac <= 0.08 then
			provinces[id].terrain = "mountains"
		elseif frac <= 0.21 then
			provinces[id].terrain = "hills"
		end
	end
	local lowland = {}
	for _, p in provinces do
		if not p.terrain then
			table.insert(lowland, p.id)
		end
	end
	table.sort(lowland, function(a, b)
		return moist[a] > moist[b]
	end)
	local ln = #lowland
	for i, id in lowland do
		local frac = i / ln
		local p = provinces[id]
		if frac <= 0.1 then
			p.terrain = if elev[id] < medianElev then "marsh" else "forest"
		elseif frac <= 0.36 then
			p.terrain = "forest"
		elseif frac >= 0.9 then
			p.terrain = "desert"
		else
			p.terrain = "plains"
		end
	end

	-- 4. Nations: capitals and territorial growth ----------------------------------
	local capitals = {}
	local takenCap = {}
	for _, nat in nations do
		local ax, ay = nat.anchor[1] * (W - 1), nat.anchor[2] * (H - 1)
		local best, bestD = nil, math.huge
		for _, p in provinces do
			if not takenCap[p.id] then
				local dx, dy = p.col - ax, p.row - ay
				local d = dx * dx + dy * dy
				if d < bestD then
					best, bestD = p.id, d
				end
			end
		end
		capitals[nat.tag] = best
		takenCap[best] = true
		provinces[best].terrain = "urban"
	end

	local jitter = {}
	for _, p in provinces do
		jitter[p.id] = rng:range(0.85, 1.15)
	end
	local dist = {}
	local owner = {}
	local heap = Pathfinding.Heap.new()
	for _, nat in nations do
		local cap = capitals[nat.tag]
		dist[cap] = 0
		owner[cap] = nat.tag
		heap:push({ cap, nat.tag }, 0)
	end
	local weightOf = {}
	for _, nat in nations do
		weightOf[nat.tag] = nat.weight
	end
	while not heap:isEmpty() do
		local item, d = heap:pop()
		local id, tag = item[1], item[2]
		if d <= dist[id] and owner[id] == tag then
			for _, nb in provinces[id].neighbors do
				local cost = Terrain[provinces[nb].terrain].moveCost * jitter[nb] / weightOf[tag]
				local nd = d + cost
				if dist[nb] == nil or nd < dist[nb] then
					dist[nb] = nd
					owner[nb] = tag
					heap:push({ nb, tag }, nd)
				end
			end
		end
	end
	for _, p in provinces do
		p.initialOwner = owner[p.id]
	end

	-- 5. States -------------------------------------------------------------------
	local states = {}
	local usedNames = {}
	local nationProvs = {}
	for _, p in provinces do
		nationProvs[p.initialOwner] = nationProvs[p.initialOwner] or {}
		table.insert(nationProvs[p.initialOwner], p.id)
	end
	for _, nat in nations do
		local list = nationProvs[nat.tag] or {}
		local inNation = {}
		for _, id in list do
			inNation[id] = true
		end
		local pass = function(id)
			return inNation[id] == true
		end
		local k = math.max(1, math.floor(#list / Config.STATE_TARGET_SIZE + 0.5))
		local seeds = { capitals[nat.tag] }
		while #seeds < k do
			local d = Pathfinding.bfs(provinces, seeds, pass)
			local far, farD = nil, -1
			for _, id in list do
				local dd = d[id] or 0
				-- small deterministic tie-break
				local score = dd + jitter[id] * 0.01
				if score > farD then
					far, farD = id, score
				end
			end
			if far == nil or (d[far] or 0) == 0 then
				break
			end
			table.insert(seeds, far)
		end
		local _, origin = Pathfinding.bfs(provinces, seeds, pass)
		local stateOfSeed = {}
		for _, s in seeds do
			local sid = #states + 1
			local st = {
				id = sid,
				name = makeName(rng, nat.syllables, usedNames),
				cityName = makeName(rng, nat.syllables, usedNames),
				provinces = {},
				capital = s,
				initialOwner = nat.tag,
				resources = { steel = 0, oil = 0, rubber = 0 },
				pop = 0,
			}
			states[sid] = st
			stateOfSeed[s] = sid
		end
		for _, id in list do
			local sid = stateOfSeed[origin[id] or seeds[1]]
			provinces[id].state = sid
			table.insert(states[sid].provinces, id)
		end
	end

	-- 6. Urban centres, population, resources, slots ----------------------------------
	for _, nat in nations do
		local natStates = {}
		for _, st in states do
			if st.initialOwner == nat.tag and st.capital ~= capitals[nat.tag] then
				table.insert(natStates, st)
			end
		end
		table.sort(natStates, function(a, b)
			return #a.provinces > #b.provinces
		end)
		local urbanCount = if nat.major then 3 else 1
		for i = 1, math.min(urbanCount, #natStates) do
			provinces[natStates[i].capital].terrain = "urban"
		end
	end

	for _, p in provinces do
		local t = Terrain[p.terrain]
		p.pop = math.floor(t.pop * rng:range(0.7, 1.3) * 90000)
		local st = states[p.state]
		st.pop += p.pop
		local res = st.resources
		if p.terrain == "mountains" then
			res.steel += rng:int(1, 3)
		elseif p.terrain == "hills" then
			if rng:chance(0.5) then
				res.steel += 1
			end
		elseif p.terrain == "desert" then
			if rng:chance(0.55) then
				res.oil += rng:int(2, 4)
			end
		elseif p.terrain == "marsh" then
			if rng:chance(0.6) then
				res.rubber += rng:int(1, 3)
			end
		elseif p.terrain == "forest" then
			if rng:chance(0.25) then
				res.rubber += 1
			end
		elseif p.terrain == "plains" then
			if rng:chance(0.1) then
				res.steel += 1
			end
			if rng:chance(0.05) then
				res.oil += 1
			end
		end
	end

	for _, st in states do
		local nat = NationsData.byTag[st.initialOwner]
		local capProv = provinces[st.capital]
		local slots = 1 + math.floor(st.pop / 260000)
		if capProv.terrain == "urban" then
			slots += 2
		end
		st.slots = math.clamp(slots, 1, 8)
		local infra = nat.infra + rng:int(-1, 1)
		if st.capital == capitals[nat.tag] then
			infra += 1
		end
		st.infra = math.clamp(infra, 1, Config.MAX_INFRA)
		-- state capital is the named victory point
		capProv.name = st.cityName
		capProv.vp = 2 + math.floor(st.pop / 350000)
		if capProv.terrain == "urban" then
			capProv.vp += 3
		end
		local cx, cz = 0, 0
		for _, id in st.provinces do
			cx += provinces[id].x
			cz += provinces[id].z
		end
		st.center = { cx / #st.provinces, cz / #st.provinces }
	end
	for tag, cap in capitals do
		provinces[cap].vp = 25
		local st = states[provinces[cap].state]
		st.slots = math.max(st.slots, 6)
		st.isNationalCapital = tag
	end

	-- 7. Air zones ------------------------------------------------------------------------
	local ZX, ZY = Config.AIR_ZONES_X, Config.AIR_ZONES_Y
	local maxX, maxZ = MapGen.hexToWorld(W - 1, H - 1, R)
	maxX += R * SQRT3
	local zoneOfCell = {}
	local zones = {}
	for _, st in states do
		local zx = math.clamp(math.floor(st.center[1] / maxX * ZX), 0, ZX - 1)
		local zy = math.clamp(math.floor(st.center[2] / (maxZ + R) * ZY), 0, ZY - 1)
		local zk = zy * ZX + zx
		if not zoneOfCell[zk] then
			local zid = #zones + 1
			zones[zid] = { id = zid, states = {}, neighbors = {}, center = { 0, 0 } }
			zoneOfCell[zk] = zid
		end
		local z = zones[zoneOfCell[zk]]
		table.insert(z.states, st.id)
		st.airZone = z.id
	end
	for _, z in zones do
		local cx, cz, biggest = 0, 0, nil
		for _, sid in z.states do
			local st = states[sid]
			cx += st.center[1]
			cz += st.center[2]
			if biggest == nil or st.pop > biggest.pop then
				biggest = st
			end
		end
		z.center = { cx / #z.states, cz / #z.states }
		z.name = biggest.name .. " Airspace"
		local nbSet = {}
		for _, sid in z.states do
			for _, pid in states[sid].provinces do
				for _, nb in provinces[pid].neighbors do
					local oz = states[provinces[nb].state].airZone
					if oz ~= z.id then
						nbSet[oz] = true
					end
				end
			end
		end
		for oz in nbSet do
			table.insert(z.neighbors, oz)
		end
		table.sort(z.neighbors)
	end

	return {
		seed = seed,
		width = W,
		height = H,
		radius = R,
		provinces = provinces,
		states = states,
		airZones = zones,
		capitals = capitals,
		extent = { maxX, maxZ + R },
	}
end

MapGen.cellNeighbors = cellNeighbors

return MapGen
