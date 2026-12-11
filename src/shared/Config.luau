--[[
	Config: global balance numbers and game settings.
	Tweak these to change the pace and feel of a campaign.
]]

local Config = {}

Config.GAME_NAME = "WarHeart"
Config.VERSION = "0.1.0"

-- Map --------------------------------------------------------------------
Config.MAP_SEED = 7331
Config.MAP_WIDTH = 46 -- hex columns
Config.MAP_HEIGHT = 32 -- hex rows
Config.LAND_FRACTION = 0.64
Config.HEX_RADIUS = 4 -- studs, centre to corner
Config.PROVINCE_KM = 75 -- distance between neighbouring province centres
Config.STATE_TARGET_SIZE = 5 -- provinces per state (approx.)

-- Time --------------------------------------------------------------------
Config.START_YEAR = 932
Config.END_DAY = 365 * 10 -- the campaign ends on 1 Jan 942 AC
-- Real seconds per game hour at each speed (1..5)
Config.SPEED_SECONDS_PER_HOUR = { 0.25, 0.125, 0.0625, 0.03, 0.012 }
Config.DEFAULT_SPEED = 2
Config.MAX_HOURS_PER_FRAME = 12

-- Politics ----------------------------------------------------------------
Config.BASE_PC_GAIN = 2 -- political capital per day
Config.PC_CAP = 1500
Config.LAW_CHANGE_COST = 150
Config.ADVISOR_COST = 150
Config.MAX_POLITICAL_ADVISORS = 3
Config.MAX_MILITARY_ADVISORS = 2
Config.AGENDA_DEFAULT_DAYS = 50
Config.START_TENSION = 6

-- Diplomacy -----------------------------------------------------------------
Config.JUSTIFY_BASE_COST = 50
Config.JUSTIFY_DAYS = 30
Config.CREATE_FACTION_COST = 25
Config.GUARANTEE_COST = 25
Config.IMPROVE_RELATIONS_COST = 25
Config.ACCESS_COST = 10
Config.INTERVENE_COST = 50 -- political capital to join a defensive war
Config.INTERVENE_TENSION = 40 -- world tension needed to intervene
Config.AI_INTERVENE_SHARE = 0.32 -- AI rallies against an aggressor bloc above this VP share
-- Minimum world tension (0-100) before an ideology may justify war goals
Config.JUSTIFY_TENSION = {
	Republic = 50,
	Crown = 20,
	Collective = 0,
	Dominion = 0,
	Unaligned = 30,
}

-- Economy -------------------------------------------------------------------
Config.CONSTRUCTION_PER_FACTORY = 5 -- construction points per civilian factory per day
Config.MAX_FACTORIES_PER_PROJECT = 15
Config.PRODUCTION_PER_FACTORY = 4.0 -- industrial capacity per military factory per day (at 100% efficiency)
Config.EFFICIENCY_START = 0.10
Config.EFFICIENCY_BASE_CAP = 0.50
Config.EFFICIENCY_GROWTH = 0.035 -- fraction of the gap to the cap closed per day
Config.MAX_FACTORIES_PER_LINE = 40
Config.RESOURCES_PER_TRADE_FACTORY = 8 -- units of a resource bought per civilian factory paid
Config.RESOURCE_SHORTAGE_PENALTY = 0.75 -- output lost when a line has none of its resources
Config.NON_CORE_FACTORY_SHARE = 0.5 -- share of factories in conquered (non-core) states that work
Config.MAX_INFRA = 5
Config.MAX_FORT = 5
Config.START_CAPITAL_FORT = 2
Config.START_MINOR_FORT = 1
Config.BASE_BUILDING_SLOTS_MAX = 12

-- Military ------------------------------------------------------------------
Config.BASE_COMBAT_WIDTH = 60
Config.MAX_LINE_BATTALIONS = 10
Config.MAX_SUPPORT_COMPANIES = 5
Config.TEMPLATE_EDIT_XP = 5 -- army XP per changed battalion
Config.TEMPLATE_EDIT_MAX_XP = 40
Config.ORG_RECOVERY_PER_HOUR = 0.018 -- fraction of max org
Config.ORG_RECOVERY_MOVING = 0.006
Config.ENTRENCH_PER_HOUR = 0.04
Config.ENTRENCH_MAX = 10
Config.ENTRENCH_DAMAGE_REDUCTION = 0.025 -- per entrenchment level
Config.REINFORCE_RATE = 0.12 -- fraction of missing equipment/manpower refilled per day
Config.ATTACK_ODDS = 1.25 -- estimated odds the army AI wants before attacking
Config.ATTACK_ODDS_MIN = 0.7
Config.ATTACK_ODDS_STALL_DROP = 0.04 -- per day without any attack
Config.HOSTILE_MOVE_MULT = 2.2 -- advancing into enemy-held land is slower (securing the area)
Config.STRAT_REDEPLOY_SPEED = 4
Config.DAMAGE_ORG_PER_HIT = 0.12
Config.DAMAGE_HP_PER_HIT = 0.09
Config.HIT_CHANCE_DEFENDED = 0.1
Config.HIT_CHANCE_UNDEFENDED = 0.4
Config.SHATTER_STRENGTH = 0.08 -- broken divisions weaker than this are destroyed
Config.FORT_PENALTY = 0.15 -- attacker penalty per fort level
Config.MAX_DIVISIONS_PER_ARMY = 24
Config.GENERAL_SKILL_BONUS = 0.04
Config.EXERCISE_XP_PER_DIVISION = 0.03
Config.BASE_ARMY_XP_GAIN = 0.2

-- Supply --------------------------------------------------------------------
Config.SUPPLY_BASE = 2.0
Config.SUPPLY_PER_INFRA = 1.4
Config.SUPPLY_DISTANCE_FALLOFF = 0.035
Config.OUT_OF_SUPPLY_ATTRITION = 0.01 -- fraction of HP lost per day with no supply

-- Air -------------------------------------------------------------------------
Config.AIR_WING_SIZE = 50
Config.AIR_ZONES_X = 5
Config.AIR_ZONES_Y = 3

-- Capitulation ----------------------------------------------------------------
Config.CAPITULATION_BASE = 0.5
Config.CAPITULATION_WAR_SUPPORT = 0.35
Config.SURRENDER_PROVINCE_WEIGHT = 0.6 -- every province counts this much on top of its VP

-- Victory ----------------------------------------------------------------------
Config.VICTORY_VP_SHARE = 0.6 -- a faction holding this share of all victory points wins
-- ...provided it took at least this share of all victory points in war, so
-- allying alone cannot win the campaign
Config.VICTORY_CONQUEST_SHARE = 0.1

return Config
