-- The game's shared inventory was removed on 2026-12-20, so nothing hands this out at
-- present. Mining works with a click or E. ponytail: give it again once the new way is documented.
-- The pickaxe every miner holds. scripts/server/quarry.luau decides what a swing does.
ecs.prefab("pickaxe", {
    Model = {id = "pickaxe"},
    Tool = {aim_reach = 3},
    Pick = {level = 1},
}, {animations = {
    -- Every part is anchored "pick", so the whole tool lifts and chops.
    swing = {pick = {
        {0, 0, 0, 0, 0, 0, 0, 1},
        {0.35, 0, 0.15, 0, 0.9, 0, 0, 1},
        {0.6, 0, -0.1, -0.2, -1.1, 0, 0, 1},
        {1, 0, 0, 0, 0, 0, 0, 1},
    }},
}})
