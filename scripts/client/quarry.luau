-- Everything here is for show. The server counts swings, sales and purchases;
-- this script watches those counters change and answers with sound, sparks and
-- floating numbers. The goats are local models walking a loop, so they cost the
-- server nothing.
-- DATA BEGIN (written by tools/build.mjs; edit there)
local TRACKS = {
    {key = "pick", name = "Pick head", blurb = "More ore every swing", base = 20, growth = 2, color = "b9c2cc"},
    {key = "smelt", name = "Smelter kit", blurb = "Sells your ore, and for more", base = 80, growth = 2.1, color = "ff8a2a", machine = "smelter"},
    {key = "goat", name = "Goat in a box", blurb = "Hauls ore all day", base = 200, growth = 2.15, color = "f3ead2", machine = "pen"},
    {key = "drill", name = "Drill rig", blurb = "Mines on its own, fast", base = 8000, growth = 2.25, color = "ffd23e", machine = "drill"},
}
local LAYERS = {
    {name = "Tunnels", ore = "Copper", color = "c8793d", x = -125, z = -125},
    {name = "Old Mine", ore = "Tin", color = "b9c2cc", x = -75, z = -125},
    {name = "Crypts", ore = "Silver", color = "d5dde6", x = -25, z = -125},
    {name = "Fungal Grotto", ore = "Sporestone", color = "7df0a0", x = 25, z = -125},
    {name = "Flooded Caves", ore = "Aquamarine", color = "5fd0ff", x = 75, z = -125},
    {name = "Crystal Hollows", ore = "Amethyst", color = "d38cff", x = 125, z = -125},
    {name = "Bone Pits", ore = "Ivory", color = "f3ead2", x = 125, z = -75},
    {name = "Deep Dark", ore = "Voidstone", color = "5a6cff", x = 125, z = -25},
    {name = "Magma Veins", ore = "Emberstone", color = "ff7a2a", x = 125, z = 25},
    {name = "Obsidian Halls", ore = "Obsidian", color = "a070ff", x = 125, z = 75},
    {name = "The Abyss", ore = "Abyssal pearl", color = "2affd0", x = 125, z = 125},
    {name = "Hell", ore = "Hellstone", color = "ff3020", x = 75, z = 125},
}
local NODES = {{x = -12, z = -10}, {x = 11, z = -12}, {x = 2, z = 13}}
local PLOTS = {
    {x = -70, z = -70, out = -1},
    {x = -25, z = -75, out = -1},
    {x = 25, z = -72, out = -1},
    {x = 70, z = -65, out = -1},
    {x = -78, z = -20, out = -1},
    {x = 78, z = -15, out = -1},
    {x = -40, z = -35, out = -1},
    {x = 40, z = 30, out = 1},
    {x = -75, z = 30, out = 1},
    {x = 75, z = 35, out = 1},
    {x = -45, z = 72, out = 1},
    {x = 45, z = 70, out = 1},
}
-- DATA END
local ink = "14102cc0"
local gold = "ffe14a"
local white = "ffffff"
local green = "8df06a"

local clock = 0
local mined = -1
local bought = -1
local sold = -1
local float = 1   -- 0 to 1, the "+N" rising from the rock
local cheer = 1   -- 0 to 1, the "Bought" flash
local greeted = false
local glow = 0
local tracks = TRACKS
local prices = {"p1", "p2", "p3", "p4"}
local levels = {"l1", "l2", "l3", "l4"}
local crates = {"crate1", "crate2", "crate3", "crate4"}
local picked = 1 -- the shelf the buy popup is about
local depth = -1
local helped = -1
local thanks = 1  -- 0 to 1, the "a neighbour helped" note
local pulse = 0

local plots = PLOTS
local layers = LAYERS
local where = -1
local rows = {"b1", "b2", "b3", "b4", "b5"}
local said = 0 -- which of the cashier's answers is showing
local talk = {
    {id = "t1", ask = "How does the shop work?", one = "Press E at a shelf and buy a crate.", two = "Carry it home and press F on your plot."},
    {id = "t2", ask = "What should I buy first?", one = "A pick head or two, then a smelter kit so", two = "your ore sells itself. Goats come after."},
    {id = "t3", ask = "How do I go deeper?", one = "Use the lift on your own plot. Each cavern", two = "down pays more, and nobody can follow you."},
}
local three = {1, 2, 3}
-- Names are spelled out because a client joins the number 6 to text as "6.0".
local counts = {"w1", "w2", "w3", "w4", "w5", "w6", "w7", "w8", "w9", "w10", "w11", "w12"}
local buttons = {"L1", "L2", "L3", "L4", "L5", "L6", "L7", "L8", "L9", "L10", "L11", "L12"}
local goats = {"g1", "g2", "g3", "g4", "g5", "g6", "g7", "g8", "g9", "g10", "g11", "g12", "g13", "g14", "g15", "g16"}

