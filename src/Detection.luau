--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local HIT_POINT_OVERSHOOT = 100

local Detection = {}

local function sameItems(list: { Instance }?, snapshot: { Instance }?): boolean
	if not list or not snapshot then
		return list == snapshot
	end

	if #list ~= #snapshot then
		return false
	end

	for index, item in list do
		if item ~= snapshot[index] then
			return false
		end
	end

	return true
end

-- Callers may edit both lists in place, so the params are only reused while the lists still match.
local function getOverlapParams(area: Types.Area): OverlapParams
	local cache = area._overlapCache
	if
		cache
		and cache.Part == area.Part
		and sameItems(area.Blacklist, cache.Blacklist)
		and sameItems(area.LookIn, cache.LookIn)
	then
		return cache.Params
	end

	local params = OverlapParams.new()
	if area.LookIn then
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = area.LookIn
	else
		local excluded = if area.Blacklist then table.clone(area.Blacklist) else {}
		if area.Part then
			table.insert(excluded, area.Part)
		end
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = excluded
	end

	area._overlapCache = {
		Params = params,
		Part = area.Part,
		Blacklist = if area.Blacklist then table.clone(area.Blacklist) else nil,
		LookIn = if area.LookIn then table.clone(area.LookIn) else nil,
	}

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

local function append(list: { Instance }, items: { Instance })
	table.move(items, 1, #items, #list + 1, list)
end

local function listCandidates(area: Types.Area): { Instance }
	local wantsCharacters = area.LookingFor == Constants.LOOKING_FOR.HUMANOID
	local candidates: { Instance } = {}

	if area.LookIn then
		for _, entry in area.LookIn do
			if isKind(entry, area.LookingFor) then
				table.insert(candidates, entry)
			else
				append(candidates, entry:GetChildren())
			end
		end
	elseif area.Tag then
		for _, tagged in CollectionService:GetTagged(area.Tag) do
			local candidate = if wantsCharacters and not tagged:IsA("Model") then tagged.Parent else tagged
			if candidate then
				table.insert(candidates, candidate)
			end
		end
	else
		if wantsCharacters then
			for _, player in Players:GetPlayers() do
				if player.Character then
					table.insert(candidates, player.Character)
				end
			end
		end
		append(candidates, workspace:GetChildren())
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

local function isInReach(area: Types.Area, position: Vector3): boolean
	local radius = area.Size :: number
	local offset = position - area.CFrame.Position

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

--[[
	Returns every target inside the area, each one once.

	Magnitude and Cylinder list candidates and measure to their pivot. The other options ask the
	engine which parts overlap the area.

	@param skipped { [Instance]: any }? - Targets to leave out
]]
function Detection.findTargets(area: Types.Area, skipped: { [Instance]: any }?): { any }
	local wantsCharacters = area.LookingFor == Constants.LOOKING_FOR.HUMANOID
	local isMeasured = area.SpatialOption == Constants.SPATIAL_OPTION.MAGNITUDE
		or area.SpatialOption == Constants.SPATIAL_OPTION.CYLINDER
	local checksExclusions = isMeasured or area.LookIn ~= nil
	local tag = if isMeasured and not area.LookIn then nil else area.Tag

	local targets: { any } = {}
	local seen: { [Instance]: boolean } = {}
	local candidates: { Instance } = if isMeasured then listCandidates(area) else queryParts(area) :: { any }

	for _, candidate in candidates do
		local target: any = if wantsCharacters and not isMeasured then candidate.Parent else candidate
		if not target or seen[target] or (skipped and skipped[target]) then
			continue
		end

		if checksExclusions and isExcluded(area, candidate) then
			continue
		end
		seen[target] = true

		if not isKind(target, area.LookingFor) or (tag and not CollectionService:HasTag(target, tag)) then
			continue
		end

		local position: Vector3 = if wantsCharacters then target:GetPivot().Position else target.Position
		if isMeasured and not isInReach(area, position) then
			continue
		end

		if
			wantsCharacters
			and area.DotProductRequirement
			and not isInDirection(area.DotProductRequirement, position)
		then
			continue
		end

		if area.Filter and not area.Filter(target) then
			continue
		end

		if area.LineOfSight and not isInSight(area, area.LineOfSight, target, position) then
			continue
		end

		table.insert(targets, target)
	end

	return targets
end

function Detection.getHitPoints(center: Vector3, targets: { any }): { Types.HitPointData }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include

	local hitPoints: { Types.HitPointData } = {}
	for _, target in targets do
		local position: Vector3 = if target:IsA("Model") then target:GetPivot().Position else target.Position
		local offset = position - center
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
