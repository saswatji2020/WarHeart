--[[
	Diplomacy: opinion, war goals, wars, factions, guarantees, military access,
	capitulation and world tension.
]]

local Config = require(script.Parent.Parent.Config)
local Ideologies = require(script.Parent.Parent.Data.Ideologies)
local Modifiers = require(script.Parent.Modifiers)
local Relations = require(script.Parent.Relations)
local Military = require(script.Parent.Military)
local Economy = require(script.Parent.Economy)
local Events = require(script.Parent.Events)

local Diplomacy = {}

local function alive(world, tag)
	local n = world.nations[tag]
	return n ~= nil and not n.eliminated
end

function Diplomacy.addTension(world, amount: number)
	world.tension = math.clamp(world.tension + amount, 0, 100)
end

---------------------------------------------------------------------------
-- Opinion
---------------------------------------------------------------------------

function Diplomacy.opinion(world, from: string, to: string): number
	local a, b = world.nations[from], world.nations[to]
	if not a or not b then
		return 0
	end
	local o = Ideologies.affinity(a.ideology, b.ideology) + (a.opinion[to] or 0)
	if Relations.sameFaction(world, from, to) then
		o += 30
	end
	if Relations.isAtWar(world, from, to) then
		o -= 100
	end
	if a.wargoals[to] or a.justifying and a.justifying.target == to then
		o -= 20
	end
	if b.wargoals[from] or b.justifying and b.justifying.target == from then
		o -= 40
	end
	return math.clamp(o, -100, 100)
end

function Diplomacy.addOpinion(world, from: string, to: string, amount: number)
	local a = world.nations[from]
	if a then
		a.opinion[to] = math.clamp((a.opinion[to] or 0) + amount, -100, 100)
	end
end

---------------------------------------------------------------------------
-- War goals
---------------------------------------------------------------------------

function Diplomacy.justifyCost(nation): number
	return math.floor(Config.JUSTIFY_BASE_COST * math.max(0.2, 1 + Modifiers.get(nation, "justify_cost")) + 0.5)
end

function Diplomacy.justifyDays(nation): number
	return math.floor(Config.JUSTIFY_DAYS * math.max(0.2, 1 + Modifiers.get(nation, "justify_time")) + 0.5)
end

function Diplomacy.canJustify(world, tag: string, target: string): (boolean, string?)
	local nation = world.nations[tag]
	if tag == target or not alive(world, target) then
		return false, "Invalid target"
	end
	if nation.wargoals[target] then
		return false, "You already have a war goal"
	end
	if nation.justifying then
		return false, "Already justifying a war goal"
	end
	if Relations.areAllied(world, tag, target) then
		return false, "You cannot target an ally"
	end
	if Relations.isAtWar(world, tag, target) then
		return false, "Already at war"
	end
	local need = Config.JUSTIFY_TENSION[nation.ideology] or 0
	if world.tension < need then
		return false, string.format("%s nations need %d%% world tension", nation.ideology, need)
	end
	if nation.pc < Diplomacy.justifyCost(nation) then
		return false, "Not enough political capital"
	end
	return true, nil
end

function Diplomacy.startJustify(world, nation, target: string)
	nation.pc -= Diplomacy.justifyCost(nation)
	nation.justifying = { target = target, days = Diplomacy.justifyDays(nation), progress = 0 }
	Diplomacy.addTension(world, 2)
	Events.push(world, target, "diplomacy", "War goal being justified",
		nation.name .. " is preparing a war goal against us.")
end

---------------------------------------------------------------------------
-- War
---------------------------------------------------------------------------

function Diplomacy.canDeclareWar(world, tag: string, target: string): (boolean, string?)
	local nation = world.nations[tag]
	if tag == target or not alive(world, target) then
		return false, "Invalid target"
	end
	if Relations.isAtWar(world, tag, target) then
		return false, "Already at war"
	end
	if Relations.areAllied(world, tag, target) then
		return false, "You cannot attack an ally"
	end
	if not nation.wargoals[target] then
		return false, "You need a war goal first"
	end
	return true, nil
end

local function addUnique(list, tag)
	if not table.find(list, tag) then
		table.insert(list, tag)
	end
end

