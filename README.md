# Priority Weights

A small, deterministic decision library for **Godot 4**. Describe what a character lacks, what each action changes, and what the world permits. Ask for the next action and get the reasons behind it. No autoload, behavior tree, network service or background simulation required.

A character doesn't need *tea*. They might need hydration, warmth and comfort. The same kettle is a good solution on a cold night, a poor one on a warm afternoon and useless without a heat source. When nothing is worth doing, the right answer can be **stay put**.

![The Godot decision lab showing why a cold, thirsty character chooses tea](docs/lab.png)

## Try it

Open `project.godot` and press **F5**. The lab is a live inspector, not a game. Choose a scenario, move the deficit sliders, switch day/night, toggle the heat, signal or well, then apply a choice or advance the clock. Presets reset the inspector; it never writes a gameplay save. Tested with Godot 4.8.

- **Cold evening:** turn off Heat. The resident can't brew tea, but can still drink water or use a blanket.
- **Dinner soon:** reduce Hunger ahead to zero. Preparing a meal is no longer worth interrupting an evening with a book.
- **Stay with the story:** a reader sticks with a chapter despite a tempting radio program. Raise Security to 90 to make the door urgent.
- **Three for dinner:** one meal is ready and three are needed. Make two, then stop. A shortage is not itself an emergency.

From the repo root, with `godot` on your path:

```sh
# Print all ten examples without a window.
godot --headless --path . --script example/cli.gd
# A different domain: an orbital probe interrupts a survey to patch hull damage.
godot --headless --no-header --path . --script example/cli.gd -- res://example/probe.json
# Regression and UI tests. Both exit nonzero on failed checks.
godot --headless --path . --script tests/test.gd
godot --headless --path . --script tests/lab_test.gd
```

## Use in a project

The entire runtime is **two scripts** in [`addons/priority_weights/`](addons/priority_weights/). Keep them together. No editor plugin to enable and no global class names. The example folder, tests, art and project settings are not runtime dependencies.

```gdscript
const PW = preload("res://addons/priority_weights/priority_weights.gd")

var policy := {
    "needs": {
        "hydration": {"group": "physiological"},
        "warmth": {"group": "physiological"},
    },
    "actions": [
        {"id": "water", "effects": {"hydration": 0.7}, "consumes": {"water": 1}},
        {"id": "tea", "primary": "hydration", "requires": ["heat"],
         "effects": {"hydration": 0.55, "warmth": 0.4}, "cost": 0.035,
         "consumes": {"water": 1, "leaves": 1}},
    ],
}
var actor := {"needs": {"hydration": 0.53, "warmth": 0.55},
              "stock": {"water": 2, "leaves": 1}}
var world := {"flags": ["heat"]}

func _ready() -> void:
    var decision := PW.decide(policy, actor, world)
    if not decision.ok:
        push_error(decision.error)
        return
    print(decision.choice) # tea
    print(decision.ranked[0].benefits) # weighted relief by need
```

`decide()` does not move a character, reserve a station or spend an item. **The host runs the action.** Set `actor.current = {"id": decision.choice, "elapsed": 0.0}` when a non-idle action starts. Do not restart on `continue`. When it finishes, call `PW.complete(policy, actor, world, action_id)` once and adopt `result.state` only on success. This rechecks resources and availability. Call `PW.advance(policy, actor, seconds, rates)` for passive changes, activity time and recency decay. Each API returns a new dictionary; none mutates its inputs.

## How it decides

1. **Feasibility.** Exclude blocked actions, missing requirements, insufficient stock and outcomes that worsen a critical deficit.
2. **Urgency first.** Direct critical relief outranks a prerequisite for critical relief. Then come direct and preparatory responses to immediate needs. Routine actions compete with rest. An attractive hobby cannot outscore an available response to a critical threat.
3. **Benefits, not item meters.** Score actual relief, capped at what was missing. A shared drink can improve connection; a tiring excursion can increase sleep debt. Five adjustable groups organize the needs without locking higher goals away.
4. **Look ahead.** A forecast can justify cooking before hunger arrives. A reserve target can justify stocking several meals. The planner examines one newly unlocked follow-up, not an arbitrary chain of future events.
5. **Stay with it.** Allow time to finish routine activities. A new urgent need or unavailable station can break a hold. A small score difference need not trigger another trip across the room.

See [the data contract and scoring rules](docs/reference.md), [household rules](example/household.json), and [a complete non-household snapshot](example/probe.json). The inputs are plain data; the reference implementation is GDScript. For exported games, include any JSON data you use in Godot's non-resource export filter, or embed the dictionaries in code.

**Scope:** this is a local, single-actor policy. It does not implement pathfinding, animations, shared inventory locking, full-day scheduling, multi-agent negotiation, or learning. Feed it the reachable choices and their costs; let the host own those systems. The sample weights are tuning examples, not a model of human psychology.
