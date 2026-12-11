--[[
	Pathfinding: binary heap, Dijkstra / A* over the province graph, BFS helpers.
]]

local Pathfinding = {}

---------------------------------------------------------------------------
-- Binary min-heap keyed by priority
---------------------------------------------------------------------------
local Heap = {}
Heap.__index = Heap

function Heap.new()
	return setmetatable({ items = {}, prios = {}, size = 0 }, Heap)
end

function Heap:push(item, prio: number)
	self.size += 1
	local i = self.size
	local items, prios = self.items, self.prios
	items[i], prios[i] = item, prio
	while i > 1 do
		local p = i // 2
		if prios[p] <= prios[i] then
			break
		end
		items[p], items[i] = items[i], items[p]
		prios[p], prios[i] = prios[i], prios[p]
		i = p
	end
end

function Heap:pop()
	if self.size == 0 then
		return nil, nil
	end
	local items, prios = self.items, self.prios
	local topItem, topPrio = items[1], prios[1]
	items[1], prios[1] = items[self.size], prios[self.size]
	items[self.size], prios[self.size] = nil, nil
	self.size -= 1
	local i, n = 1, self.size
	while true do
		local l, r = i * 2, i * 2 + 1
		local s = i
		if l <= n and prios[l] < prios[s] then
			s = l
		end
		if r <= n and prios[r] < prios[s] then
			s = r
		end
		if s == i then
			break
		end
		items[s], items[i] = items[i], items[s]
		prios[s], prios[i] = prios[i], prios[s]
		i = s
	end
	return topItem, topPrio
end

function Heap:isEmpty(): boolean
	return self.size == 0
end

Pathfinding.Heap = Heap

---------------------------------------------------------------------------
-- A* search over provinces.
--   provinces: array of province tables (with .neighbors, .x, .z)
--   costFn(fromId, toId) -> number or nil (nil = impassable)
-- Returns a list of province ids from (excluding) start to (including) goal.
---------------------------------------------------------------------------
function Pathfinding.findPath(provinces, startId: number, goalId: number, costFn, maxNodes: number?)
	if startId == goalId then
		return {}
	end
	local goal = provinces[goalId]
	local function h(id)
		local p = provinces[id]
		local dx, dz = p.x - goal.x, p.z - goal.z
		return math.sqrt(dx * dx + dz * dz) * 0.1
	end
	local open = Heap.new()
	local g = { [startId] = 0 }
	local came = {}
	local closed = {}
	open:push(startId, h(startId))
	local expanded = 0
	local limit = maxNodes or 4000
	while not open:isEmpty() do
		local cur = open:pop()
		if cur == goalId then
			local path = {}
			local node = goalId
			while node ~= startId do
				table.insert(path, 1, node)
				node = came[node]
			end
			return path
		end
		if not closed[cur] then
			closed[cur] = true
			expanded += 1
			if expanded > limit then
				return nil
			end
			for _, nb in provinces[cur].neighbors do
				if not closed[nb] then
					local c = costFn(cur, nb)
					if c then
						local ng = g[cur] + c
						if g[nb] == nil or ng < g[nb] then
							g[nb] = ng
							came[nb] = cur
							open:push(nb, ng + h(nb))
						end
					end
				end
			end
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Multi-source BFS. passFn(id) -> bool decides which provinces are traversable.
-- Returns dist table (hops) and origin table (which source reached it).
---------------------------------------------------------------------------
function Pathfinding.bfs(provinces, sources, passFn, maxDist: number?)
	local dist, origin = {}, {}
	local queue, head = {}, 1
	for _, s in sources do
		if dist[s] == nil then
			dist[s] = 0
			origin[s] = s
			table.insert(queue, s)
		end
	end
	while head <= #queue do
		local cur = queue[head]
		head += 1
		local d = dist[cur]
		if maxDist == nil or d < maxDist then
			for _, nb in provinces[cur].neighbors do
				if dist[nb] == nil and (passFn == nil or passFn(nb)) then
					dist[nb] = d + 1
					origin[nb] = origin[cur]
					table.insert(queue, nb)
				end
			end
		end
	end
	return dist, origin
end

return Pathfinding
