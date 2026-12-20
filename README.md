# Quarry Tycoon

A world for Project MMO. Up to eight players each get a quarry plot.

- **Mine** your rock face with a click or `E`.
- **Sell** ore at your depot with `E`, until you build a smelter that sells for you.
- **Buy** the next upgrade on the green pad: better picks, hired goats, a drill rig, richer veins.
- **Dig deeper** once you own everything: the quarry starts again one level down, where everything pays more for good.
- **Chain** swings to fill the combo bar, and watch for a **rich seam**: twelve seconds of swings paying five times over.
- **Lend a hand** at a neighbour's rock face and you both get paid.
- **Come back daily** for a bonus that grows over seven days in a row.
- `Q` opens the ledger with the whole upgrade list.
- **Earn while away**: a quarry with a smelter is paid at half speed for up to four hours of absence.

Everyone can see every plot grow. The board by the road lists the richest quarries.

## Working on it

    node tools/build.mjs            # rewrites the map, models and sounds
    node --test tests/quarry.test.mjs

The tests run the real scripts in a mock engine; they cannot prove the live game agrees.
