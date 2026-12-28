--[[
	A small stand-in for the parts of the Roblox engine that Hitbox touches, so the suite can run
	from the command line. Vectors and CFrames come from Lune. Parts are treated as boxes, and
	spatial queries are exact against those boxes.

	Where this and the real engine disagree, the engine is right: Test/README.md covers running the
	same suite in Studio.
]]

local roblox = require("@lune/roblox")
local task = require("@lune/task")

local CFrame, Enum, Vector3 = roblox.CFrame, roblox.Enum, roblox.Vector3

local SUPERCLASS = {
	DataModel = "Instance",
	Players = "Instance",
	Player = "Instance",
	Folder = "Instance",
	Humanoid = "Instance",
	Accessory = "Instance",
	PVInstance = "Instance",
	BasePart = "PVInstance",
	Part = "BasePart",
	Model = "PVInstance",
	Workspace = "Model",
	Tool = "Model",
}

-- Lune has no Random, and the suite only needs repeatable numbers.
local function createRandom()
	return {
		new = function(seed: number)
			local state = seed
			return {
				NextNumber = function(_, minimum: number, maximum: number): number
					state = (state * 16807) % 2147483647
					return minimum + (maximum - minimum) * state / 2147483647
				end,
			}
		end,
	}
end

local Engine = {}

