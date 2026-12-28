--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local HIT_POINT_OVERSHOOT = 100

local Detection = {}

local function sameItems(list: { Instance }, other: { Instance }): boolean
	if #list ~= #other then
		return false
	end

	for index, item in list do
		if item ~= other[index] then
			return false
		end
	end

	return true
end

-- Callers may edit both lists in place, so the params are only reused while the filter still matches.
local function getOverlapParams(area: Types.Area): OverlapParams
	local filterType = if area.LookIn then Enum.RaycastFilterType.Include else Enum.RaycastFilterType.Exclude
	local filtered: { Instance } = table.clone(area.LookIn or area.Blacklist or {})
	if area.Part and not area.LookIn then
		table.insert(filtered, area.Part)
	end

	local cache = area._overlapCache
	if cache and cache.Params.FilterType == filterType and sameItems(filtered, cache.Filtered) then
		return cache.Params
	end

	local params = OverlapParams.new()
	params.FilterType = filterType
	params.FilterDescendantsInstances = filtered
	area._overlapCache = { Params = params, Filtered = filtered }

	return params
end

local function queryParts(area: Types.Area): { BasePart }
	local params = getOverlapParams(area)

	if area.SpatialOption == Constants.SPATIAL_OPTION.IN_BOX then
		return workspace:GetPartBoundsInBox(area.CFrame, area.Size :: Vector3, params)
	elseif area.SpatialOption == Constants.SPATIAL_OPTION.IN_RADIUS then
		return workspace:GetPartBoundsInRadius(area.CFrame.Position, area.Size :: number, params)
	elseif area.SpatialOption == Constants.SPATIAL_OPTION.IN_PART and area.Part then
		return workspace:GetPartsInPart(area.Part, params)
	end

	return {}
end

local function isKind(instance: Instance, lookingFor: string): boolean
	if lookingFor == Constants.LOOKING_FOR.HUMANOID then
		return instance:IsA("Model") and instance:FindFirstChildOfClass("Humanoid") ~= nil
	end
	return instance:IsA("BasePart")
end

local function listCandidates(area: Types.Area): { Instance }
	local lookingFor = area.LookingFor
	local wantsCharacters = lookingFor == Constants.LOOKING_FOR.HUMANOID
	local candidates: { Instance } = {}

	local function addAll(instances: { Instance })
		for _, instance in instances do
			if isKind(instance, lookingFor) then
				table.insert(candidates, instance)
			end
		end
	end

	if area.LookIn then
		for _, entry in area.LookIn do
			if isKind(entry, lookingFor) then
				table.insert(candidates, entry)
			else
				addAll(entry:GetChildren())
			end
		end
	elseif area.Tag then
		for _, tagged in CollectionService:GetTagged(area.Tag) do
			local candidate = if wantsCharacters and not tagged:IsA("Model") then tagged.Parent else tagged
			if candidate and isKind(candidate, lookingFor) then
				table.insert(candidates, candidate)
			end
		end
	else
		if wantsCharacters then
			for _, player in Players:GetPlayers() do
				if player.Character then
					addAll({ player.Character })
				end
			end
		end
		addAll(workspace:GetChildren())
	end

	return candidates
end

local function isExcluded(area: Types.Area, instance: Instance): boolean
	if instance == area.Part then
		return true
	end

	if area.Blacklist then
		for _, item in area.Blacklist do
			if instance == item or instance:IsDescendantOf(item) then
				return true
			end
		end
	end

	return false
end

local function isInReach(area: Types.Area, offset: Vector3): boolean
	local radius = area.Size :: number

	if area.Height then
		return math.abs(offset.Y) <= area.Height / 2 and Vector3.new(offset.X, 0, offset.Z).Magnitude <= radius
	end

	return offset.Magnitude <= radius
end

local function isInDirection(requirement: Types.DotProductRequirement, position: Vector3): boolean
	local cframe = requirement.PartForVector.CFrame
	local direction = cframe.LookVector
	if requirement.VectorType == "UpVector" then
		direction = cframe.UpVector
	elseif requirement.VectorType == "RightVector" then
		direction = cframe.RightVector
	end

	if requirement.Negative then
		direction = -direction
	end

	return (position - cframe.Position).Unit:Dot(direction) >= requirement.DotProduct
end

local function isInSight(area: Types.Area, sight: Types.LineOfSight, target: Instance, position: Vector3): boolean
	local origin = area.CFrame.Position + Vector3.yAxis * (sight.StartHeight or 0)
	local result = workspace:Raycast(origin, position - origin, sight.Params)

	return result == nil or result.Instance == target or result.Instance:IsDescendantOf(target)
end

local function getPosition(target: any, isCharacter: boolean): Vector3
	return if isCharacter then target:GetPivot().Position else target.Position
end

local function isTarget(area: Types.Area, center: Vector3, instance: Instance, isMeasured: boolean): boolean
	-- Without LookIn, measured areas list their candidates by tag
	local checksTag = area.Tag ~= nil and (not isMeasured or area.LookIn ~= nil)
	if checksTag and not CollectionService:HasTag(instance, area.Tag :: string) then
		return false
	end

	local isCharacter = area.LookingFor == Constants.LOOKING_FOR.HUMANOID
	local position = getPosition(instance, isCharacter)
	-- A measured area can list the whole workspace, so distance goes before the blacklist
	if isMeasured and (not isInReach(area, position - center) or isExcluded(area, instance)) then
		return false
	end

	local requirement = area.DotProductRequirement
	local sight = area.LineOfSight

	return (not isCharacter or not requirement or isInDirection(requirement, position))
		and (not area.Filter or area.Filter(instance))
		and (not sight or isInSight(area, sight, instance, position))
end

--[[
	Returns every target inside the area, each one once.

	Magnitude lists candidates and measures to their pivot. The other options ask the engine which
	parts overlap the area.

	@param skipped { [Instance]: any }? - Targets to leave out
]]
function Detection.findTargets(area: Types.Area, skipped: { [Instance]: any }?): { any }
	local isMeasured = area.SpatialOption == Constants.SPATIAL_OPTION.MAGNITUDE
	local usesParent = not isMeasured and area.LookingFor == Constants.LOOKING_FOR.HUMANOID
	local checksParts = not isMeasured and area.LookIn ~= nil
	local center = area.CFrame.Position

	local targets: { any } = {}
	local seen: { [Instance]: boolean } = {}
	local candidates: { Instance } = if isMeasured then listCandidates(area) else queryParts(area) :: { any }

	for _, candidate in candidates do
		local target = if usesParent then candidate.Parent else candidate
		if not target or seen[target] or (skipped and skipped[target]) then
			continue
		end

		-- A blacklisted limb must not stop the rest of its character from counting
		if checksParts and isExcluded(area, candidate) then
			continue
		end

		seen[target] = true
		if usesParent and not isKind(target, area.LookingFor) then
			continue
		end

		if isTarget(area, center, target, isMeasured) then
			table.insert(targets, target)
		end
	end

	return targets
end

function Detection.getHitPoints(center: Vector3, targets: { any }): { Types.HitPointData }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include

	local hitPoints: { Types.HitPointData } = {}
	for _, target in targets do
		local offset = getPosition(target, target:IsA("Model")) - center
		if offset.Magnitude == 0 then
			continue
		end

		params.FilterDescendantsInstances = { target }
		local result = workspace:Raycast(center, offset + offset.Unit * HIT_POINT_OVERSHOOT, params)
		if result then
			table.insert(hitPoints, {
				Object = target,
				Position = result.Position,
				Normal = result.Normal,
				Material = result.Material,
			})
		end
	end

	return hitPoints
end

return Detection
