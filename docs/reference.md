# Decision contract · 0.1.0

Priority Weights ranks **available interactions**, not objects in a catalog. One object can offer several actions (sit alone, invite a friend, read). One need can be met by many different objects. Use distinct action IDs for distinct opportunities, even when they share animations.

## Inputs

Pass three dictionaries. Keep the identifiers stable, case-sensitive, nonempty strings. An omitted map or list is empty. Unspecified deficits and stock counts are zero; unspecified multipliers are one. Unknown fields, unknown references, non-finite numbers and invalid ranges return `{ "ok": false, "error": ... }`. Treat this as invalid content, not as a recommendation to idle. The API takes plain data, not live engine nodes; keep unrelated game state and presentation metadata outside these dictionaries.

### Model — reusable across actors

| Field | Meaning |
|---|---|
| `needs` | Required, nonempty mapping from deficit name to rule. |
| `actions` | Required array of opportunities. Empty is allowed; `idle` is implicit. |
| `idle` | Score of doing nothing, default `0.06` (0–100). |
| `margin` | Minimum advantage needed to leave an existing routine after its hold, default `0.08` (0–100). |
| `discount` | Value of the newly unlocked follow-up, default `0.55` (0–1). Urgent prerequisite tiers are independent of this bonus. |
| `memory_seconds` | Linear recovery from a repetition penalty, default `60` (0.001–1,000,000). |
| `reserve_weight` | Value of keeping supplies on hand, default `0.4` (0–100). |

Each need has a `group`. The defaults are **physiological** 1.5, **safety** 1.4, **belonging** 1.1, **esteem** 1.0 and **growth** 0.9. Growth represents ongoing self-actualization, not a completed tier. Every need is active from the start. Its optional `weight` (0.001–100) replaces the group default. Its `immediate` threshold defaults to `0.6` (0.001–1). Critical defaults to `0.9` for physiological and safety needs and is disabled for the others. Set `critical` to a value from `immediate` through `1`, or `2` to disable it. A deficit at the threshold counts.

Each action requires a unique `id` other than `idle` and an effect, conditional effect or production rule. Other fields are optional:

| Field | Example | Meaning |
|---|---|---|
| `primary` | `"hydration"` | Descriptive label naming a positive base effect, not a second score. |
| `effects` | `{"hydration":0.55,"warmth":0.4}` | Positive values relieve a deficit; negative values make it worse. Each entry is −1 to 1. |
| `when` | `{"shared":{"connection":0.25}}` | Extra effects per active world flag. Combine all matching conditions before clamping, with no extra credit for duplicate flags. |
| `requires` | `["heat"]` | All listed flags must be active. Missing one makes this action unavailable. |
| `consumes`, `produces` | `{"water":1}` | Positive whole units, up to 1,000,000 per key, charged or credited only on completion. Input must exist before output. |
| `periods` | `{"night":1.4,"day":0.6}` | Time-of-day multiplier, 0.01–10. Period names are defined by the host. |
| `cost` | `0.035` | Fixed effort or inconvenience, 0–100. To prohibit an action, block it rather than setting a high cost. |
| `hold` | `45` | Minimum commitment to a routine, in simulation seconds (0–86,400). This is **not** its total duration. The host determines when an activity is over. |

### State — one actor

- `needs`: deficit per modeled need, 0 satisfied to 1 completely unmet. Track thirst as a hydration deficit, not as two copies of the same need.
- `stock`: usable inventory per item, whole counts from zero through 2⁵³−1. Provide what this actor can use, not the entire contents of a shared warehouse if some of it is reserved.
- `preferences`: multipliers by action ID (0.01–10). Express likes, skill or personality. Use `blocked` for a true prohibition.
- `current`: `{ "id":"read", "elapsed":12.0 }` while doing something. Elapsed is in seconds (0–10¹²). Omit while idle. Do not reset elapsed on each decision.
- `recent`: normalized repetition penalty by action (0–1). `complete` sets the action to 1; `advance` decays it toward zero.

### World — current observations and plans

- `flags`: active facts such as `heat`, `safe_trail` or `shared`.
- `period`: current period such as `day` or `night`. The game owns the clock.
- `blocked`: IDs to exclude outright, e.g. no safe route or a station in use.
- `costs`: extra per-action costs, 0–100. Combine travel, time, risk and scarcity in utility units, not raw meters or seconds.
- `forecast`: expected change in each deficit by the chosen horizon, −1 to 1. A positive value means the need will grow. This is an estimate, not an update to state.
- `reserves`: desired stock of each item, positive whole units up to 1,000,000. For example, `{"meal":3}` rewards preparing for three residents even if no one is hungry now.

## Selection rules

An action that increases a deficit into or farther within the critical range is excluded. A different action that actually helps may still be available. The host can treat an unreachable critical need as a rescue request by inspecting `pressure` and `excluded` rather than assuming the winner solves every problem.

