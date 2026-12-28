--!strict
--[[
	Quick Start:
		local Hitbox = require(path.to.Hitbox)
		
		-- Sphere hitbox (simplest)
		local hit = Hitbox.sphere(10, character.HumanoidRootPart.CFrame)
		hit.OnHit:Connect(function(characters) ... end)
		hit:Start()
		
		-- Box hitbox
		local hit = Hitbox.box(Vector3.new(10, 5, 10), CFrame.new(0, 5, 0))
		
		-- Full constructor (all params optional except size)
		local hit = Hitbox.new({
			Size = Vector3.new(10, 10, 10),
			CFrame = CFrame.new(0, 5, 0),
			DebounceTime = 0.5,
			Lifetime = 5,
			Debug = true,
		})

		-- One-shot check, with no hitbox left behind
		local characters = Hitbox.query({ Size = 15, Height = 16, CFrame = CFrame.new(0, 5, 0) })
]]

local RunService = game:GetService("RunService")

local Constants = require(script.Constants)
local Detection = require(script.Detection)
local Types = require(script.Types)

local Packages = script.Parent
local Signal = require(Packages.Signal)
local Janitor = require(Packages.Janitor)

-- Cache
local HitboxCache: { Types.Hitbox } = {}

-- Cylinder parts run along their X axis
local CYLINDER_ROTATION = CFrame.Angles(0, 0, math.pi / 2)

--[[ Helper Functions ]]

local function getPartCFrame(area: Types.Area): CFrame
	if area.Height then
		return CFrame.new(area.CFrame.Position) * CYLINDER_ROTATION
	end
	return area.CFrame
end

local function newPart(area: Types.Area): Part
	local part = Instance.new("Part")
	part.Name = "Hitbox_Debug"
	part.Color = Constants.DEBUG_PART.COLOR
	part.Transparency = Constants.DEBUG_PART.INVISIBLE_TRANSPARENCY
	part.Anchored = true
	part.Massless = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CFrame = getPartCFrame(area)

	local size = area.Size
	if typeof(size) == "Vector3" then
		part.Size = size
	elseif area.Height then
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(area.Height, size * 2, size * 2)
	else
		part.Shape = Enum.PartType.Ball
		part.Size = Vector3.new(size * 2, size * 2, size * 2)
	end

	return part
end

local function newArea(params: Types.HitboxParams): Types.Area
	-- Parse size/shape (support legacy SizeOrPart and new Size/Part)
	local size: any = params.Size or params.Part or params.SizeOrPart
	assert(size, "[EZ-Hitbox] Must provide Size, Part, or SizeOrPart!")

	local spatialOption: any = params.SpatialOption
	local lookingFor: any = params.LookingFor or Constants.DEFAULT_LOOKING_FOR
	local part: BasePart? = nil

	if params.Height then
		assert(typeof(size) == "number", "[EZ-Hitbox] Height needs Size to be a radius!")
		spatialOption = Constants.SPATIAL_OPTION.MAGNITUDE
	elseif typeof(size) == "Vector3" then
		spatialOption = spatialOption or Constants.SPATIAL_OPTION.IN_BOX
	elseif typeof(size) == "number" then
		if spatialOption == Constants.SPATIAL_OPTION.IN_BOX or spatialOption == Constants.SPATIAL_OPTION.IN_PART then
			size = Vector3.new(size, size, size)
		elseif spatialOption ~= Constants.SPATIAL_OPTION.MAGNITUDE then
			spatialOption = Constants.SPATIAL_OPTION.IN_RADIUS
		end
	elseif typeof(size) == "Instance" and size:IsA("BasePart") then
		local clone = size:Clone()
		clone.Color = Constants.DEBUG_PART.COLOR
		clone.CanCollide = false
		clone.Anchored = true
		part = clone
		size = clone.Size
		spatialOption = Constants.SPATIAL_OPTION.IN_PART
	else
		error("[EZ-Hitbox] Invalid Size/Part type: " .. typeof(size))
	end

	local area: Types.Area = {
		Size = size,
		Height = params.Height,
		CFrame = params.CFrame or params.InitialCframe or (if part then part.CFrame else CFrame.identity),
		SpatialOption = spatialOption,
		LookingFor = lookingFor,
		Part = part,
		Blacklist = params.Blacklist,
		LookIn = params.LookIn,
		Tag = params.Tag,
		Filter = params.Filter,
		LineOfSight = params.LineOfSight,
		DotProductRequirement = params.DotProductRequirement,
	}

	if part then
		part.CFrame = area.CFrame
	elseif spatialOption == Constants.SPATIAL_OPTION.IN_PART then
		area.Part = newPart(area)
	end

	return area
