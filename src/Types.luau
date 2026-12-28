--!strict
local Types = {}

-- Packages
local Janitor = require(script.Parent.Parent.Janitor)

-- Types
export type JanitorType = typeof(Janitor.new())

export type DotProductRequirement = {
	DotProduct: number,
	PartForVector: BasePart,
	VectorType: ("LookVector" | "UpVector" | "RightVector")?,
	Negative: boolean?,
}

export type HitPointData = {
	Object: Model | BasePart,
	Position: Vector3,
	Normal: Vector3,
	Material: Enum.Material,
}

export type LineOfSight = {
	Params: RaycastParams, -- What can block the ray
	StartHeight: number?, -- Studs above the center the ray starts from (default: 0)
}

export type HitboxParams = {
	-- Shape definition
	Size: (Vector3 | number)?, -- Vector3 for box, number for sphere/radius
	Height: number?, -- With a number Size: an upright cylinder of this total height
	Part: BasePart?, -- Use existing part's shape

	-- Legacy support (deprecated, use Size instead)
	SizeOrPart: (Vector3 | number | BasePart)?,
	InitialCframe: CFrame?, -- Deprecated: use CFrame instead
	LifeTime: number?, -- Deprecated: use Lifetime instead

	-- Core settings
	CFrame: CFrame?, -- Initial position (default: the Part's CFrame, or CFrame.identity)
	SpatialOption: ("InBox" | "InRadius" | "InPart" | "Magnitude")?, -- Detection method (auto-detected)
	LookingFor: ("Humanoid" | "Object")?, -- What to detect (default: "Humanoid")

	-- Filtering
	Blacklist: { Instance }?, -- Instances to ignore
	LookIn: { Instance }?, -- Only look at these characters or parts, and inside these containers
	Tag: string?, -- Only detect instances with this CollectionService tag (optional)
	Filter: ((target: any) -> boolean)?, -- Return false to ignore a target; it is not debounced
	LineOfSight: LineOfSight?, -- Ignore targets with something between them and the center

	-- Timing
	DebounceTime: number?, -- Seconds until a target can be hit again (default: 0 = never again)
	CheckInterval: number?, -- Seconds between checks (default: 0 = every frame)
	Lifetime: number?, -- Auto-destroy after N seconds (default: 0 = never)
	AutoStart: boolean?, -- Start detection immediately (default: false)

	-- Features
	Debug: boolean?, -- Show visual hitbox (default: false)
	DetectHitPoints: boolean?, -- Enable hit position data (default: false)
	VelocityPrediction: boolean?, -- Predict movement (default: true)
	VelocityConstant: number?, -- Velocity prediction divisor (default: 6)
	DotProductRequirement: DotProductRequirement?, -- Directional filtering, characters only

	-- Internal
	ID: (string | number)?, -- For batch operations
}

export type OverlapCache = {
	Params: OverlapParams,
	Part: BasePart?,
	Blacklist: { Instance }?,
	LookIn: { Instance }?,
}

export type Area = {
	Size: Vector3 | number,
	Height: number?,
	CFrame: CFrame,
	SpatialOption: "InBox" | "InRadius" | "InPart" | "Magnitude" | "Cylinder",
	LookingFor: "Humanoid" | "Object",
	Part: BasePart?,
	Blacklist: { Instance }?,
	LookIn: { Instance }?,
	Tag: string?,
	Filter: ((target: any) -> boolean)?,
	LineOfSight: LineOfSight?,
	DotProductRequirement: DotProductRequirement?,
	_overlapCache: OverlapCache?,
}

type Character = Model & {
	Humanoid: Humanoid & { Animator: Animator },
	PrimaryPart: Part,
	HumanoidRootPart: Part,
	--R6
	Torso: Part,
	["Left Arm"]: Part,
	["Right Arm"]: Part,
	["Left Leg"]: Part,
	["Right Leg"]: Part,
	--R15
	UpperTorso: Part,
	LowerTorso: Part,
	["LeftUpperArm"]: Part,
	["LeftLowerArm"]: Part,
	["RightUpperArm"]: Part,
	["RightLowerArm"]: Part,
	["LeftUpperLeg"]: Part,
	["LeftLowerLeg"]: Part,
	["RightUpperLeg"]: Part,
	["RightLowerLeg"]: Part,
}

export type Hitbox = Area & {
	-- Public Fields
	DebounceTime: number,
	CheckInterval: number,
	ID: (string | number)?,
	VelocityPrediction: boolean,
	VelocityConstant: number,
	DebugMode: boolean,
	Lifetime: number,
	DetectHitPoints: boolean,

	-- Events
	OnHit: any,
	HitObject: any,
	OnHitWithPoint: any,
	HitObjectWithPoint: any,

	-- Internal
	TaggedChars: { [Model]: number }, -- When each target can be hit again
	TaggedObjects: { [BasePart]: number },
	RunServiceConnection: RBXScriptConnection?,
	PartWeld: BasePart?,
	PartWeldOffset: CFrame?,
	_janitor: JanitorType,
	_destroyed: boolean?,

	-- Constructor & Factory Methods
	new: (HitboxParams) -> Hitbox,
	sphere: (radius: number, cframe: CFrame?, params: HitboxParams?) -> Hitbox,
	box: (size: Vector3, cframe: CFrame?, params: HitboxParams?) -> Hitbox,
	fromPart: (part: BasePart, params: HitboxParams?) -> Hitbox,

	-- One-Shot Check
	query: (HitboxParams) -> { any },

	-- Instance Methods
	Start: (self: Hitbox) -> (),
	Stop: (self: Hitbox) -> (),
	Destroy: (self: Hitbox) -> (),
	GetParts: (self: Hitbox) -> { Model | BasePart },
	SetCFrame: (self: Hitbox, cframe: CFrame) -> (),
	WeldTo: (self: Hitbox, part: BasePart, offset: CFrame?) -> (),
	Unweld: (self: Hitbox) -> (),
	SetWeldOffset: (self: Hitbox, offset: CFrame) -> (),
	LinkToInstance: (self: Hitbox, instance: Instance) -> (),
	ClearTaggedCharacters: (self: Hitbox) -> (),
	ClearTaggedObjects: (self: Hitbox) -> (),
	EnableDebug: (self: Hitbox, enabled: boolean) -> (),
	EnableVelocityPrediction: (self: Hitbox, enabled: boolean) -> (),

	-- Static Methods
	ClearHitboxesByID: (id: string | number) -> (),
	GetHitboxCache: () -> { Hitbox },

	-- Private
	_Check: (self: Hitbox) -> (),
}

return Types