function Engine.new()
	local typeNames = setmetatable({}, { __mode = "k" })
	local instanceData = setmetatable({}, { __mode = "k" })
	local counts = { overlapParams = 0, humanoidLookups = 0, partsReturned = 0, raycasts = 0 }
	local game, workspace

	local Connection = {}
	Connection.__index = Connection

	function Connection:Disconnect()
		if self.Connected then
			self.Connected = false
			table.remove(self.connections, table.find(self.connections, self))
		end
	end

	local EngineSignal = {}
	EngineSignal.__index = EngineSignal

	local function newSignal()
		local signal = setmetatable({ connections = {} }, EngineSignal)
		typeNames[signal] = "RBXScriptSignal"

		return signal
	end

	function EngineSignal:Connect(callback)
		local connection =
			setmetatable({ Connected = true, connections = self.connections, callback = callback }, Connection)
		typeNames[connection] = "RBXScriptConnection"
		table.insert(self.connections, connection)

		return connection
	end

	local scriptErrors = newSignal()

	local fire
	function fire(signal, ...)
		for _, connection in table.clone(signal.connections) do
			if connection.Connected then
				task.spawn(function(...)
					local success, message = pcall(connection.callback, ...)
					if not success then
						fire(scriptErrors, tostring(message))
					end
				end, ...)
			end
		end
	end

	local Instance = {}
	local methods = {}
	local instanceMeta = {}

	function instanceMeta.__index(instance, key)
		local method = methods[key]
		if method then
			return method
		end

		local data = instanceData[instance]
		if key == "Position" and data.properties.CFrame then
			return data.properties.CFrame.Position
		elseif key == "Parent" or key == "Destroying" then
			return data[key]
		end

		return data.properties[key]
	end

	function instanceMeta.__newindex(instance, key, value)
		local data = instanceData[instance]
		if key == "Parent" then
			if data.Parent == value then
				return
			end
			if data.isDestroyed then
				error(`The Parent property of {data.properties.Name} is locked`, 2)
			end
			if data.Parent then
				local siblings = instanceData[data.Parent].children
				table.remove(siblings, table.find(siblings, instance))
			end
			data.Parent = value
			if value then
				table.insert(instanceData[value].children, instance)
			end
		elseif key == "Position" then
			data.properties.CFrame = CFrame.new(value) * data.properties.CFrame.Rotation
		else
			data.properties[key] = value
		end
	end

	function instanceMeta.__tostring(instance)
		return instanceData[instance].properties.Name
	end

	function Instance.new(className: string, parent)
		assert(SUPERCLASS[className], `The mock engine has no class {className}`)

		local instance = setmetatable({}, instanceMeta)
		typeNames[instance] = "Instance"
		instanceData[instance] = {
			children = {},
			tags = {},
			properties = { Name = className, ClassName = className },
			Destroying = newSignal(),
		}
		if instance:IsA("BasePart") then
			instance.CFrame = CFrame.identity
			instance.Size = Vector3.new(4, 1, 2)
			instance.CanQuery = true
			instance.AssemblyLinearVelocity = Vector3.zero
			instance.Material = Enum.Material.Plastic
		end
		instance.Parent = parent

		return instance
	end

	function methods:IsA(className: string): boolean
		local current = self.ClassName
		while current do
			if current == className then
				return true
			end
			current = SUPERCLASS[current]
		end

		return false
	end

	function methods:GetChildren()
		return table.clone(instanceData[self].children)
	end

	function methods:GetDescendants()
		local list = {}
		for _, child in instanceData[self].children do
			table.insert(list, child)
			table.move(child:GetDescendants(), 1, #child:GetDescendants(), #list + 1, list)
		end

		return list
	end

	function methods:FindFirstChildOfClass(className: string)
		counts.humanoidLookups += 1
		for _, child in instanceData[self].children do
			if child.ClassName == className then
				return child
			end
		end

		return nil
	end

	function methods:IsDescendantOf(ancestor): boolean
		local parent = self.Parent
		while parent do
			if parent == ancestor then
				return true
			end
			parent = parent.Parent
		end

		return false
	end

	function methods:GetPivot()
		if self:IsA("BasePart") then
			return self.CFrame
		end

		return if self.PrimaryPart then self.PrimaryPart.CFrame else self.WorldPivot or CFrame.identity
	end

	function methods:HasTag(tag: string): boolean
		return instanceData[self].tags[tag] == true
	end

	function methods:AddTag(tag: string)
		instanceData[self].tags[tag] = true
	end

	function methods:Clone()
		local data = instanceData[self]
		local clone = Instance.new(self.ClassName)
		instanceData[clone].properties = table.clone(data.properties)
		instanceData[clone].tags = table.clone(data.tags)
		for _, child in data.children do
			child:Clone().Parent = clone
		end

		return clone
	end

	function methods:Destroy()
		local data = instanceData[self]
		if data.isDestroyed then
			return
		end

		fire(data.Destroying)
		self.Parent = nil
		data.isDestroyed = true
		for _, connection in table.clone(data.Destroying.connections) do
			connection:Disconnect()
		end
		for _, child in table.clone(data.children) do
			child:Destroy()
		end
	end

	local function newParamsClass(onNew)
		return {
			new = function()
				onNew()
				return { FilterType = Enum.RaycastFilterType.Exclude, FilterDescendantsInstances = {} }
			end,
		}
	end

	local function passesFilter(part, params): boolean
		if not part.CanQuery then
			return false
		end

		local isListed = false
		for _, instance in params.FilterDescendantsInstances do
			if part == instance or part:IsDescendantOf(instance) then
				isListed = true
				break
			end
		end

		return isListed == (params.FilterType == Enum.RaycastFilterType.Include)
	end

	-- Lets the bench leave out the cost of this file's own queries. Only valid while every query is the same.
	local storesQueries = false
	local storedQuery = nil

	local function query(params, isTouching)
		if storedQuery then
			counts.partsReturned += #storedQuery
			return table.clone(storedQuery)
		end

		local found = {}
		for _, instance in workspace:GetDescendants() do
			if instance:IsA("BasePart") and passesFilter(instance, params) and isTouching(instance) then
				table.insert(found, instance)
			end
		end
		counts.partsReturned += #found
		if storesQueries then
			storedQuery = found
		end

		return found
	end

	local function getAxes(cframe)
		return { cframe.RightVector, cframe.UpVector, cframe.LookVector }
	end

	local function boxesTouch(cframeA, sizeA, cframeB, sizeB): boolean
		local axesA, axesB = getAxes(cframeA), getAxes(cframeB)
		local axes = { table.unpack(axesA) }
		table.move(axesB, 1, 3, 4, axes)
		for _, a in axesA do
			for _, b in axesB do
				table.insert(axes, a:Cross(b))
			end
		end

		local offset = cframeB.Position - cframeA.Position
		for _, axis in axes do
			local reach = 0
			for index, name in { "X", "Y", "Z" } do
				reach += math.abs(axesA[index]:Dot(axis)) * sizeA[name] / 2
				reach += math.abs(axesB[index]:Dot(axis)) * sizeB[name] / 2
			end
			if math.abs(offset:Dot(axis)) > reach + 1e-6 then
				return false
			end
		end

		return true
	end

	function methods:GetPartBoundsInBox(cframe, size, params)
		assert(typeof(size) == "Vector3", "GetPartBoundsInBox needs a Vector3")
		return query(params, function(part)
			return boxesTouch(cframe, size, part.CFrame, part.Size)
		end)
	end

	function methods:GetPartBoundsInRadius(position, radius, params)
		assert(type(radius) == "number", "GetPartBoundsInRadius needs a number")
		return query(params, function(part)
			local offset = part.CFrame:PointToObjectSpace(position)
			local half = part.Size / 2
			local gap = Vector3.new(
				math.max(math.abs(offset.X) - half.X, 0),
				math.max(math.abs(offset.Y) - half.Y, 0),
				math.max(math.abs(offset.Z) - half.Z, 0)
			)
			return gap.Magnitude <= radius
		end)
	end

	function methods:GetPartsInPart(area, params)
		return query(params, function(part)
			return part ~= area and boxesTouch(area.CFrame, area.Size, part.CFrame, part.Size)
		end)
	end

	local function rayEntry(part, origin, direction): number?
		local localOrigin = part.CFrame:PointToObjectSpace(origin)
		local localDirection = part.CFrame:VectorToObjectSpace(direction)
		local entry, exit = -math.huge, math.huge
		for _, axis in { "X", "Y", "Z" } do
			local half, from, step = part.Size[axis] / 2, localOrigin[axis], localDirection[axis]
			if math.abs(step) < 1e-9 then
				if math.abs(from) > half then
					return nil
				end
				continue
			end

			local near, far = (-half - from) / step, (half - from) / step
			entry, exit = math.max(entry, math.min(near, far)), math.min(exit, math.max(near, far))
		end

		return if entry <= exit and entry >= 0 and entry <= 1 then entry else nil
	end

	function methods:Raycast(origin, direction, params)
		counts.raycasts += 1
		local nearest, hit = math.huge, nil
		for _, part in
			query(params, function()
				return true
			end)
		do
			local entry = rayEntry(part, origin, direction)
			if entry and entry < nearest then
				nearest, hit = entry, part
			end
		end

		if not hit then
			return nil
		end

		return {
			Instance = hit,
			Position = origin + direction * nearest,
			Normal = -direction.Unit,
			Material = hit.Material,
		}
	end

	game = Instance.new("DataModel")
	workspace = Instance.new("Workspace", game)
	local players = Instance.new("Players", game)
	Instance.new("Player", players)

	function methods:GetPlayers()
		return players:GetChildren()
	end

	function methods:GetPlayerFromCharacter(character)
		for _, player in players:GetChildren() do
			if player.Character == character then
				return player
			end
		end

		return nil
	end

	local CollectionService = {}

	function CollectionService:HasTag(instance, tag: string): boolean
		return instance:HasTag(tag)
	end

	function CollectionService:GetTagged(tag: string)
		local tagged = {}
		for _, instance in game:GetDescendants() do
			if instance:HasTag(tag) then
				table.insert(tagged, instance)
			end
		end

		return tagged
	end

	local RunService = { Heartbeat = newSignal() }

	function RunService:IsServer(): boolean
		return true
	end

	local services = {
		ScriptContext = { Error = scriptErrors },
		CollectionService = CollectionService,
		Players = players,
		RunService = RunService,
		Workspace = workspace,
	}

	function methods:GetService(name: string)
		return services[name] or error(`The mock engine has no service {name}`, 2)
	end

	local frameThread = task.spawn(function()
		while true do
			fire(RunService.Heartbeat, task.wait())
		end
	end)

	return {
		counts = counts,
		step = function(deltaTime: number)
			fire(RunService.Heartbeat, deltaTime)
		end,
		storeQueries = function(enabled: boolean)
			storesQueries, storedQuery = enabled, nil
		end,
		stop = function()
			task.cancel(frameThread)
		end,
		globals = {
			CFrame = CFrame,
			Color3 = roblox.Color3,
			Enum = Enum,
			Instance = Instance,
			OverlapParams = newParamsClass(function()
				counts.overlapParams += 1
			end),
			RaycastParams = newParamsClass(function() end),
			Random = createRandom(),
			Vector3 = Vector3,
			game = game,
			task = task,
			typeof = function(value): string
				return typeNames[value] or typeof(value)
			end,
			workspace = workspace,
		},
	}
end

return Engine