end

--[[ Hitbox Class ]]

local Hitbox = {} :: Types.Hitbox & { __index: any }
Hitbox.__index = Hitbox

--[[
	Creates a new hitbox with the given parameters.
	
	@param params HitboxParams - Configuration table
	@return Hitbox - The created hitbox instance
	
	Example:
		local hitbox = Hitbox.new({
			Size = Vector3.new(10, 10, 10),
			CFrame = CFrame.new(0, 5, 0),
			LookingFor = "Humanoid",
			DebounceTime = 0.5,
			Debug = true,
		})
]]
function Hitbox.new(params: Types.HitboxParams): Types.Hitbox
	local self = setmetatable(newArea(params) :: any, Hitbox) :: any

	self._janitor = Janitor.new()
	self._destroyed = false

	if self.Part then
		self._janitor:Add(self.Part)
	end

	self.TaggedChars = {}
	self.TaggedObjects = {}

	-- Core settings with defaults
	self.ID = params.ID
	self.DebounceTime = params.DebounceTime or Constants.DEFAULT_DEBOUNCE_TIME
	self.CheckInterval = params.CheckInterval or Constants.DEFAULT_CHECK_INTERVAL
	self.Lifetime = params.Lifetime or params.LifeTime or Constants.DEFAULT_LIFETIME
	self.DebugMode = params.Debug or Constants.DEFAULT_DEBUG_MODE
	self.DetectHitPoints = params.DetectHitPoints or false
	self.VelocityPrediction = if params.VelocityPrediction ~= nil
		then params.VelocityPrediction
		else Constants.DEFAULT_VELOCITY_PREDICTION
	self.VelocityConstant = params.VelocityConstant or Constants.DEFAULT_VELOCITY_CONSTANT

	-- Create signals
	self.OnHit = self._janitor:Add(Signal.new())
	self.HitObject = self._janitor:Add(Signal.new())
	self.OnHitWithPoint = self._janitor:Add(Signal.new())
	self.HitObjectWithPoint = self._janitor:Add(Signal.new())

	-- Enable debug visualization
	if self.DebugMode then
		self:EnableDebug(true)
	end

	table.insert(HitboxCache, self)

	-- Auto-start if requested
	if params.AutoStart then
		self:Start()
	end

	return self
end

--[[
	Creates a sphere-shaped hitbox.
	
	@param radius number - The radius of the sphere
	@param cframe CFrame? - Position (optional, defaults to origin)
	@param params HitboxParams? - Additional parameters (optional)
	@return Hitbox
	
	Example:
		local hitbox = Hitbox.sphere(10, character.HumanoidRootPart.CFrame)
]]
function Hitbox.sphere(radius: number, cframe: CFrame?, params: Types.HitboxParams?): Types.Hitbox
	local p: Types.HitboxParams = if params then table.clone(params) else {}
	p.Size = radius
	p.CFrame = cframe or p.CFrame
	p.SpatialOption = Constants.SPATIAL_OPTION.IN_RADIUS
	return Hitbox.new(p)
end