hook.Add("Update", "Quarry.react", function(dt)
    local game = view.data
    if not game.plot then return end
    clock = clock + dt
    float = math.min(1, float + dt * 1.6)
    cheer = math.min(1, cheer + dt * 0.8)
    local home = plots[game.plot]
    local rock = {x = home.x, y = 1.4, z = home.z + shared.ROCK_OUT * home.out}
    -- Down a cavern the sparks fly where the player stands, at whichever node they are working.
    if game.where > 0 and view.player.x then rock = {x = view.player.x, y = shared.FLOOR + 1.4, z = view.player.z} end
    if mined < 0 then -- first snapshot: nothing happened yet
        mined = game.mined
        bought = game.bought
        sold = game.sold
        depth = game.depth
        helped = game.helped
        where = game.where
    end
    if game.where ~= where then -- the lift arrived
        where = game.where
        audio.play("back")
        camera.shake(0.2, 0.5)
    end
    thanks = math.min(1, thanks + dt * 0.5)
    if game.helped ~= helped then
        helped = game.helped
        thanks = 0
        audio.play("sell")
    end
    if game.depth ~= depth then -- dug a level deeper
        depth = game.depth
        audio.play("back")
        camera.shake(0.5, 0.8)
        scene.particles(rock, {color = "ffd92e", size = 0.2, lifetime = 1.5, amount = 60, speed = 7})
    end
    -- A rich seam: the rock face shines until it runs out.
    pulse = pulse + dt
    if game.seam > 0 and pulse > 0.3 then
        pulse = 0
        scene.light(rock, {color = "ffd92e", size = 7, lifetime = 0.4, energy = 2.5})
        scene.particles(rock, {color = "ffe680", size = 0.08, lifetime = 0.8, amount = 5, speed = 1.5, gravity = 0})
    end
    if game.mined ~= mined then
        mined = game.mined
        float = 0
        audio.play("pick")
        camera.shake(0.08, 0.1)
        scene.particles(rock, {color = "c9c2b8", size = 0.12, lifetime = 0.5, amount = 10, speed = 3})
        if game.smelter then scene.particles(rock, {color = "ffd92e", size = 0.1, lifetime = 0.6, amount = 6, speed = 4}) end
    end
    if game.sold ~= sold then
        sold = game.sold
        audio.play("sell")
        scene.particles({x = home.x + shared.DEPOT_X, y = 1.6, z = home.z}, {color = "ffd92e", size = 0.14, lifetime = 0.8, amount = 30, speed = 4})
    end
    if game.bought ~= bought then
        bought = game.bought
        cheer = 0
        audio.play("buy")
        local pad = {x = home.x, y = 1, z = home.z}
        scene.light(pad, {color = "7df08a", size = 8, lifetime = 0.6, energy = 3})
        scene.particles(pad, {color = "7df08a", size = 0.16, lifetime = 1, amount = 40, speed = 5, gravity = 0})
    end
    if game.away and not greeted then
        greeted = true
        audio.play("back")
    end
    -- The smelter's fire flickers.
    glow = glow + dt
    if game.smelter and glow > 0.4 then
        glow = 0
        scene.light({x = home.x + shared.DEPOT_X, y = 0.8, z = home.z + 1.4}, {color = "ff8a2a", size = 4, lifetime = 0.5, energy = 1.5})
    end
end)

-- Goats carry ore from each rock face to its depot and walk back empty. The
-- game allows sixteen local models, so the player's own plot is drawn first.
hook.Add("Render", "Quarry.goats", function(dt)
    local game = view.data
    if not game.plot then return end
    -- A crate from the shop rides on the player's head until it is unboxed.
    local carried = game.crate
    if game.moving > 0 then carried = game.moving end
    if carried > 0 and view.player.x then
        scene.model("carried", crates[carried], view.player.x, (view.player.y or 0) + 1.9, view.player.z, 0)
    end
    local used = 0
    for k, _ in ipairs(plots) do
        local plot = game.plot + k - 1
        if plot > shared.PLOTS then plot = plot - shared.PLOTS end
        local x = plots[plot].x
        local out = plots[plot].out
        local z = plots[plot].z
        local toDepot = 2.356 * out -- the model faces east at yaw 0
        local count = game[counts[plot]]
        for i, _ in ipairs(three) do
            if i <= count and used < 15 then
                used = used + 1
                local t = clock / 7 + i / 3 + plot / 8
                t = t - math.floor(t)
                local share = t * 2
                local model = "loaded"
                local yaw = toDepot
                if t > 0.5 then
                    share = 2 - t * 2
                    model = "worker"
                    yaw = toDepot + 3.1416
                end
                scene.model(goats[used], model, x - 0.8 + shared.DEPOT_X * 0.75 * share, 0, z + (shared.ROCK_OUT - 1.8) * out * (1 - share) + 1.4 * share, yaw)
            end
        end
    end
end)

