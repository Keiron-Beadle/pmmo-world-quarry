-- Layout shared by both sides. It repeats tools/build.mjs: sixteen plots in two
-- rows either side of the haul road. Plot 1 is west and north, 2 west and south.
-- Only plain numbers live here. The lists of upgrades and caverns are written
-- into both scripts by tools/build.mjs, between the DATA markers.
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

shared.FLOOR = -12 -- height of every cavern floor
shared.SEAM_SECONDS = 12 -- how long a rich seam lasts
shared.COMBO_MAX = 50
