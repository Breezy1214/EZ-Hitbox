# Tests

## From the command line

Needs [Lune](https://lune-org.github.io/docs) and the dependencies in `src/Packages` (`wally install` in `src`). Runs the suite against a mock engine:

```bash
lune run Test/lune/run
```

`--hitbox <dir>` runs it on another build, and `--packages <dir>` takes the dependencies from another Wally `Packages` folder. `--bench` measures the cost of a check.

The mock treats every part as a box and answers spatial queries itself, so it checks this package's rules, not Roblox's physics.

## In Studio

The real engine is the authority. Serve `test.project.json` into an empty place and press Play: `Server.server.luau` runs the same suite and prints each result. The suite builds everything 5000 studs up and removes it afterwards.

Only Studio can check:

- which parts `GetPartBoundsInBox`, `GetPartBoundsInRadius` and `GetPartsInPart` really return, including for a `Part` hitbox that is not in the workspace
- what `RaycastParams` options such as `RespectCanCollide` do to `LineOfSight`
- how the debug parts look
- the engine's share of the cost of a check
