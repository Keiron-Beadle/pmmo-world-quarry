-- Layout shared by both sides. It repeats tools/build.mjs: twelve plots scattered
-- around the town, each with these parts.
-- Only plain numbers live here. The lists of upgrades and caverns are written
-- into both scripts by tools/build.mjs, between the DATA markers.
shared.REACH = 4
shared.PLOTS = 12
shared.AWAY_HOURS = 4 -- the longest absence a quarry is paid for
-- Offsets from a plot's centre. `out` is -1 for the north row and 1 for the
-- south row, so "out" always points away from the road.
shared.ROCK_OUT = 5
shared.DEPOT_X = -5
shared.PLOT = 9 -- a plot reaches this far from its centre, each way
shared.LIFT_X = 8 -- each plot's own lift
shared.LIFT_OUT = 3
shared.BLOCK_X = 8 -- the blocked shaft beside the lift
shared.BLOCK_OUT = -2
shared.SIGN_OUT = -7

shared.FLOOR = -12 -- height of every cavern floor
shared.SEAM_SECONDS = 12 -- how long a rich seam lasts
shared.COMBO_MAX = 50