hook.Add("Draw", "Quarry.hud", function()
    local game = view.data
    if not game.plot then return end
    local w = view.width
    local h = view.height
    local cx = w / 2

    -- Coins and income, then the next thing to buy and how close it is.
    draw.rect(16, 92, 300, 96, ink)
    draw.text(30, 126, game.coins, 30, gold)
    draw.text(30, 146, "COINS", 11, "ffffff90")
    draw.text(200, 118, game.rate, 16, green)
    if not game.smelter then draw.text(200, 140, "Ore  " .. game.stock, 14, white) end
    draw.text(30, 168, game.next, 14, white)
    draw.text(240, 168, game.dig, 14, game.digReady and green or "ffffff90")
    draw.rect(30, 174, 272, 6, "ffffff20")
    draw.rect(30, 174, 272 * game.progress, 6, game.digReady and green or gold)
    if game.crate > 0 then
        draw.rect(cx - 190, 144, 380, 34, ink)
        draw.text(cx - 172, 167, "Carrying: " .. tracks[game.crate].name .. ". Press [F] on your plot.", 15, gold)
    elseif game.moving > 0 then
        draw.rect(cx - 190, 144, 380, 34, ink)
        draw.text(cx - 172, 167, "Moving: " .. tracks[game.moving].name .. ". Press [F] to put it down.", 15, gold)
    end

    -- Who in this lobby has earned the most.
    draw.rect(16, 216, 300, 22, ink)
    draw.text(30, 232, "TOP QUARRIES HERE", 11, "ffffff90")
    for i, key in ipairs(rows) do
        if game[key] then
            draw.rect(16, 218 + i * 20, 300, 20, ink)
            draw.text(30, 233 + i * 20, game[key], 14, i == 1 and gold or white)
        end
    end
    if float < 1 then
        draw.opacity(1 - float * float)
        draw.text(cx + 40, h * 0.45 - float * 40, game.swing, 28, game.smelter and gold or white)
        draw.opacity(1)
    end
    if cheer < 1 then
        draw.opacity(1 - cheer * cheer)
        draw.text(cx - 70, h * 0.3, "Upgraded!", 34, green)
        draw.opacity(1)
    end
    if game.away then
        draw.rect(cx - 190, h * 0.2 - 26, 380, 38, ink)
        draw.text(cx - 172, h * 0.2, game.away, 18, gold)
    end
    if game.daily then
        draw.rect(cx - 190, h * 0.2 + 18, 380, 38, ink)
        draw.text(cx - 172, h * 0.2 + 44, game.daily, 18, green)
    end
    local place = "Surface"
    if game.where > 0 then place = layers[game.where].name end
    draw.text(30, 204, place .. "      [Q]  Ledger", 13, "ffffffb0")
    -- A chain of swings fills the bar; it empties if you stop.
    if game.combo > 1 then
        draw.rect(cx - 102, h * 0.62, 204, 14, ink)
        draw.rect(cx - 100, h * 0.62 + 2, 200 * game.combo / shared.COMBO_MAX, 10, game.combo == shared.COMBO_MAX and gold or green)
        draw.text(cx + 110, h * 0.62 + 12, game.chain, 14, white)
    end
    if game.seam > 0 then
        draw.rect(cx - 150, 92, 300, 44, "7a5a00d0")
        draw.text(cx - 132, 118, "RICH SEAM!  Swings pay 5x", 18, gold)
        draw.rect(cx - 150, 132, 300 * game.seam / shared.SEAM_SECONDS, 4, gold)
    end
    if thanks < 1 then
        draw.opacity(1 - thanks * thanks)
        draw.text(cx - 110, h * 0.36, "A neighbour lent a hand!", 20, green)
        draw.opacity(1)
    end

    local target = view.target
    if not target or target.distance > shared.REACH then return end
    local part = target.Rock or target.Depot
    if target.Machine then
        if target.Machine.plot == game.plot then
            draw.rect(cx - 190, h - 56, 380, 36, ink)
            draw.text(cx - 172, h - 32, "[E]  Pick up the " .. target.Machine.name .. " to move it", 16, white)
        end
    elseif target.Cashier then
        draw.rect(cx - 190, h - 56, 380, 36, ink)
        draw.text(cx - 172, h - 32, "[E]  Talk to " .. target.Cashier.name, 16, white)
    elseif target.Crate then
        draw.rect(cx - 190, h - 56, 380, 36, ink)
        draw.text(cx - 172, h - 32, "[E]  Buy " .. target.Crate.name .. " for " .. game[prices[target.Crate.track]] .. " coins", 16, white)
    elseif target.Node then
        draw.rect(cx - 190, h - 56, 380, 36, ink)
        draw.text(cx - 172, h - 32, "[Click] or [E]  Mine " .. target.Node.ore, 16, white)
    elseif target.Lift then
        local line = "[E]  Ride up to your plot"
        if target.Lift.layer == 0 then
            line = "[E]  Open your mine shaft"
            if target.Lift.plot ~= game.plot then line = "This shaft belongs to someone else" end
        end
        draw.rect(cx - 190, h - 56, 380, 36, ink)
        draw.text(cx - 172, h - 32, line, 16, white)
    end
    if not part then return end
    local line = "This quarry belongs to someone else"
    if target.Rock and part.plot ~= game.plot then line = "[Click]  Lend a hand: you both get paid" end
    if part.plot == game.plot then
        if target.Rock then
            line = "[Click] or [E]  Swing your pick"
        elseif target.Depot then
            line = game.smelter and "The smelter sells your ore as you mine" or "[E]  Sell " .. game.stock .. " ore"
        end
    end
    draw.rect(cx - 190, h - 56, 380, 36, ink)
    draw.text(cx - 172, h - 32, line, 16, white)
end)

