# Quarry Tycoon

A world for Project MMO, for up to twelve players.

- **Claim a plot.** You arrive in town. Find a free plot and press `E` on its sign.
- **Mine** your rock face with your pickaxe (click) or `E`. Chain swings to fill the combo bar, and watch for a **rich seam**.
- **Sell** ore at your depot with `E`, until you build a smelter that sells for you.
- **Buy** the next upgrade on the green pad: better picks, hired goats, a drill rig, richer veins. `Q` shows the list.
- **Dig down.** The lift on your plot is your own mine shaft. Dig it to the next cavern and ride down to mine ore that pays far more: Tunnels, Old Mine, Crypts ... all the way to Hell. Nobody can follow you below a cavern they have not dug to themselves.
- **Lend a hand** at a neighbour's rock face and you both get paid.
- **Earn while away**: a quarry with a smelter is paid at half speed for up to four hours of absence, and the first visit each day pays a bonus.

The caverns are under the outer part of the map; their roofs are the ground you walk on.

## Working on it

    node tools/build.mjs            # rewrites the map, models and sounds
    node --test tests/quarry.test.mjs

The tests run the real scripts in a mock engine; they cannot prove the live game agrees.
