--[[
	Measures one check of a hitbox standing in a detailed street: 400 map parts and 3 characters of
	15 parts each. Works on any build, so two can be compared.

	The counts are what the package asks of the engine. The times cover only the package's own Luau
	code: the engine's query is replaced by a stored result, and its real cost is not included.
]]

local CHECKS = 1000
local FRAME = 1 / 60

local Bench = {}

function Bench.run(Hitbox: any, engine: any)
	local CFrame, Instance, Vector3 = engine.globals.CFrame, engine.globals.Instance, engine.globals.Vector3
	local workspace, counts = engine.globals.workspace, engine.counts

	local function newPart(position, parent)
		local part = Instance.new("Part")
		part.Size = Vector3.new(1, 1, 1)
		part.CFrame = CFrame.new(position)
		part.Parent = parent

		return part
	end

	local street = Instance.new("Folder", workspace)
	for building = 1, 20 do
		local model = Instance.new("Model", street)
		for index = 1, 20 do
			newPart(Vector3.new(building - 10, 0, index - 10), model)
		end
	end

	local characters = Instance.new("Folder", workspace)
	for index = 1, 3 do
		local character = Instance.new("Model", characters)
		for limb = 1, 15 do
			local part = newPart(Vector3.new(index * 3, limb / 5, 0), character)
			character.PrimaryPart = character.PrimaryPart or part
		end
		Instance.new("Humanoid", character)
	end
	local caster = characters:GetChildren()[1]

	local function report(label: string, check: () -> ())
		engine.storeQueries(true)
		check()
		for name in counts do
			counts[name] = 0
		end
		check()
		local perCheck = table.clone(counts)

		local best = math.huge
		for _ = 1, 5 do
			local start = os.clock()
			for _ = 1, CHECKS do
				check()
			end
			best = math.min(best, os.clock() - start)
		end
		engine.storeQueries(false)

		print(
			string.format(
				"%-48s %6.1f us   params %d, parts %d, humanoid lookups %d",
				label,
				best / CHECKS * 1e6,
				perCheck.overlapParams,
				perCheck.partsReturned,
				perCheck.humanoidLookups
			)
		)
	end

	local size, center = Vector3.new(40, 40, 40), CFrame.identity

	local running = Hitbox.new({ Size = size, CFrame = center, Blacklist = { caster } })
	running:Start()
	report("running hitbox, every frame", function()
		engine.step(FRAME)
	end)
	running:Destroy()

	local loose = {}
	for index = 1, 1000 do
		table.insert(loose, newPart(Vector3.new(index, 0, 50), workspace))
	end
	local blacklist = { caster, street, table.unpack(loose, 1, 3) }
	for _, lookingFor in { "Humanoid", "Object" } do
		local measured = Hitbox.new({
			Size = 20,
			CFrame = center,
			SpatialOption = "Magnitude",
			LookingFor = lookingFor,
			Blacklist = blacklist,
		})
		measured:Start()
		report(`running Magnitude, 1000 loose parts, {lookingFor}`, function()
			engine.step(FRAME)
		end)
		measured:Destroy()
	end
	for _, part in loose do
		part:Destroy()
	end

	report("one-shot, a hitbox built and destroyed", function()
		local hitbox = Hitbox.new({ Size = size, CFrame = center, Blacklist = { caster } })
		hitbox:GetParts()
		hitbox:Destroy()
	end)

	if Hitbox.query then
		report("one-shot, query", function()
			Hitbox.query({ Size = size, CFrame = center, Blacklist = { caster } })
		end)
		report("one-shot, query with LookIn", function()
			Hitbox.query({ Size = size, CFrame = center, Blacklist = { caster }, LookIn = { characters } })
		end)
		report("one-shot, cylinder query with LookIn", function()
			Hitbox.query({ Size = 20, Height = 16, CFrame = center, Blacklist = { caster }, LookIn = { characters } })
		end)
	end
end

return Bench
