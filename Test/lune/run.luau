--[[
	lune run Test/lune/run [--packages <dir>] [--hitbox <src dir>] [--bench]

	`--packages` is a Wally `Packages` folder that holds the dependencies.
	`--hitbox` runs another build, such as an older version, for comparison.
	`--bench` measures the cost of a check instead of running the suite.
]]

local process = require("@lune/process")

local Bench = require("./bench")
local Engine = require("./engine")
local Loader = require("./loader")

local options = { packages = "src/Packages", hitbox = "src", bench = false }
local index = 1
while index <= #process.args do
	local name = process.args[index]:gsub("^%-%-", "")
	assert(options[name] ~= nil, `Unknown option {process.args[index]}`)
	if name == "bench" then
		options.bench = true
		index += 1
	else
		options[name] = process.args[index + 1]
		index += 2
	end
end

local engine = Engine.new()
local packages = Loader.mount(nil, "Packages", options.packages)
Loader.mount(packages, "HitboxUnderTest", options.hitbox)
Loader.mount(packages, "Test", "Test")

local requireNode = Loader.newRequire(engine.globals)
local Hitbox = requireNode(packages.HitboxUnderTest)

if options.bench then
	engine.stop()
	Bench.run(Hitbox, engine)
	process.exit(0)
end

local hasFailed = false
local passed, total = { regression = 0, fix = 0, new = 0 }, { regression = 0, fix = 0, new = 0 }
for _, result in requireNode(packages.Test.suite).run(Hitbox) do
	total[result.kind] += 1
	if result.passed then
		passed[result.kind] += 1
	else
		hasFailed = true
		print(`  FAIL [{result.kind}] {result.name}\n       {result.message:match("^[^\n]*")}`)
	end
end

print(`regression {passed.regression}/{total.regression}, fix {passed.fix}/{total.fix}, new {passed.new}/{total.new}`)
engine.stop()
process.exit(if hasFailed then 1 else 0)
