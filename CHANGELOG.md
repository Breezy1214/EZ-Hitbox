# Changelog

## 5.0.2

Nothing has to change in code that uses 5.0.1.

### Added

- `Hitbox.query(params)` returns the targets in an area once, without creating a hitbox.
- `Height`: with a number `Size`, makes the area an upright cylinder that measures to each target's pivot.
- `LineOfSight`: ignores targets with something between them and the center.
- `Filter`: a function that decides whether a target counts, before it is hit or debounced.
- `LookIn`: the characters, parts and containers to look at, instead of the whole workspace.
- `CheckInterval`: seconds between checks, instead of checking every frame.

### Fixed

- Destroying a hitbox from its own `OnHit` or `HitObject` errored.
- Calling `Destroy` again errored, such as after `Lifetime` had already ended the hitbox.
- `LinkToInstance` left the hitbox in the cache for the rest of the session.
- `sphere`, `box` and `fromPart` wrote into the params table they were given, so a shared table carried a `CFrame` over to the next hitbox.
- Starting a destroyed hitbox gave an unclear error.
- Starting a hitbox twice, such as with `AutoStart` and `Start`, ran two loops, and `Stop` only ended one.
- Every hit with a `DebounceTime` left a finished thread in the hitbox until it was destroyed.
- After `ClearTaggedCharacters` or `ClearTaggedObjects`, the previous debounce could end the next one early.
- `CFrame` was ignored for hitboxes made from a `Part`. Without one, they now report the part's position instead of the origin.
- Hit points were missing for targets more than 100 studs from the center.
- With `Magnitude`: `GetParts` never returned objects and left out targets that were already hit, the hitbox could hit its own debug part, and characters inside a blacklisted container were still hit.

### Faster

- A running hitbox reuses its `OverlapParams` until `Blacklist`, `LookIn` or its part changes.
- Each character or map model is examined once per check, instead of once for every part of it.

### Internal

- `SendingChars`, `SendingObjects` and most underscore methods are gone, and `TaggedChars` and `TaggedObjects` hold the time each target can be hit again.
- A destroyed hitbox keeps its other fields instead of being emptied, so code that is still running a check can finish.
