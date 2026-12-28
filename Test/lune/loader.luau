--[[
	Loads Luau packages from disk into the tree Rojo would build, so that
	`require(script.Parent.X)` resolves the way it does in Roblox.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local PROJECT_FILE = "default.project.json"

local Loader = {}
local Node = {}

local function newNode(name: string, parent)
	return setmetatable({ Name = name, Parent = parent, children = {} }, Node)
end

function Node.__index(node, key)
	local children = rawget(node, "children")
	if key == "FindFirstChild" then
		return function(_, name: string)
			return children[name]
		end
	elseif key == "GetAttribute" then
		return function() end
	end

	return children[key]
end

-- Sources are read up front because a lazy require inside a metamethod may not yield.
local function setSource(node, path: string)
	node.path = path
	node.source = fs.readFile(path)
end

local function addDirectory(node, directory: string)
	local projectPath = `{directory}/{PROJECT_FILE}`
	if fs.isFile(projectPath) then
		local project = serde.decode("json", fs.readFile(projectPath))
		directory = `{directory}/{project.tree["$path"]}`
	end

	if fs.isFile(directory) then
		setSource(node, directory)
		return
	end

	for _, entry in fs.readDir(directory) do
		local path = `{directory}/{entry}`
		if fs.isDir(path) then
			Loader.mount(node, entry, path)
			continue
		end

		local name = entry:match("^(.+)%.luau?$")
		if name == "init" then
			setSource(node, path)
		elseif name then
			local child = newNode(name, node)
			setSource(child, path)
			node.children[name] = child
		end
	end
end

function Loader.mount(parent, name: string, directory: string)
	local node = newNode(name, parent)
	if parent then
		parent.children[name] = node
	end
	addDirectory(node, directory)

	return node
end

function Loader.newRequire(globals: { [string]: any })
	local function requireNode(node)
		if node.result ~= nil then
			return node.result
		end
		if not node.source then
			error(`{node.Name} is not a module`, 2)
		end

		local environment = table.clone(globals)
		environment.script = node
		environment.require = requireNode

		local chunk = luau.load(node.source, {
			debugName = node.path:match("[^/]+/[^/]+$"),
			environment = environment,
			injectGlobals = true,
		})
		node.result = chunk()

		return node.result
	end

	return requireNode
end

return Loader