-- Before a plot is claimed: say what to do, and prompt at a free sign.
hook.Add("Draw", "Quarry.claim", function()
    local game = view.data
    if game.plot or not game.coins then return end
    local cx = view.width / 2
    draw.rect(cx - 230, 96, 460, 40, ink)
    draw.text(cx - 212, 122, "Find a free plot and press [E] on its sign to claim it", 17, gold)
    local target = view.target
    if target and target.Sign and target.Sign.free and target.distance <= shared.REACH then
        draw.rect(cx - 190, view.height - 56, 380, 36, ink)
        draw.text(cx - 172, view.height - 32, "[E]  Claim this plot", 16, white)
    end
end)

hook.Add("DrawWorld", "Quarry.signs", function(entity)
    if entity.distance > 30 then return end
    if entity.Sign then
        draw.billboard(2.2, 2.4)
        draw.rect(0, 0, 320, 96, ink)
        draw.text(14, 44, entity.Sign.title, 30, gold)
        draw.text(14, 76, entity.Sign.detail, 18, white)
    elseif entity.Crate and entity.distance < 14 then
        draw.billboard(1.9, 2.2)
        draw.rect(0, 0, 320, 96, ink)
        draw.text(14, 34, entity.Crate.name, 26, gold)
        draw.text(14, 58, entity.Crate.blurb, 15, white)
        draw.text(14, 84, (view.data[prices[entity.Crate.track]] or "?") .. " coins", 20, green)
        draw.text(200, 84, view.data[levels[entity.Crate.track]] or "", 15, "ffffffb0")
    elseif entity.Cashier and entity.distance < 14 then
        draw.billboard(1.7, 2.3)
        draw.rect(0, 0, 320, 60, ink)
        draw.text(14, 38, entity.Cashier.name .. "  /  Cashier", 26, gold)
    end
end)

-- The ledger: the whole upgrade list, and what digging deeper is worth.
hook.Add("Input", "Quarry.menus", function(key, pressed)
    if not pressed or not view.data.plot then return end
    local target = view.target
    if key == "Q" then
        ui.open("ledger")
    elseif key == "E" and target and target.Cashier and target.distance <= shared.REACH then
        said = 0
        ui.open("talk")
    elseif key == "E" and target and target.Crate and target.distance <= shared.REACH then
        picked = target.Crate.track
        ui.open("buy")
    elseif key == "E" and target and target.Lift and target.Lift.plot == view.data.plot and target.distance <= shared.REACH then
        ui.open("lift")
    end
end)