--[[
	Creates a box-shaped hitbox.
	
	@param size Vector3 - The size of the box
	@param cframe CFrame? - Position (optional, defaults to origin)
	@param params HitboxParams? - Additional parameters (optional)
	@return Hitbox
	
	Example:
		local hitbox = Hitbox.box(Vector3.new(10, 5, 10), CFrame.new(0, 5, 0))
]]
function Hitbox.box(size: Vector3, cframe: CFrame?, params: Types.HitboxParams?): Types.Hitbox
	local p: Types.HitboxParams = if params then table.clone(params) else {}
	p.Size = size
	p.CFrame = cframe or p.CFrame
	p.SpatialOption = Constants.SPATIAL_OPTION.IN_BOX
	return Hitbox.new(p)
end

--[[
	Creates a hitbox from an existing part's shape.
	
	@param part BasePart - The part to use as the hitbox shape
	@param params HitboxParams? - Additional parameters (optional)
	@return Hitbox
	
	Example:
		local hitbox = Hitbox.fromPart(workspace.SwordHitbox)
]]
function Hitbox.fromPart(part: BasePart, params: Types.HitboxParams?): Types.Hitbox
	local p: Types.HitboxParams = if params then table.clone(params) else {}
	p.Part = part
	return Hitbox.new(p)
end

--[[
	Returns the targets inside an area once, without creating a hitbox.
	
	@param params HitboxParams - Shape and filtering options; timing options are ignored
	@return {Model | BasePart}
	
	Example:
		local characters = Hitbox.query({
			Size = 15,
			Height = 16,
			CFrame = CFrame.new(explosionPosition),
			LookIn = { workspace.Characters },
		})
]]
function Hitbox.query(params: Types.HitboxParams): { any }
	local area = newArea(params)
	local targets = Detection.findTargets(area)
	if area.Part then
		area.Part:Destroy()
	end

	return targets
end

--[[ Instance Methods ]]

function Hitbox:LinkToInstance(instance: Instance)
	assert(instance, "[EZ-Hitbox] No instance provided to link to!")
	self._janitor:Add(
		instance.Destroying:Connect(function()
			self:Destroy()
		end),
		"Disconnect",
		"linkedInstance"
	)
end

function Hitbox:ClearTaggedCharacters()
	table.clear(self.TaggedChars)
end

function Hitbox:ClearTaggedObjects()
	table.clear(self.TaggedObjects)
end

-- Fire events for targets that are not on cooldown
function Hitbox:_Check()
	local wantsCharacters = self.LookingFor == Constants.LOOKING_FOR.HUMANOID
	local tagged: { [any]: number } = if wantsCharacters then self.TaggedChars else self.TaggedObjects :: any
	local now = os.clock()

	for target, readyAt in tagged do
		if now >= readyAt then
			tagged[target] = nil
		end
	end

	local targets = Detection.findTargets(self, tagged)
	if #targets == 0 or self._destroyed then
		return
	end

	local readyAt = if self.DebounceTime > 0 then now + self.DebounceTime else math.huge
	for _, target in targets do
		tagged[target] = readyAt
	end

	local hitPoints = if self.DetectHitPoints then Detection.getHitPoints(self.CFrame.Position, targets) else {}
	local hitSignal = if wantsCharacters then self.OnHit else self.HitObject
	local pointSignal = if wantsCharacters then self.OnHitWithPoint else self.HitObjectWithPoint

	hitSignal:Fire(targets)
	if #hitPoints > 0 then
		pointSignal:Fire(hitPoints)
	end
end

--[[
	Returns all targets currently inside the hitbox.
	
	@return {Model | BasePart} - Array of characters or objects in the hitbox
]]
function Hitbox:GetParts(): { Model | BasePart }
	return Detection.findTargets(self)
end

