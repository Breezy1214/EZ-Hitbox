local Hitbox = require(game:GetService("ReplicatedStorage").Packages.Hitbox)

for _, result in require(script.Parent.suite).run(Hitbox) do
	print(if result.passed then "PASS" else "FAIL", result.name, result.message or "")
end
