--[[
	Offline module loader for running WarHeart's shared Luau modules under Lune.

	Roblox modules require each other through Instances (require(script.Parent.X)).
	This loader gives every module a fake `script` object whose children map to
	files on disk, so the exact same source runs in Studio and in tests.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Loader = {}

local cache = {}
local RefMeta = {}

local function makeRef(path: string)
	return setmetatable({ __path = path }, RefMeta)
end

local function dirname(path: string): string
	local d = string.match(path, "^(.*)/[^/]+$")
	return d or "."
end

local function basename(path: string): string
	return string.match(path, "([^/]+)$") or path
end

RefMeta.__index = function(self, key)
	local path = rawget(self, "__path")
	if key == "Parent" then
		return makeRef(dirname(path))
	elseif key == "Name" then
		return basename(path)
	end
	return makeRef(path .. "/" .. key)
end

RefMeta.__tostring = function(self)
	return "Ref(" .. rawget(self, "__path") .. ")"
end

local function resolve(path: string): (string?, string?)
	if fs.isFile(path .. ".luau") then
		return path .. ".luau", path
	elseif fs.isFile(path .. ".lua") then
		return path .. ".lua", path
	elseif fs.isFile(path .. "/init.luau") then
		return path .. "/init.luau", path
	end
	return nil, nil
end

local customRequire

local function loadModule(path: string)
	if cache[path] ~= nil then
		return cache[path]
	end
	local file, scriptPath = resolve(path)
	if not file then
		error("WarHeart loader: cannot resolve module " .. path, 2)
	end
	local source = fs.readFile(file)
	local env = {
		script = makeRef(scriptPath :: string),
		require = customRequire,
	}
	local chunk = luau.load(source, {
		debugName = file,
		environment = env,
	})
	local result = chunk()
	cache[path] = result
	return result
end

customRequire = function(target)
	if type(target) == "table" and rawget(target, "__path") then
		return loadModule(rawget(target, "__path"))
	end
	return require(target)
end

function Loader.ref(path: string)
	return makeRef(path)
end

function Loader.require(path: string)
	return loadModule(path)
end

-- Compile a file without running it (syntax check)
function Loader.compileCheck(file: string): (boolean, string?)
	local source = fs.readFile(file)
	local ok, err = pcall(luau.compile, source)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

return Loader
