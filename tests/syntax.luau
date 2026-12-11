-- Compiles every source file to catch syntax errors.
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local failures = 0
local count = 0
local function walk(dir)
	for _, name in fs.readDir(dir) do
		local path = dir .. "/" .. name
		if fs.isDir(path) then
			walk(path)
		elseif string.sub(name, -5) == ".luau" then
			count += 1
			local ok, err = pcall(luau.compile, fs.readFile(path))
			if not ok then
				failures += 1
				print("FAIL " .. path .. ": " .. tostring(err))
			end
		end
	end
end
walk("src")
walk("tests")
print(string.format("%d files, %d failures", count, failures))
if failures > 0 then
	error("syntax errors")
end
