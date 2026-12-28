--[[
	Runs against any build of Hitbox, in Lune or in Studio.

	`regression` cases describe behaviour that must match 5.0.1.
	`fix` cases describe bugs in 5.0.1, and are expected to fail on it.
	`new` cases describe options 5.0.1 does not have.
]]

local Players = game:GetService("Players")
local ScriptContext = game:GetService("ScriptContext")

type Kind = "regression" | "fix" | "new"
type Case = { name: string, kind: Kind, run: (Hitbox: any) -> () }
type Result = { name: string, kind: Kind, passed: boolean, message: string? }

local ORIGIN = Vector3.new(0, 5000, 0)
local TAG = "HitboxSuite"

local cases: { Case } = {}
local cleanups: { () -> () } = {}

local function define(kind: Kind): (name: string, run: (Hitbox: any) -> ()) -> ()
	return function(name, run)
		table.insert(cases, { name = name, kind = kind, run = run })
	end
end

local regression, fix, new = define("regression"), define("fix"), define("new")

local function expect(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(`{label}: expected {expected}, got {actual}`, 2)
	end
end

local function at(x: number, y: number?, z: number?): CFrame
	return CFrame.new(ORIGIN + Vector3.new(x, y or 0, z or 0))
end

local function own(instance: any): any
	table.insert(cleanups, function()
		instance:Destroy()
	end)

	return instance
end

local function newPart(cframe: CFrame, size: Vector3, parent: any): any
	local part = own(Instance.new("Part"))
	part.Anchored = true
	part.CanCollide = false
	part.Size = size
	part.CFrame = cframe
	part.Parent = parent

	return part
end

local function newFolder(): any
	local folder = own(Instance.new("Folder"))
	folder.Parent = workspace

	return folder
end

-- A 2 stud wide root with an arm that reaches 4 studs out along X.
local function newCharacter(cframe: CFrame, parent: any?): any
	local character = own(Instance.new("Model"))
	local root = newPart(cframe, Vector3.new(2, 2, 2), character)
	root.Name = "HumanoidRootPart"
	newPart(cframe * CFrame.new(2.5, 0, 0), Vector3.new(3, 1, 1), character).Name = "Arm"
	Instance.new("Humanoid").Parent = character
	character.PrimaryPart = root
	character.Parent = parent or workspace

	return character
end

local function newHitbox(Hitbox: any, params: any): any
	return own(Hitbox.new(params))
end

local function newLog(signal: any): { { any } }
	local log = {}
	signal:Connect(function(targets)
		table.insert(log, targets)
	end)

	return log
end

local function names(targets: { any }): string
	local list = {}
	for _, target in targets do
		table.insert(list, target.Name)
	end
	table.sort(list)

	return table.concat(list, " ")
end

local function named(name: string, instance: any): any
	instance.Name = name
	return instance
end

local function frames(count: number)
	for _ = 1, count do
		task.wait()
	end
end

-- Looping over a Janitor directly would call it, which cleans it up.
local function countEntries(map: any): number
	local total = 0
	for _ in next, map do
		total += 1
	end

	return total
end

local function newWorldParams(exclude: { any }): any
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude

	return params
end

regression("a box hits every character it touches, each once", function(Hitbox)
	named("Near", newCharacter(at(0)))
	named("ArmOnly", newCharacter(at(-8)))
	named("Far", newCharacter(at(30)))

	local hitbox = newHitbox(Hitbox, { Size = Vector3.new(10, 10, 10), CFrame = at(0) })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(5)

	expect(#log, 1, "times fired")
	expect(names(log[1]), "ArmOnly Near", "hit")
end)

regression("a sphere hits every character it touches", function(Hitbox)
	named("Near", newCharacter(at(3)))
	named("Far", newCharacter(at(30)))

	local hitbox = own(Hitbox.sphere(5, at(0)))
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(3)

	expect(#log, 1, "times fired")
	expect(names(log[1]), "Near", "hit")
end)

regression("a part's shape is used, and the part itself is left alone", function(Hitbox)
	named("Near", newCharacter(at(0)))
	named("Far", newCharacter(at(30)))
	local source = newPart(at(0), Vector3.new(8, 8, 8), workspace)
	source.CanCollide = true

	local hitbox = newHitbox(Hitbox, { SizeOrPart = source, InitialCframe = source.CFrame, LookingFor = "Humanoid" })
	expect(names(hitbox:GetParts()), "Near", "hit")
	expect(hitbox.SpatialOption, "InPart", "spatial option")
	expect(source.CanCollide, true, "source part collision")
end)

regression("the deprecated parameter names still work", function(Hitbox)
	named("Near", newCharacter(at(0)))
	local hitbox = newHitbox(Hitbox, {
		SizeOrPart = Vector3.new(10, 10, 10),
		InitialCframe = at(0),
		LifeTime = 0.1,
	})
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(3)
	expect(#log, 1, "times fired")

	task.wait(0.2)
	expect(table.find(Hitbox.GetHitboxCache(), hitbox), nil, "cached after its lifetime")
end)

regression("with no DebounceTime a target is hit once, until it is cleared", function(Hitbox)
	newCharacter(at(0))
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0) })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	task.wait(0.3)
	expect(#log, 1, "times fired")

	hitbox:ClearTaggedCharacters()
	frames(3)
	expect(#log, 2, "times fired after clearing")
end)

regression("DebounceTime sets how often a target is hit", function(Hitbox)
	newCharacter(at(0))
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), DebounceTime = 0.3 })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()

	task.wait(0.2)
	expect(#log, 1, "times fired before the cooldown ends")
	task.wait(0.2)
	expect(#log, 2, "times fired after the cooldown ends")
end)

regression("a blacklist excludes characters, and can be edited while running", function(Hitbox)
	local caster = named("Caster", newCharacter(at(0)))
	local target = named("Target", newCharacter(at(1)))
	local late = named("Late", newCharacter(at(50)))

	local blacklist = { caster }
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), Blacklist = blacklist })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(3)
	expect(#log, 1, "times fired")
	expect(log[1][1], target, "hit")

	table.insert(blacklist, late)
	late.PrimaryPart.CFrame = at(0)
	frames(3)
	expect(#log, 1, "times fired after adding to the blacklist")

	table.remove(blacklist, 1)
	frames(3)
	expect(#log, 2, "times fired after removing from the blacklist")
	expect(log[2][1], caster, "hit after removing from the blacklist")
end)

regression("a tag limits what is hit", function(Hitbox)
	named("Tagged", newCharacter(at(0))):AddTag(TAG)
	named("Plain", newCharacter(at(1)))

	for _, spatialOption in { "InRadius", "Magnitude" } do
		local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), Tag = TAG, SpatialOption = spatialOption })
		expect(names(hitbox:GetParts()), "Tagged", spatialOption)
	end