function Diplomacy.joinWar(world, war, tag: string, side: string)
	if not alive(world, tag) then
		return
	end
	local other = if side == "attackers" then war.defenders else war.attackers
	if table.find(other, tag) then
		return
	end
	addUnique(war[side], tag)
	-- war ends access with enemies
	local n = world.nations[tag]
	for _, e in other do
		n.accessGiven[e] = nil
		local en = world.nations[e]
		if en then
			en.accessGiven[tag] = nil
		end
	end
	Relations.invalidate(world)
end

function Diplomacy.declareWar(world, tag: string, target: string)
	local nation = world.nations[tag]
	local targetN = world.nations[target]
	local id = world.nextIds.war
	world.nextIds.war += 1
	local war = {
		id = id,
		name = string.format("%s-%s War", nation.adjective, targetN.adjective),
		attackers = {},
		defenders = {},
		startDay = world.day,
	}
	world.wars[id] = war
	Diplomacy.joinWar(world, war, tag, "attackers")
	Diplomacy.joinWar(world, war, target, "defenders")

	-- the target's faction and guarantors defend it
	local targetFaction = targetN.faction and world.factions[targetN.faction]
	if targetFaction then
		for _, m in targetFaction.members do
			if m ~= tag and not Relations.areAllied(world, m, tag) then
				Diplomacy.joinWar(world, war, m, "defenders")
			end
		end
	end
	for otherTag, other in world.nations do
		if not other.eliminated and other.guarantees[target] and otherTag ~= tag
			and not Relations.areAllied(world, otherTag, tag) then
			Diplomacy.joinWar(world, war, otherTag, "defenders")
			local f = other.faction and world.factions[other.faction]
			if f and f.leader == otherTag then
				for _, m in f.members do
					if not Relations.areAllied(world, m, tag) then
						Diplomacy.joinWar(world, war, m, "defenders")
					end
				end
			end
		end
	end
	-- a faction leader brings its faction along
	local ownFaction = nation.faction and world.factions[nation.faction]
	if ownFaction and ownFaction.leader == tag then
		for _, m in ownFaction.members do
			if not table.find(war.defenders, m) then
				Diplomacy.joinWar(world, war, m, "attackers")
			end
		end
	end

	nation.wargoals[target] = nil
	local tension = 10
	if nation.ideology == "Dominion" or nation.ideology == "Collective" then
		tension += 5
	end
	Diplomacy.addTension(world, tension)
	Diplomacy.addOpinion(world, target, tag, -50)
	Relations.invalidate(world)
	Events.push(world, nil, "war", "War declared!",
		string.format("%s has declared war on %s. The %s has begun.", nation.name, targetN.name, war.name))
	return war
end

---------------------------------------------------------------------------
-- Factions
---------------------------------------------------------------------------

function Diplomacy.createFaction(world, nation, name: string)
	if nation.faction then
		return nil, "Already in a faction"
	end
	local id = world.nextIds.faction
	world.nextIds.faction += 1
	local faction = { id = id, name = name, leader = nation.tag, members = { nation.tag } }
	world.factions[id] = faction
	nation.faction = id
	Relations.invalidate(world)
	Events.push(world, nil, "diplomacy", "New alliance", nation.name .. " has founded the " .. name .. ".")
	return faction, nil
end

function Diplomacy.addToFaction(world, faction, tag: string)
	local n = world.nations[tag]
	if not n or n.faction then
		return false
	end
	addUnique(faction.members, tag)
	n.faction = faction.id
	n.pendingInvites = {}
	Relations.invalidate(world)
	-- join the faction leader's ongoing wars
	for _, war in world.wars do
		local side = Relations.sideOf(war, faction.leader)
		if side then
			local otherSide = if side == "attackers" then war.defenders else war.attackers
			if not table.find(otherSide, tag) then
				Diplomacy.joinWar(world, war, tag, side)
			end
		end
	end
	Events.push(world, nil, "diplomacy", "Alliance grows", n.name .. " has joined the " .. faction.name .. ".")
	return true
end

