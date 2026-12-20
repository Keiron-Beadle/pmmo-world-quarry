-- Layout shared by both sides. It repeats tools/build.mjs: eight plots in two
-- rows either side of the haul road. Plot 1 is west and north, 2 west and south.
shared.REACH = 4
shared.PLOTS = 8
shared.AWAY_HOURS = 4 -- the longest absence a quarry is paid for
-- Offsets from a plot's centre. `out` is -1 for the north row and 1 for the
-- south row, so "out" always points away from the road.
shared.ROCK_OUT = 5
shared.DEPOT_X = -5
shared.PAD_X = 5
shared.DRILL_X = 4
shared.DRILL_OUT = 7
shared.SIGN_OUT = -7
