local Players = game:GetService("Players")

local Hitbox = require(game:GetService("ReplicatedStorage").Packages.Hitbox)

for _, result in require(script.Parent.suite).run(Hitbox) do
	print(if result.passed then "PASS" else "FAIL", result.name, result.message or "")
end

-- One case swaps a player's character, which removes the real one.
for _, player in Players:GetPlayers() do
	player:LoadCharacterAsync()
end