end)

regression("a welded hitbox follows its part", function(Hitbox)
	newCharacter(at(50, 0, -7))
	local mount = newPart(at(0), Vector3.new(1, 1, 1), workspace)

	local hitbox = newHitbox(Hitbox, { Size = Vector3.new(4, 4, 4), CFrame = at(0) })
	hitbox:WeldTo(mount, CFrame.new(0, 0, -7))
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(3)
	expect(#log, 0, "times fired before moving")

	mount.CFrame = at(50)
	frames(3)
	expect(#log, 1, "times fired after moving")
	expect(hitbox.CFrame.Position, at(50, 0, -7).Position, "position")
end)

regression("VelocityPrediction moves a welded hitbox ahead of its part", function(Hitbox)
	local mount = newPart(at(0), Vector3.new(1, 1, 1), workspace)
	mount.AssemblyLinearVelocity = Vector3.new(60, 0, 0)

	for _, predicts in { true, false } do
		local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), VelocityPrediction = predicts })
		hitbox:WeldTo(mount)
		hitbox:Start()
		frames(2)

		local ahead = hitbox.CFrame.Position.X - ORIGIN.X
		expect(math.abs(ahead - (if predicts then 10 else 0)) < 0.01, true, `{ahead} studs ahead`)
	end
end)