function Diplomacy.leaveFaction(world, tag: string)
	local n = world.nations[tag]
	local faction = n and n.faction and world.factions[n.faction]
	if not faction then
		return
	end
	local i = table.find(faction.members, tag)
	if i then
		table.remove(faction.members, i)
	end
	n.faction = nil
	if #faction.members == 0 then
		world.factions[faction.id] = nil
	elseif faction.leader == tag then
		faction.leader = faction.members[1]
	end
	Relations.invalidate(world)
end

function Diplomacy.aiAcceptsInvite(world, faction, target: string): boolean
	local t = world.nations[target]
	if not t or t.faction or t.eliminated then
		return false
	end
	for _, m in faction.members do
		if Relations.isAtWar(world, target, m) then
			return false
		end
	end
	local need = if t.major then 60 else 10
	return Diplomacy.opinion(world, target, faction.leader) >= need
end

function Diplomacy.aiAcceptsMember(world, faction, requester: string): boolean
	for _, m in faction.members do
		if Relations.isAtWar(world, requester, m) then
			return false
		end
	end
	return Diplomacy.opinion(world, faction.leader, requester) >= 0
end

-- Invite target into the inviter's faction. Returns "joined", "pending" or nil, err
function Diplomacy.invite(world, inviter: string, target: string)
	local n = world.nations[inviter]
	local faction = n.faction and world.factions[n.faction]
	if not faction or faction.leader ~= inviter then
		return nil, "Only a faction leader can invite"
	end
	local t = world.nations[target]
	if not t or t.eliminated or t.faction then
		return nil, "That nation cannot join"
	end
	if Relations.isAtWar(world, inviter, target) then
		return nil, "You are at war with them"
	end
	if t.isPlayer then
		t.pendingInvites[tostring(faction.id)] = { faction = faction.id, from = inviter, day = world.day }
		Events.push(world, target, "diplomacy", "Alliance invitation",
			n.name .. " invites us to join the " .. faction.name .. ".")
		return "pending", nil
	end
	if Diplomacy.aiAcceptsInvite(world, faction, target) then
		Diplomacy.addToFaction(world, faction, target)
		return "joined", nil
	end
	return nil, t.name .. " declined the invitation"
end

function Diplomacy.requestJoin(world, requester: string, leaderTag: string)
	local leader = world.nations[leaderTag]
	local faction = leader and leader.faction and world.factions[leader.faction]
	if not faction then
		return nil, "They do not lead a faction"
	end
	if faction.leader ~= leaderTag then
		leader = world.nations[faction.leader]
	end
	local r = world.nations[requester]
	if r.faction then
		return nil, "Already in a faction"
	end
	if leader.isPlayer then
		leader.pendingJoinRequests[requester] = world.day
		Events.push(world, leader.tag, "diplomacy", "Request to join",
			r.name .. " asks to join the " .. faction.name .. ".")
		return "pending", nil
	end
	if Diplomacy.aiAcceptsMember(world, faction, requester) then
		Diplomacy.addToFaction(world, faction, requester)
		return "joined", nil
	end
	return nil, leader.name .. " refused"
end

---------------------------------------------------------------------------
-- Guarantees, access, relations
---------------------------------------------------------------------------

function Diplomacy.guarantee(world, tag: string, target: string)
	local n = world.nations[tag]
	n.guarantees[target] = true
	Diplomacy.addOpinion(world, target, tag, 20)
	Events.push(world, nil, "diplomacy", "Independence guaranteed",
		n.name .. " guarantees the independence of " .. world.nations[target].name .. ".")
end

function Diplomacy.requestAccess(world, tag: string, target: string)
	local t = world.nations[target]
	if t.isPlayer then
		t.pendingAccessRequests[tag] = world.day
		Events.push(world, target, "diplomacy", "Military access requested",
			world.nations[tag].name .. " requests military access through our territory.")
		return "pending", nil
	end
	if Diplomacy.opinion(world, target, tag) >= 25 then
		t.accessGiven[tag] = true
		return "granted", nil
	end
	return nil, t.name .. " refused military access"
end

---------------------------------------------------------------------------
-- Intervention: join the defending side of someone else's war
---------------------------------------------------------------------------