--[[
	Starts the hitbox
]]
function Hitbox:Start()
	assert(not self._destroyed, "[EZ-Hitbox] Cannot start a destroyed hitbox!")

	-- Handle lifetime auto-destroy
	if self.Lifetime > 0 then
		self._janitor:Add(
			task.delay(self.Lifetime, function()
				self:Destroy()
			end),
			true,
			"lifetime"
		)
	end

	if self.Part and self.DebugMode then
		self.Part.Parent = workspace
	end

	local untilCheck = 0
	self.RunServiceConnection = self._janitor:Add(
		RunService.Heartbeat:Connect(function(deltaTime: number)
			if self.PartWeld then
				self:SetCFrame(self.PartWeld.CFrame * (self.PartWeldOffset or CFrame.identity))
			end

			untilCheck -= deltaTime
			if untilCheck > 0 then
				return
			end
			untilCheck = math.max(untilCheck + self.CheckInterval, 0)

			self:_Check()
		end),
		"Disconnect",
		"heartbeat"
	)
end

--[[
	Stops the hitbox detection without destroying it.
]]
function Hitbox:Stop()
	self._janitor:Remove("lifetime")
	self._janitor:Remove("heartbeat")
	self.RunServiceConnection = nil

	if self.Part then
		self.Part.Parent = nil
	end
end

--[[
	Sets the hitbox position
	
	@param newCFrame CFrame - The new position/orientation
]]
function Hitbox:SetCFrame(newCFrame: CFrame)
	if self.VelocityPrediction and self.PartWeld and RunService:IsServer() then
		local velocity = newCFrame:VectorToObjectSpace(self.PartWeld.AssemblyLinearVelocity)
		newCFrame = newCFrame * CFrame.new(velocity / self.VelocityConstant)
	end

	self.CFrame = newCFrame

	if self.Part then
		self.Part.CFrame = getPartCFrame(self)
	end
end

--[[
	Welds the hitbox to follow a part.
	
	@param part BasePart - The part to follow
	@param offset CFrame? - Optional offset from the part
]]
function Hitbox:WeldTo(part: BasePart, offset: CFrame?)
	self.PartWeld = part
	self.PartWeldOffset = offset
end

function Hitbox:Unweld()
	self.PartWeld = nil
	self.PartWeldOffset = nil
end

function Hitbox:SetWeldOffset(offset: CFrame)
	self.PartWeldOffset = offset
end

function Hitbox:EnableVelocityPrediction(enabled: boolean)
	self.VelocityPrediction = enabled
end

--[[
	Enables or disables debug visualization.
	
	@param enabled boolean - Whether to show the debug part
]]
function Hitbox:EnableDebug(enabled: boolean)
	self.DebugMode = enabled

	if enabled then
		if not self.Part then
			self.Part = self._janitor:Add(newPart(self))
		end

		if self.Part then
			self.Part.Transparency = Constants.DEBUG_PART.VISIBLE_TRANSPARENCY
			self.Part.Parent = workspace
		end
	else
		if self.Part then
			self.Part.Transparency = Constants.DEBUG_PART.INVISIBLE_TRANSPARENCY
			if self.SpatialOption ~= Constants.SPATIAL_OPTION.IN_PART then
				self.Part.Parent = nil
			end
		end
	end
end

--[[ Static Methods ]]

--[[
	Destroys all hitboxes with the specified ID.
	
	@param id string | number - The ID to match
]]
function Hitbox.ClearHitboxesByID(id: string | number)
	for i = #HitboxCache, 1, -1 do
		local hitbox = HitboxCache[i]
		if hitbox.ID == id then
			hitbox:Destroy()
		end
	end
end

--[[
	Returns the cache of all active hitboxes.
	
	@return {Hitbox}
]]
function Hitbox.GetHitboxCache(): { Types.Hitbox }
	return HitboxCache
end

--[[
	Destroys the hitbox and cleans up all resources.
]]
function Hitbox:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true

	-- Remove the hitbox from the cache
	local index = table.find(HitboxCache, self)
	if index then
		table.remove(HitboxCache, index)
	end

	self._janitor:Destroy()
	self:ClearTaggedCharacters()
	self:ClearTaggedObjects()
end

return Hitbox