regression("Magnitude measures to the pivot of players and workspace characters", function(Hitbox)
	local character = named("Player", newCharacter(at(2), newFolder()))
	named("Npc", newCharacter(at(-2)))
	named("ArmOnly", newCharacter(at(-8)))
	named("InFolder", newCharacter(at(1), newFolder()))

	local player = Players:GetPlayers()[1]
	if player then
		local previous = player.Character
		player.Character = character
		table.insert(cleanups, function()
			player.Character = previous
		end)
	end

	local hitbox = newHitbox(Hitbox, { Size = 6, CFrame = at(0), SpatialOption = "Magnitude" })
	expect(names(hitbox:GetParts()), if player then "Npc Player" else "Npc", "hit")
end)

regression("a dot product limits hits to one direction", function(Hitbox)
	named("Front", newCharacter(at(0, 0, -4)))
	named("Behind", newCharacter(at(0, 0, 4)))
	local facing = newPart(at(0), Vector3.new(1, 1, 1), workspace)

	local function getHit(negative: boolean): string
		return names(newHitbox(Hitbox, {
			Size = 8,
			CFrame = at(0),
			DotProductRequirement = { PartForVector = facing, DotProduct = 0.5, Negative = negative },
		}):GetParts())
	end

	expect(getHit(false), "Front", "hit")
	expect(getHit(true), "Behind", "hit with Negative")
end)

regression("Object mode hits parts", function(Hitbox)
	local folder = newFolder()
	named("Crate", newPart(at(0), Vector3.new(2, 2, 2), workspace))
	named("Ignored", newPart(at(1), Vector3.new(2, 2, 2), folder))

	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), LookingFor = "Object", Blacklist = { folder } })
	local log = newLog(hitbox.HitObject)
	local characterLog = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(3)

	expect(#log, 1, "times fired")
	expect(names(log[1]), "Crate", "hit")
	expect(#characterLog, 0, "OnHit fired")
end)

regression("hit points are where the ray from the center meets the target", function(Hitbox)
	local character = newCharacter(at(10))
	local hitbox = newHitbox(Hitbox, { Size = 15, CFrame = at(0), DetectHitPoints = true })
	local log = newLog(hitbox.OnHitWithPoint)
	hitbox:Start()
	frames(3)

	expect(#log, 1, "times fired")
	expect(log[1][1].Object, character, "object")
	expect((log[1][1].Position - at(9).Position).Magnitude < 0.01, true, "position")
end)

regression("a target exactly at the center is hit, without a hit point", function(Hitbox)
	newCharacter(at(0))
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), DetectHitPoints = true })
	local log, pointLog = newLog(hitbox.OnHit), newLog(hitbox.OnHitWithPoint)
	hitbox:Start()
	frames(3)

	expect(#log, 1, "times fired")
	expect(#pointLog, 0, "times fired with a point")
end)

regression("Stop pauses and Start resumes", function(Hitbox)
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0) })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(2)
	hitbox:Stop()
	newCharacter(at(0))
	frames(3)
	expect(#log, 0, "times fired while stopped")

	hitbox:Start()
	frames(3)
	expect(#log, 1, "times fired after resuming")
end)

regression("GetParts returns targets that were already hit", function(Hitbox)
	newCharacter(at(0))
	local hitbox = own(Hitbox.box(Vector3.new(10, 10, 10), at(0), { DebounceTime = 5 }))
	hitbox:Start()
	frames(3)

	expect(#hitbox:GetParts(), 1, "found")
end)

regression("accessories and held tools do not widen a character", function(Hitbox)
	local character = newCharacter(at(-20))
	for _, className in { "Accessory", "Tool" } do
		local holder = own(Instance.new(className))
		newPart(at(0), Vector3.new(1, 1, 1), holder).Name = "Handle"
		holder.Parent = character
	end

	expect(#newHitbox(Hitbox, { Size = 5, CFrame = at(0) }):GetParts(), 0, "found")
end)

new("a blacklisted limb does not hide the rest of its character", function(Hitbox)
	local folder = newFolder()
	local character = newCharacter(at(0), folder)

	for _, limb in { "Arm", "HumanoidRootPart" } do
		local blacklist = { character:FindFirstChild(limb) }
		local params = { Size = 5, CFrame = at(0), LookIn = { folder }, Blacklist = blacklist }
		expect(#Hitbox.query(params), 1, `found without its {limb}`)
	end
end)

regression("ClearHitboxesByID destroys only the hitboxes with that ID", function(Hitbox)
	local first = newHitbox(Hitbox, { Size = 5, CFrame = at(0), ID = "suite" })
	local second = newHitbox(Hitbox, { Size = 5, CFrame = at(0), ID = "other" })
	Hitbox.ClearHitboxesByID("suite")

	expect(table.find(Hitbox.GetHitboxCache(), first), nil, "matching hitbox")
	expect(table.find(Hitbox.GetHitboxCache(), second) ~= nil, true, "other hitbox")
end)

regression("AutoStart starts, and signals can be connected afterwards", function(Hitbox)
	newCharacter(at(0))
	local log = newLog(newHitbox(Hitbox, { Size = 5, CFrame = at(0), AutoStart = true }).OnHit)
	frames(3)
	expect(#log, 1, "times fired")
end)

regression("Debug shows a part, and Destroy removes it", function(Hitbox)
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), Debug = true })
	local part = hitbox.Part
	expect(part.Parent, workspace, "parent")
	expect(part.Size, Vector3.new(10, 10, 10), "size")

	hitbox:SetCFrame(at(3))
	expect(part.CFrame.Position, at(3).Position, "position")

	hitbox:Destroy()
	expect(part.Parent, nil, "parent after Destroy")
end)

fix("a hitbox can be destroyed from its own OnHit", function(Hitbox)
	newCharacter(at(0))
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0) })
	hitbox.OnHit:Connect(function()
		hitbox:Destroy()
	end)
	hitbox:Start()
	frames(3)

	expect(table.find(Hitbox.GetHitboxCache(), hitbox), nil, "cached")