-- Share of the world's victory points controlled by `tag` and its faction.
function Diplomacy.blocShare(world, tag: string): number
	local n = world.nations[tag]
	local faction = n and n.faction
	local mine, total = 0, 0
	for _, p in world.map.provinces do
		local w = p.vp + 0.2
		total += w
		local o = world.nations[p.owner]
		if p.owner == tag or (faction and o and o.faction == faction) then
			mine += w
		end
	end
	return if total > 0 then mine / total else 0
end

function Diplomacy.canIntervene(world, tag: string, war): (boolean, string?)
	local nation = world.nations[tag]
	if not alive(world, tag) or not war or not world.wars[war.id] then
		return false, "No such war"
	end
	if table.find(war.attackers, tag) or table.find(war.defenders, tag) then
		return false, "Already part of this war"
	end
	if world.tension < Config.INTERVENE_TENSION then
		return false, string.format("World tension must be at least %d%%", Config.INTERVENE_TENSION)
	end
	if nation.pc < Config.INTERVENE_COST then
		return false, "Not enough political capital"
	end
	local anyDefender = false
	for _, d in war.defenders do
		if alive(world, d) then
			anyDefender = true
		end
	end
	if not anyDefender then
		return false, "Nobody left to help"
	end
	for _, a in war.attackers do
		if Relations.areAllied(world, tag, a) then
			return false, "You are allied with the aggressor"
		end
	end
	return true
end

function Diplomacy.intervene(world, tag: string, war)
	local nation = world.nations[tag]
	nation.pc -= Config.INTERVENE_COST
	Diplomacy.joinWar(world, war, tag, "defenders")
	local f = nation.faction and world.factions[nation.faction]
	if f and f.leader == tag then
		for _, m in f.members do
			local allied = false
			for _, a in war.attackers do
				if Relations.areAllied(world, m, a) then
					allied = true
				end
			end
			if not allied then
				Diplomacy.joinWar(world, war, m, "defenders")
			end
		end
	end
	for _, a in war.attackers do
		Diplomacy.addOpinion(world, a, tag, -40)
	end
	Diplomacy.addTension(world, 3)
	Relations.invalidate(world)
	Events.push(world, nil, "war", "Intervention!",
		string.format("%s has entered the %s on the side of the defenders.", nation.name, war.name))
end

---------------------------------------------------------------------------
-- Capitulation
---------------------------------------------------------------------------

function Diplomacy.surrenderProgress(world, tag: string): number
	local total, lost = 0, 0
	for _, p in world.map.provinces do
		if p.owner == tag then
			local w = p.vp + Config.SURRENDER_PROVINCE_WEIGHT
			total += w
			if p.controller ~= tag and Relations.isAtWar(world, tag, p.controller) then
				lost += w
			end
		end
	end
	if total <= 0 then
		return 1
	end
	return lost / total
end

function Diplomacy.surrenderLimit(nation): number
	return Config.CAPITULATION_BASE + Config.CAPITULATION_WAR_SUPPORT * nation.warSupport
end