For each changed need, calculate the weighted reduction in squared deficit:

```text
after = clamp(before - sum(effects), 0, 1)
benefit = weight × (before² - after²)
fit = preference × period multiplier
cost = base + world cost + 0.18 × recent
score = sum(benefits) × fit - cost + reserve + future
```

This gives diminishing returns, includes negative side effects and cannot reward consumption past satisfaction. For each reserve, let `gap = max(0, 1 − stock / target)`. `reserve` is `reserve_weight` times the sum of reductions in squared gaps. Above-target stock brings no extra credit. The fixed `idle` score is independent of these terms.

Compare **tier**, then **net urgent relief**, then **score**, all descending. For urgency, count a need in the band of the larger of its before and after deficits. Net gains below or equal to `0.000001` do not promote a tier. The order is:

1. `critical`: directly relieves a critical condition.
2. `prepare_critical`: makes an action possible that addresses an existing critical condition.
3. `immediate`: positive net relief in the immediate band.
4. `prepare_immediate`: enables a response to an existing immediate condition.
5. `routine`: ordinary benefits, preparation for forecast demand, or idle.

For instance, a hard-to-reach water supply can beat an easy pastime despite a lower numeric score. Exact ties favor idle, then lexicographically smaller IDs. No random seed or machine clock is read.

### One follow-up, not a general search

Only producers can earn `future`. Simulate their costs and outputs on a copy, then check which actions blocked **only by stock** are now possible. Evaluate those under the projected deficits, subtract the best already available nonnegative direct utility at that horizon, and multiply any positive improvement by `discount` and the producer's fit. The baseline uses direct benefit × fit minus cost, not reserve or follow-up terms. Credit just one follow-up. A two-action sequence can earn a prerequisite tier for relieving pressure already present **before** the first step. Projected pressure alone cannot create urgency. Re-evaluate rather than blindly running `follow_up`: time, other actors and access can change the answer. Flags are held constant during this bounded projection. No three-step search, forecasting service or world-state prediction is implied.

### Stickiness and explanation

`decide` returns `choice`, `intent` (`idle`, `start`, `continue`, `switch`), `reason`, `band`, optional hint `follow_up` (empty string if none), `pressure`, `ranked` and `excluded`. The ranking is the raw comparison **before** continuity. If the current action is still available and both contenders are routine, keep it while `elapsed < hold`, or when another active routine's advantage is at most `margin`. After the hold, switching to idle does not require a margin. In those cases `choice` can differ from `ranked[0].id`. Read `reason` (`commitment` or `small_difference`). A newly urgent option bypasses that hold. The scheduler must still finish activities at a natural stopping point. A persistent `current` without a completion event is not a timer.

`ranked` exposes weighted `benefits`, `multiplier`, `cost`, `reserve`, `future`, `score`, `tier`, `urgent_gain`, `primary`, `band`, `id`, `hold` and `follow_up`. `excluded` gives the first blocking reason per unavailable action. `pressure` reports actual immediate and critical needs even when no solution exists.

## Integrating a scheduler

1. **Observe.** Supply the actor's current deficits, available inventory, active signals, safe routes, resource goals and costs. Use the same `model` for multiple actors but independent state dictionaries. Keep all definitions in the model while a current action or its recency entry still references them.
2. **Decide.** Reconsider on need thresholds, world changes, completion, or a modest simulation cadence. No need to score on every render frame. The reference implementation validates every call and checks producer/locked-action pairs; profile before using it for large crowds.
3. **Start or interrupt.** Check `ok`, then `intent`. On a switch, cancel the prior activity, release its reservations, and set `current` for the new one. If `choice` is `idle`, clear the old activity. An `idle` recommendation does not mean the simulation clock stops.
4. **Advance.** `advance(model, state, seconds, rates)` returns `{ok, state}` on success. Rates are signed **deficit change per second** (−1 to 1), so a warm room can give `{"warmth":-0.01}` while reading. This is deliberately the opposite sign convention from action relief. One host timer should own time and recency. No implicit need growth.
5. **Commit.** At a successful interaction marker, call `complete(model, state, world, id)` once. It rejects a mismatched active ID and unavailable inputs, applies effects and inventory changes together, sets recency and clears the current activity. It also supports instantaneous actions without `current`. Adopt `result.state` only on success. On failure, cancel or replan; no partial inventory change occurred. The host must protect against duplicate completion callbacks and resolve simultaneous claims to shared resources. Do not subtract an input on reservation and again on completion.
6. **Save.** Serialize the returned state with your own model-version tag. Load it against the matching rules; migrate obsolete keys in the host. No files are written by the policy.

The [test suite](../tests/test.gd) includes seeded permutation, resource, safety, conditional benefit, time, planning, malformed input and JSON round-trip cases.