end)

fix("Destroy can be called again, such as after Lifetime ran out", function(Hitbox)
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), Lifetime = 0.05 })
	hitbox:Start()
	task.wait(0.15)
	hitbox:Destroy()
end)

fix("LinkToInstance removes the hitbox from the cache", function(Hitbox)
	local folder = newFolder()
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0) })
	hitbox:LinkToInstance(folder)
	hitbox:Start()
	folder:Destroy()
	frames(2)

	expect(table.find(Hitbox.GetHitboxCache(), hitbox), nil, "cached")
end)

fix("the factories leave the caller's params alone", function(Hitbox)
	local params = table.freeze({ DebounceTime = 1 })
	own(Hitbox.sphere(5, at(0), params))
	own(Hitbox.box(Vector3.one, at(0), params))
	own(Hitbox.fromPart(newPart(at(0), Vector3.one, workspace), params))
end)

fix("Stop stops a hitbox that was started twice", function(Hitbox)
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), AutoStart = true })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	hitbox:Stop()
	newCharacter(at(0))
	frames(3)

	expect(#log, 0, "times fired")
end)

fix("finished debounces are not kept", function(Hitbox)
	newCharacter(at(0))
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), DebounceTime = 0.03 })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	local before = countEntries(hitbox._janitor)
	task.wait(0.6)

	expect(#log > 5, true, `hit several times ({#log})`)
	expect(countEntries(hitbox._janitor), before, "janitor entries")
end)

fix("clearing a debounce does not shorten the next one", function(Hitbox)
	newCharacter(at(0))
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), DebounceTime = 0.4 })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	task.wait(0.2)
	hitbox:ClearTaggedCharacters()
	task.wait(0.3)

	expect(#log, 2, "times fired")
end)

fix("GetParts finds objects with Magnitude, and does not fire them later", function(Hitbox)
	local crate = named("Crate", newPart(at(0), Vector3.one, workspace))
	local hitbox = newHitbox(Hitbox, {
		Size = 5,
		CFrame = at(0),
		SpatialOption = "Magnitude",
		LookingFor = "Object",
	})
	expect(names(hitbox:GetParts()), "Crate", "found")

	crate.CFrame = at(50)
	local log = newLog(hitbox.HitObject)
	hitbox:Start()
	frames(3)
	expect(#log, 0, "times fired")
end)

fix("GetParts returns targets that were already hit with Magnitude", function(Hitbox)
	newCharacter(at(0))
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), SpatialOption = "Magnitude" })
	hitbox:Start()
	frames(3)

	expect(#hitbox:GetParts(), 1, "found")
end)