function Diplomacy.capitulate(world, tag: string)
	local nation = world.nations[tag]
	local provinces = world.map.provinces
	local enemies = {}
	for e in Relations.enemySet(world, tag) do
		if alive(world, e) then
			table.insert(enemies, e)
		end
	end
	table.sort(enemies)
	-- main victor: enemy holding most of the fallen nation's value
	local held = {}
	for _, p in provinces do
		if p.owner == tag and table.find(enemies, p.controller) then
			held[p.controller] = (held[p.controller] or 0) + p.vp + 1
		end
	end
	local victor, best = enemies[1], -1
	for _, e in enemies do
		if (held[e] or 0) > best then
			victor, best = e, held[e] or 0
		end
	end

	if victor then
		for _, st in world.map.states do
			if st.owner == tag then
				local counts = {}
				for _, pid in st.provinces do
					local c = provinces[pid].controller
					if table.find(enemies, c) then
						counts[c] = (counts[c] or 0) + 1
					end
				end
				local newOwner, bc = victor, 0
				for e, c in counts do
					if c > bc or (c == bc and e < newOwner) then
						newOwner, bc = e, c
					end
				end
				st.owner = newOwner
				world._stateDirty[st.id] = true
				for _, pid in st.provinces do
					provinces[pid].owner = newOwner
					provinces[pid].controller = newOwner
					world._provDirty[pid] = true
				end
			end
		end
	end
	-- give back anything the fallen nation occupied
	for _, p in provinces do
		if p.controller == tag and p.owner ~= tag then
			p.controller = p.owner
			world._provDirty[p.id] = true
		end
	end

	for _, div in Military.divisionsOf(world, tag) do
		Military.disband(world, div, false)
	end
	for id, wing in world.airWings do
		if wing.nation == tag then
			world.airWings[id] = nil
		end
	end
	for id, army in world.armies do
		if army.nation == tag then
			world.armies[id] = nil
		end
	end
	for id, tr in world.trades do
		if tr.buyer == tag or tr.seller == tag then
			world.trades[id] = nil
		end
	end
	nation.recruitQueue = {}
	nation.construction = {}
	nation.production = {}
	nation.justifying = nil
	Diplomacy.leaveFaction(world, tag)
	for _, war in world.wars do
		for _, side in { war.attackers, war.defenders } do
			local i = table.find(side, tag)
			if i then
				table.remove(side, i)
			end
		end
	end
	for _, other in world.nations do
		other.guarantees[tag] = nil
		other.accessGiven[tag] = nil
		other.wargoals[tag] = nil
		if other.justifying and other.justifying.target == tag then
			other.justifying = nil
		end
	end
	nation.eliminated = true
	nation.capitulated = true
	nation.capitulatedDay = world.day
	Economy.invalidateOwnership(world)
	Relations.invalidate(world)
	world._provDivs = nil
	world._controlChanged = true
	Diplomacy.addTension(world, 3)
	local victorN = victor and world.nations[victor]
	Events.push(world, nil, "war", nation.name .. " has capitulated",
		string.format("%s has surrendered%s. Its lands have been annexed by the victors.",
			nation.name, if victorN then " to " .. victorN.name else ""))
	Diplomacy.cleanupWars(world)
end

function Diplomacy.cleanupWars(world)
	for id, war in world.wars do
		local function prune(list)
			for i = #list, 1, -1 do
				if not alive(world, list[i]) then
					table.remove(list, i)
				end
			end
		end
		prune(war.attackers)
		prune(war.defenders)
		if #war.attackers == 0 or #war.defenders == 0 then
			world.wars[id] = nil
			Relations.invalidate(world)
			local winners = if #war.attackers > 0 then war.attackers else war.defenders
			local names = {}
			for _, t in winners do
				table.insert(names, world.nations[t].name)
			end
			Events.push(world, nil, "peace", "The " .. war.name .. " is over",
				if #names > 0 then "Victorious: " .. table.concat(names, ", ") .. "." else "No side remains.")
			-- land occupied by nations no longer at war with its owner goes back
			for _, p in world.map.provinces do
				if p.controller ~= p.owner and not Relations.isAtWar(world, p.owner, p.controller) then
					p.controller = p.owner
					world._provDirty[p.id] = true
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Daily
---------------------------------------------------------------------------

function Diplomacy.daily(world)
	for tag, nation in world.nations do
		if not nation.eliminated then
			local j = nation.justifying
			if j then
				if not alive(world, j.target) or Relations.areAllied(world, tag, j.target) then
					nation.justifying = nil
				else
					j.progress += 1
					if j.progress >= j.days then
						nation.wargoals[j.target] = true
						nation.justifying = nil
						Events.push(world, tag, "diplomacy", "War goal justified",
							"We may now declare war on " .. world.nations[j.target].name .. ".")
					end
				end
			end
		end
	end
	-- capitulation checks
	local tags = {}
	for tag, nation in world.nations do
		if not nation.eliminated and Relations.atWar(world, tag) then
			table.insert(tags, tag)
		end
	end
	table.sort(tags)
	for _, tag in tags do
		local nation = world.nations[tag]
		if not nation.eliminated then
			nation.surrender = Diplomacy.surrenderProgress(world, tag)
			if nation.surrender >= Diplomacy.surrenderLimit(nation) then
				Diplomacy.capitulate(world, tag)
			end
		end
	end
	for _, nation in world.nations do
		if not Relations.atWar(world, nation.tag) then
			nation.surrender = 0
		end
	end
	Diplomacy.cleanupWars(world)
	world.tension = math.max(0, world.tension - 0.01)
end

return Diplomacy