hook.Add("DrawMenu", "Quarry.ledger", function(menu)
    local game = view.data
    local x = view.width / 2 - 200
    local y = view.height / 2 - 250
    -- The lift: every cavern, with the ones not yet reached greyed out.
    if menu == "lift" then
        draw.rect(x, y, 400, 500, "14102cf0")
        draw.text(x + 20, y + 36, "Your mine shaft", 24, gold)
        for i, layer in ipairs(layers) do
            local open = i <= game.depth
            if i == game.depth + 1 then -- the next one down can be dug
                draw.button("dig", x + 20, y + 22 + i * 32, 240, 28, "Dig to " .. layer.name .. "   " .. game.dig, game.digReady and "6b5a14" or "26222e", game.digReady and "ffe14a" or "ffffff80", game.digReady)
            else
                draw.button(buttons[i], x + 20, y + 22 + i * 32, 240, 28, layer.name, open and "304b3a" or "26222e", open and "fff3d7" or "ffffff50", open)
            end
            draw.text(x + 272, y + 42 + i * 32, layer.ore, 13, layer.color)
        end
        draw.button("close", x + 110, y + 450, 180, 36, "Stay here", "304b3a", "fff3d7", true)
        return
    end
    -- The cashier: three questions, and her answer to the last one asked.
    if menu == "talk" then
        draw.rect(x, y + 80, 400, 330, "14102cf0")
        draw.text(x + 20, y + 116, "Greta  /  Cashier", 22, gold)
        draw.text(x + 20, y + 144, "Welcome to Quarry Supplies. Crates are on", 14, white)
        draw.text(x + 20, y + 162, "the shelves at the back.", 14, white)
        for i, line in ipairs(talk) do
            draw.button(line.id, x + 20, y + 142 + i * 38, 360, 32, line.ask, "304b3a", "fff3d7", true)
            if i == said then
                draw.text(x + 20, y + 320, line.one, 14, gold)
                draw.text(x + 20, y + 338, line.two, 14, gold)
            end
        end
        draw.button("close", x + 110, y + 358, 180, 36, "Goodbye", "304b3a", "fff3d7", true)
        return
    end
    -- The shop's popup: what the crate is, what it costs, and a choice.
    if menu == "buy" then
        local track = tracks[picked]
        draw.rect(x, y + 120, 400, 220, "14102cf0")
        draw.rect(x + 20, y + 140, 56, 56, track.color)
        draw.text(x + 92, y + 164, track.name, 24, gold)
        draw.text(x + 92, y + 188, track.blurb, 14, white)
        draw.text(x + 20, y + 232, "You have:  " .. game[levels[picked]], 15, "ffffffb0")
        draw.text(x + 20, y + 258, "Price:  " .. game[prices[picked]] .. " coins", 18, green)
        draw.button("buy", x + 20, y + 284, 172, 40, "Buy", "6b5a14", "ffe14a", true)
        draw.button("close", x + 208, y + 284, 172, 40, "Cancel", "304b3a", "fff3d7", true)
        return
    end
    draw.rect(x, y, 400, 500, "14102cf0")
    draw.text(x + 20, y + 36, "Quarry ledger", 24, gold)
    for i, track in ipairs(tracks) do
        draw.rect(x + 20, y + 54 + i * 60, 8, 44, track.color)
        draw.text(x + 40, y + 74 + i * 60, track.name, 18, white)
        draw.text(x + 40, y + 94 + i * 60, track.blurb, 13, "ffffffb0")
        draw.text(x + 270, y + 74 + i * 60, game[levels[i]], 15, green)
        draw.text(x + 270, y + 94 + i * 60, "next " .. game[prices[i]], 13, gold)
    end
    draw.text(x + 20, y + 370, "Buy crates at the shop in town and carry", 13, "ffffffb0")
    draw.text(x + 20, y + 388, "them home, one at a time.", 13, "ffffffb0")
    draw.text(x + 20, y + 400, "Dig your shaft deeper from the lift on your", 13, "ffffffb0")
    draw.text(x + 20, y + 418, "plot: every cavern down pays more.", 13, "ffffffb0")
    draw.button("close", x + 110, y + 440, 180, 40, "Close", "304b3a", "fff3d7", true)
end)

hook.Add("Click", "Quarry.ledger", function(menu, button)
    if menu == "talk" and button ~= "close" then -- an answer keeps the conversation open
        for i, line in ipairs(talk) do
            if button == line.id then said = i end
        end
        return
    end
    for i, id in ipairs(buttons) do
        if button == id then net.send("ride", {layer = i}) end
    end
    if button == "dig" then net.send("dig", {}) end
    if button == "buy" then net.send("buy", {}) end
    ui.close()
end)