fix("a Magnitude hitbox does not hit its own debug part", function(Hitbox)
	local hitbox = newHitbox(Hitbox, {
		Size = 5,
		CFrame = at(0),
		SpatialOption = "Magnitude",
		LookingFor = "Object",
		Debug = true,
	})
	local log = newLog(hitbox.HitObject)
	hitbox:Start()
	frames(3)

	expect(#log, 0, "times fired")
end)

fix("a blacklisted container excludes what is inside it with Magnitude", function(Hitbox)
	local folder = newFolder()
	newCharacter(at(0), folder):AddTag(TAG)
	local hitbox = newHitbox(Hitbox, {
		Size = 5,
		CFrame = at(0),
		SpatialOption = "Magnitude",
		Tag = TAG,
		Blacklist = { folder },
	})

	expect(#hitbox:GetParts(), 0, "found")
end)

fix("a part's hitbox starts at the given CFrame, or at the part", function(Hitbox)
	newCharacter(at(40))
	local source = newPart(at(0), Vector3.new(4, 4, 4), workspace)

	expect(newHitbox(Hitbox, { Part = source }).CFrame.Position, at(0).Position, "default position")
	expect(#newHitbox(Hitbox, { Part = source, CFrame = at(40) }):GetParts(), 1, "found at the CFrame")
end)

fix("hit points reach targets more than 100 studs away", function(Hitbox)
	newCharacter(at(150))
	local hitbox = newHitbox(Hitbox, { Size = 200, CFrame = at(0), DetectHitPoints = true })
	local log = newLog(hitbox.OnHitWithPoint)
	hitbox:Start()
	frames(3)

	expect(#log, 1, "times fired")
end)

new("query checks once and leaves nothing behind", function(Hitbox)
	named("Near", newCharacter(at(0)))
	named("Far", newCharacter(at(30)))
	local source = newPart(at(0), Vector3.new(6, 6, 6), workspace)
	local cached, children = #Hitbox.GetHitboxCache(), #workspace:GetChildren()

	for label, params in
		{
			sphere = { Size = 5 },
			box = { Size = Vector3.new(6, 6, 6) },
			part = { Part = source },
			partBox = { Size = 6, SpatialOption = "InPart" },
			magnitude = { Size = 5, SpatialOption = "Magnitude" },
			cylinder = { Size = 5, Height = 4 },
		} :: { [string]: any }
	do
		params.CFrame = at(0)
		expect(names(Hitbox.query(params)), "Near", label)
	end

	expect(#Hitbox.GetHitboxCache(), cached, "cached hitboxes")
	expect(#workspace:GetChildren(), children, "workspace children")
end)

new("a cylinder measures flat distance and height to the root", function(Hitbox)
	named("Edge", newCharacter(at(-10)))
	named("ArmOnly", newCharacter(at(-10.5)))
	named("Corner", newCharacter(at(0, 8, 10)))
	named("TooHigh", newCharacter(at(0, 8.5)))
	named("TooLow", newCharacter(at(0, -8.5)))

	local params = { Size = 10, Height = 16, CFrame = at(0) }
	expect(names(Hitbox.query(params)), "Corner Edge", "found")

	params.CFrame = at(0) * CFrame.Angles(0, 0, math.pi / 2)
	expect(names(Hitbox.query(params)), "Corner Edge", "found when turned on its side")
end)

new("a cylinder's debug part matches it", function(Hitbox)
	local hitbox = newHitbox(Hitbox, { Size = 10, Height = 4, CFrame = at(0), Debug = true })
	local part = hitbox.Part
	expect(part.Shape, Enum.PartType.Cylinder, "shape")
	expect(part.Size, Vector3.new(4, 20, 20), "size")

	hitbox:SetCFrame(at(5) * CFrame.Angles(1, 0, 0))
	expect(part.CFrame.Position, at(5).Position, "position")
	expect(math.abs(part.CFrame.RightVector.Y) > 0.999, true, "upright")
end)

new("Height needs a radius", function(Hitbox)
	local success = pcall(Hitbox.query, { Size = Vector3.one, Height = 4 })
	expect(success, false, "query with a Vector3 size")
end)

new("LineOfSight skips targets behind a wall", function(Hitbox)
	local characters = newFolder()
	named("Open", newCharacter(at(-6), characters))
	named("Covered", newCharacter(at(6), characters))
	newPart(at(3), Vector3.new(1, 10, 10), workspace)

	local params: any = { Size = 10, Height = 10, CFrame = at(0), LookIn = { characters } }
	expect(names(Hitbox.query(params)), "Covered Open", "found without it")

	params.LineOfSight = { Params = newWorldParams({ characters }) }
	for _, height in { 10, false } do
		params.Height = height or nil
		expect(names(Hitbox.query(params)), "Open", if height then "cylinder" else "sphere")
	end
end)

new("LineOfSight can start above a low ledge", function(Hitbox)
	local character = newCharacter(at(6, 2))
	newPart(at(1, 0.5), Vector3.new(1, 1, 10), workspace)

	local sight = { Params = newWorldParams({ character }), StartHeight = nil :: number? }
	local params = { Size = 10, Height = 10, CFrame = at(0), LineOfSight = sight }
	expect(#Hitbox.query(params), 0, "found from the ground")

	sight.StartHeight = 1.5
	expect(#Hitbox.query(params), 1, "found from above the ledge")
end)

new("a target does not block its own line of sight", function(Hitbox)
	local character = newCharacter(at(6))
	local crate = newPart(at(0, 0, 6), Vector3.new(2, 2, 2), workspace)
	local params: any = { Size = 10, Height = 10, CFrame = at(0), LineOfSight = { Params = newWorldParams({}) } }
	expect(Hitbox.query(params)[1], character, "character")

	params.LookingFor = "Object"
	params.LookIn = { crate }
	expect(Hitbox.query(params)[1], crate, "object")
end)

new("Filter decides which targets count, before they are debounced", function(Hitbox)
	local character = newCharacter(at(0))
	local isAllowed = false
	local calls = 0
	local hitbox = newHitbox(Hitbox, {
		Size = 5,
		CFrame = at(0),
		Filter = function(target)
			expect(target, character, "filter argument")
			calls += 1
			return isAllowed
		end,
	})
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(3)
	expect(#log, 0, "times fired while refused")

	isAllowed = true
	frames(3)
	expect(#log, 1, "times fired once allowed")

	local callsAtHit = calls
	frames(3)
	expect(calls, callsAtHit, "filter calls while debounced")
	expect(#hitbox:GetParts(), 1, "found by GetParts")
end)

new("Filter can destroy the hitbox", function(Hitbox)
	for index = 1, 2 do
		newPart(at(index), Vector3.one, workspace)
	end

	for _, spatialOption in { "InRadius", "Magnitude" } do
		local hitbox
		hitbox = newHitbox(Hitbox, {
			Size = 5,
			CFrame = at(0),
			SpatialOption = spatialOption,
			LookingFor = "Object",
			LineOfSight = { Params = newWorldParams({}) },
			Filter = function()
				hitbox:Destroy()
				return true
			end,
		})
		local log = newLog(hitbox.HitObject)
		hitbox:Start()
		frames(3)
		expect(#log, 0, `{spatialOption} times fired`)
	end
end)

fix("a destroyed hitbox cannot start again", function(Hitbox)
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0) })
	hitbox:Destroy()

	local _, message = pcall(function()
		hitbox:Start()
	end)
	expect(string.find(tostring(message), "destroyed hitbox") ~= nil, true, "a clear error")
	expect(hitbox.RunServiceConnection, nil, "connection")
end)

new("LookIn finds characters inside a folder", function(Hitbox)
	local folder = newFolder()
	named("InFolder", newCharacter(at(0), folder))
	local listed = named("Listed", newCharacter(at(1), newFolder()))
	named("Elsewhere", newCharacter(at(2)))

	for label, params in
		{
			sphere = { Size = 5 },
			box = { Size = Vector3.new(9, 9, 9) },
			magnitude = { Size = 5, SpatialOption = "Magnitude" },
			cylinder = { Size = 5, Height = 4 },
		} :: { [string]: any }
	do
		params.CFrame = at(0)
		params.LookIn = { folder, listed }
		expect(names(Hitbox.query(params)), "InFolder Listed", label)

		params.Blacklist = { folder }
		expect(names(Hitbox.query(params)), "Listed", `{label} with a blacklist`)

		params.LookIn = {}
		expect(#Hitbox.query(params), 0, `{label} with an empty list`)
	end
end)

new("LookIn can be edited while running", function(Hitbox)
	local lookIn = { newFolder() }
	newCharacter(at(0))
	local late = newCharacter(at(0), newFolder())
	local hitbox = newHitbox(Hitbox, { Size = 5, CFrame = at(0), LookIn = lookIn })
	local log = newLog(hitbox.OnHit)
	hitbox:Start()
	frames(3)
	expect(#log, 0, "times fired")

	table.insert(lookIn, late)
	frames(3)
	expect(#log, 1, "times fired after adding")
	expect(log[1][1], late, "hit")
end)

new("CheckInterval spaces out the checks, starting at once", function(Hitbox)
	newCharacter(at(0))
	local checks = 0
	local hitbox = newHitbox(Hitbox, {
		Size = 5,
		Height = 4,
		CFrame = at(0),
		CheckInterval = 0.25,
		Filter = function()
			checks += 1
			return false
		end,
	})
	hitbox:Start()
	frames(3)
	expect(checks, 1, "checks at the start")

	task.wait(1.05)
	expect(checks >= 4 and checks <= 6, true, `{checks} checks after a second is about 5`)
end)

new("a query matches the flat distance, height and sight rule it was built for", function(Hitbox)
	local PADDING, HALF_HEIGHT, SIGHT_HEIGHT, RADIUS = 1.5, 8, 1.5, 15
	local characters = newFolder()
	local random = Random.new(7)
	for index = 1, 60 do
		local position = at(random:NextNumber(-20, 20), random:NextNumber(-11, 11), random:NextNumber(-20, 20))
		named(`C{index}`, newCharacter(position, characters))
	end
	for _ = 1, 6 do
		newPart(
			at(random:NextNumber(-12, 12), 0, random:NextNumber(-12, 12)),
			Vector3.new(1, 14, random:NextNumber(4, 10)),
			workspace
		)
	end

	local center = at(0).Position
	local worldParams = newWorldParams({ characters })
	local expected, covered = {}, 0
	for _, character in characters:GetChildren() do
		local root = character.PrimaryPart
		local offset = root.Position - center
		if Vector3.new(offset.X, 0, offset.Z).Magnitude > RADIUS + PADDING or math.abs(offset.Y) > HALF_HEIGHT then
			continue
		end

		local eye = center + Vector3.new(0, SIGHT_HEIGHT, 0)
		if workspace:Raycast(eye, root.Position - eye, worldParams) then
			covered += 1
		else
			table.insert(expected, character)
		end
	end
	expect(#expected > 5 and covered > 5, true, `a useful mix ({#expected} open, {covered} covered)`)

	expect(
		names(Hitbox.query({
			Size = RADIUS + PADDING,
			Height = HALF_HEIGHT * 2,
			CFrame = CFrame.new(center),
			LookIn = { characters },
			LineOfSight = { Params = worldParams, StartHeight = SIGHT_HEIGHT },
		})),
		names(expected),
		"found"
	)
end)

local Suite = {}

function Suite.run(Hitbox: any): { Result }
	local results: { Result } = {}
	local scriptError: string? = nil
	local connection = ScriptContext.Error:Connect(function(message)
		scriptError = scriptError or message
	end)

	for _, case in cases do
		scriptError = nil
		local passed, message = pcall(case.run, Hitbox)
		for index = #cleanups, 1, -1 do
			pcall(cleanups[index])
		end
		table.clear(cleanups)
		frames(2)

		if passed and scriptError then
			passed, message = false, `script error: {scriptError}`
		end

		table.insert(results, {
			name = case.name,
			kind = case.kind,
			passed = passed,
			message = if passed then nil else tostring(message),
		})
	end
	connection:Disconnect()

	return results
end

return Suite
