# Quarry Tycoon

A world for Project MMO, for up to twelve players.

- **Claim a plot.** You arrive in town. Find a free plot, stand on it and press `F`.
- **Mine** your rock face with your pickaxe (click) or `E`. Chain swings to fill the combo bar, and watch for a **rich seam**.
- **Sell** ore at your depot with `E`, until you build a smelter that sells for you.
- **Shop** in town: go into Quarry Supplies, north of the square. Greta the cashier explains things. Walk up to a shelf, press `E`, and buy a crate. Carry it home and press `F` on your plot to unbox it where you stand. Press `E` on a machine to pick it up, and `F` to put it down somewhere else. Picks, smelters, goats and drill rigs can be bought in any order, as many as you can afford. `Q` shows what you have.
- **Dig down.** Beside the lift on your plot the shaft is blocked. Swing at the blockage: every swing spends coins on digging it out, and what you have spent is kept. When it clears, the lift goes down to a cavern whose ore pays far more: Tunnels, Old Mine, Crypts ... all the way to Hell. Nobody can follow you below a cavern they have not dug to themselves.
- **Lend a hand** at a neighbour's rock face and you both get paid.
- **Earn while away**: a quarry with a smelter is paid at half speed for up to four hours of absence, and the first visit each day pays a bonus.

The caverns are under the outer part of the map; their roofs are the ground you walk on.

## Working on it

    node tools/build.mjs            # rewrites the map, models and sounds
    node --test tests/quarry.test.mjs

The tests run the real scripts in a mock engine; they cannot prove the live game agrees.
