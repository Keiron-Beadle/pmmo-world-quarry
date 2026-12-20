-- Layout shared by both sides. It repeats tools/build.mjs: sixteen plots in two
-- rows either side of the haul road. Plot 1 is west and north, 2 west and south.
-- The caverns under the quarry are listed in scripts/shared/layers.luau.
shared.REACH = 4
shared.PLOTS = 16
shared.AWAY_HOURS = 4 -- the longest absence a quarry is paid for
-- Offsets from a plot's centre. `out` is -1 for the north row and 1 for the
-- south row, so "out" always points away from the road.
shared.ROCK_OUT = 5
shared.DEPOT_X = -5
shared.PAD_X = 5
shared.LIFT_Z = 44 -- the lift on the surface
shared.SIGN_OUT = -7

-- Bought in order from the green pad. After the last one the quarry can be dug
-- a level deeper: it starts again, and everything pays more for good.
shared.STAGES = {
    {kind = "pick", cost = 15, price = "15", name = "Steel pick"},
    {kind = "smelter", cost = 50, price = "50", name = "Smelter"},
    {kind = "worker", cost = 150, price = "150", name = "Hire a goat"},
    {kind = "vein", cost = 500, price = "500", name = "Copper vein"},
    {kind = "pick", cost = 1200, price = "1200", name = "Jackhammer"},
    {kind = "worker", cost = 3000, price = "3000", name = "Second goat"},
    {kind = "drill", cost = 8000, price = "8000", name = "Drill rig"},
    {kind = "vein", cost = 20000, price = "20k", name = "Silver vein"},
    {kind = "worker", cost = 50000, price = "50k", name = "Third goat"},
    {kind = "pick", cost = 120000, price = "120k", name = "Diamond bit"},
    {kind = "vein", cost = 300000, price = "300k", name = "Gold vein"},
}
shared.SEAM_SECONDS = 12 -- how long a rich seam lasts
shared.COMBO_MAX = 50
