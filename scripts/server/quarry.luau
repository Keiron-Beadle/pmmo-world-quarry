-- Quarry Tycoon. Players find a free plot and claim it. They mine its rock face
-- by hand and sell ore at the depot. The shop in town sells crates: a better
-- pick, a smelter that sells for them, goats and drill rigs. A crate is carried
-- home and unboxed on the plot. The lift on each plot digs down to caverns that
-- pay more. A quarry with a smelter keeps earning while its owner is away.
--
-- The server owns all of it. Clients only draw, and react to numbers changing.
local rules = {
    click_limit = 12,   -- most swings a second that count
    worker_rate = 4,    -- ore a second from each goat
    drill_rate = 20,    -- ore a second from each drill rig
    away_share = 0.5,   -- an unattended quarry works at half speed
    seam = 5,           -- swings pay this many times over during a rich seam
    combo = 0.02,       -- each swing in a chain adds this much, up to shared.COMBO_MAX
    combo_gap = 1.5,    -- seconds before a chain is lost
    node = 3,           -- a swing at an ore node in your deepest cavern pays this many times a swing at home
    node_hits = 25,     -- swings before a node crumbles
    node_rest = 20,     -- seconds before it grows back
    help = 0.5,         -- share paid to both sides for a swing at a neighbour's rock
    streak_limit = 7,   -- days in a row that keep raising the daily bonus
    stock_limit = 250,  -- ore the depot holds before a smelter is built
    cap = 2000000000,   -- saved numbers are signed 32-bit
}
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
local tracks = TRACKS
local DIG = 50000 -- digging to cavern n costs this times n to the fourth
local DIG_SWINGS = 40 -- swings to dig out the first blockage; each one after takes this many more

local now = 0
local profiles = {} -- player ID -> saved progress and what it adds up to
local owners = {}   -- plot number -> player ID
local outbox = {}   -- player ID -> notice
local ranks = {}    -- who in this lobby has earned most, as lines of text

-- What the next crate of one kind costs this player.
local function price(profile, i)
    local cost = tracks[i].base
    for _ = 1, profile[tracks[i].key] do cost = math.min(rules.cap, cost * tracks[i].growth) end
    return math.floor(cost)
end

-- What it costs to dig the shaft down to the next cavern, or nil at the bottom.
local function digCost(profile)
    if profile.depth >= #LAYERS then return nil end
    local n = profile.depth + 1
    return math.min(rules.cap, DIG * n * n * n * n)
end

-- Work out what a quarry has from the crates unboxed on it.
local function tally(profile)
    profile.power = 1 + 2 * profile.pick -- ore a swing
    profile.tier = math.min(4, 1 + profile.depth) -- how the rock face looks
    profile.workers = math.min(3, profile.goat) -- goats drawn; they all count
    profile.drills = profile.drill
    profile.smelter = profile.smelt > 0
    profile.value = (1 + profile.depth) * (1 + 0.5 * profile.smelt) -- coins an ore
    profile.rate = (profile.goat * rules.worker_rate + profile.drill * rules.drill_rate) * profile.value -- coins a second
end

local function earn(profile, coins)
    coins = math.floor(coins)
    profile.coins = math.min(rules.cap, profile.coins + coins)
    profile.total = math.min(rules.cap, profile.total + coins)
end

local function short(n)
    n = math.floor(n)
    if n >= 1000000 then return math.floor(n / 100000) / 10 .. "M" end
    if n >= 10000 then return math.floor(n / 100) / 10 .. "k" end
    return "" .. n
end

-- ---- Plots ------------------------------------------------------------------
local function centre(plot) return PLOTS[plot] end

-- Where a machine stands, from the centre of its plot. Saved in tenths of a
-- metre plus 1000, so that zero means it was never placed.
local DEFAULT = {{x = 0, z = 0}, {x = -7, z = 4}, {x = -7, z = -4}, {x = 7, z = -5}}
local function spot(profile, i)
    if profile["x" .. i] == 0 then return DEFAULT[i] end
    return {x = (profile["x" .. i] - 1000) / 10, z = (profile["z" .. i] - 1000) / 10}
end

local function place(id, model, x, z, width, height)
    local entity = ecs.find(id) or ecs.spawn(id)
    entity:set("Position", {x = x, z = z, yaw = 0})
    entity:set("Bounds", {width = width, depth = width, height = height})
    entity:set("Model", {id = model})
    return entity
end

local function remove(id)
    local entity = ecs.find(id)
    if entity then entity:despawn() end
end

-- Rebuild what stands on a plot. A free plot keeps only its sign.
local function build(plot)
    local at = centre(plot)
    local x, z, out = at.x, at.z, at.out
    local profile = profiles[owners[plot]]
    local sign = place("sign" .. plot, "sign", x, z + shared.SIGN_OUT * out, 0.6, 1.6)
    remove("pad" .. plot) -- the delivery pad of an earlier version
    -- Machines stand where their owner put them. One being carried is not there.
    for i, track in ipairs(tracks) do
        local id = "m" .. plot .. "_" .. i
        if track.machine and profile and profile[track.key] > 0 and profile.moving ~= i then
            local at = spot(profile, i)
            place(id, track.machine, x + at.x, z + at.z, 2.2, 2):set("Machine", {plot = plot, track = i, name = track.name})
        else
            remove(id)
        end
    end
    if not profile then
        sign:set("Sign", {title = "Free plot", detail = "Stand here and press B", plot = plot, free = true})
        for _, part in ipairs({"rock", "depot", "plift", "block"}) do remove(part .. plot) end
        return
    end
    place("plift" .. plot, "lift", x + shared.LIFT_X, z + shared.LIFT_OUT * out, 3, 3.6):set("Lift", {layer = 0, plot = plot})
    sign:set("Sign", {plot = plot, title = profile.name, detail = profile.depth > 0 and "Reached " .. LAYERS[math.min(profile.depth, #LAYERS)].name or "Surface quarry"})
    place("rock" .. plot, "rock" .. profile.tier, x, z + shared.ROCK_OUT * out, 3.4, 2.6):set("Rock", {plot = plot})
    place("depot" .. plot, "depot", x + shared.DEPOT_X, z, 2.4, 2):set("Depot", {plot = plot})
    local cost = digCost(profile)
    if cost then
        place("block" .. plot, "blockage", x + shared.BLOCK_X, z + shared.BLOCK_OUT * out, 2.8, 2.2):set("Block", {plot = plot, name = LAYERS[profile.depth + 1].name, left = short(cost - profile.dug), progress = profile.dug / cost})
    else
        remove("block" .. plot)
    end
end

hook.Add("Start", "Quarry.setup", function()
    -- Plots belong to whoever is here now, so nothing from an earlier session stays.
    for plot = 1, shared.PLOTS do build(plot) end
    remove("lift0") -- the shared lift of an earlier version
    for plot = shared.PLOTS + 1, 16 do
        for _, part in ipairs({"sign", "rock", "depot", "pad"}) do remove(part .. plot) end
    end
    -- The shop in town: a shelf for each kind of crate.
    remove("board") -- the richest quarries sign of an earlier version
    place("shop", "sign", 3.2, -10.8, 0.6, 1.6):set("Sign", {title = "Quarry Supplies", detail = "Come in: crates on the shelves"})
    place("cashier", "cashier", -7, -15.5, 1.6, 1.6):set("Cashier", {name = "Greta"})
    for i, track in ipairs(tracks) do
        place("shelf" .. i, "shelf" .. i, -10 + i * 4, -22.9, 1.5, 1.4):set("Crate", {track = i, name = track.name, blurb = track.blurb})
    end
    -- In every cavern, a lift back up and some ore.
    for i, layer in ipairs(LAYERS) do
        place("lift" .. i, "lift", layer.x, layer.z, 3, 3.6):set("Lift", {layer = i})
        for k, spot in ipairs(NODES) do
            place("node" .. i .. "_" .. k, "node" .. i, layer.x + spot.x, layer.z + spot.z, 2.6, 2.2):set("Node", {layer = i, spot = k, ore = layer.ore})
        end
    end
end)

-- ---- Saving -----------------------------------------------------------------
local KEYS = {"coins", "stock", "total", "seen", "depth", "day", "streak", "home", "pick", "smelt", "goat", "drill", "crate", "v", "dug", "x2", "z2", "x3", "z3", "x4", "z4"}
local VERSION = 2 -- progress saved before the shop existed is wiped

local function save(player)
    local profile = profiles[player.id]
    -- A guest's empty quarry is never written over a profile that is still loading.
    if not profile or not profile.ready and now < profile.joined + 5 * HZ then return end
    profile.seen = math.floor(ecs.now())
    profile.coins, profile.total = math.floor(profile.coins), math.floor(profile.total)
    for _, key in ipairs(KEYS) do
        if profile[key] ~= profile.saved[key] then
            player:save(key, profile[key])
            profile.saved[key] = profile[key]
        end
    end
end

-- A signed-in profile arrives after the player joins, so this runs twice and
-- the second pass replaces the guest's empty quarry with the real one.
local function arrive(player, ready)
    local id = player.id
    local old = profiles[id]
    local profile = {name = #player.name <= 28 and player.name or "Player " .. id, saved = {}, carry = 0, swings = 0, mined = 0, bought = 0, combo = 0, last = 0, ready = ready or old and old.ready, joined = old and old.joined or now}
    for _, key in ipairs(KEYS) do
        profile[key] = player:read(key) or 0
        profile.saved[key] = profile[key]
    end
    if profile.v ~= VERSION then
        for _, key in ipairs({"coins", "stock", "total", "depth", "pick", "smelt", "goat", "drill", "crate", "dug"}) do profile[key] = 0 end
        profile.v = VERSION
    end
    tally(profile)
    -- Keep the plot claimed this session, or take back the one from last time if it is free.
    profile.plot = old and old.plot
    if not profile.plot and PLOTS[profile.home] and not owners[profile.home] then profile.plot = profile.home end
    profile.where = old and old.where
    profiles[id] = profile
    if profile.plot then owners[profile.plot] = id end
    -- Pay for the time away, at part speed and up to a limit.
    local away = math.min(math.floor(ecs.now()) - profile.seen, shared.AWAY_HOURS * 3600)
    if profile.smelter and profile.seen > 0 and away > 60 then
        local paid = math.floor(away * profile.rate * rules.away_share)
        if paid > 0 then
            earn(profile, paid)
            profile.away, profile.awayUntil = "While you were away:  +" .. paid .. " coins", now + 8 * HZ
        end
    end
    -- A bonus for the first visit of each day, bigger for days in a row.
    local day = math.floor(ecs.now() / 86400)
    if profile.ready and profile.day ~= day then
        local first = profile.day == 0 -- a first ever visit starts the count and pays nothing
        profile.streak = profile.day == day - 1 and math.min(rules.streak_limit, profile.streak + 1) or 1
        profile.day = day
        if not first then
            local bonus = profile.streak * math.max(25, math.floor(profile.rate * 120))
            earn(profile, bonus)
            profile.daily, profile.awayUntil = "Day " .. profile.streak .. " bonus:  +" .. bonus .. " coins", now + 8 * HZ
        end
    end
    save(player)
    if profile.plot then build(profile.plot) end
end
hook.Add("Join", "Quarry.arrive", function(player) arrive(player, false) end)
hook.Add("ProfileReady", "Quarry.arrive", function(player) arrive(player, true) end)
hook.Add("Tick", "Quarry.save", save)

-- ---- Playing ----------------------------------------------------------------
input.bind("E", shared.REACH)
input.bind("B") -- put down what you carry, or claim the plot you stand on
input.bind("F") -- the same; B is the key other worlds are known to use this way
input.bind("Mouse1", shared.REACH) -- in case the pickaxe is not in hand

-- Swings are counted per second so an autoclicker gains nothing past the limit.
local function allowed(profile)
    -- A click can arrive twice, once from the pickaxe and once as a bound key.
    if now - (profile.swung or -9) < 4 then return false end
    profile.swung = now
    if now - (profile.window or 0) >= HZ then profile.window, profile.swings = now, 0 end
    profile.swings = profile.swings + 1
    return profile.swings <= rules.click_limit
end

local function mine(profile)
    if not allowed(profile) then return end
    -- Swings close together build a chain, and a rich seam multiplies the lot.
    profile.combo = now - profile.last <= rules.combo_gap * HZ and math.min(shared.COMBO_MAX, profile.combo + 1) or 1
    profile.last = now
    local gain = profile.power * (1 + rules.combo * (profile.combo - 1))
    if now < (profile.seamUntil or 0) then gain = gain * rules.seam end
    profile.mined = profile.mined + 1
    if profile.smelter then
        profile.hit = math.floor(gain * profile.value)
        earn(profile, profile.hit)
    else
        profile.hit = math.floor(gain)
        profile.stock = math.min(rules.stock_limit, profile.stock + profile.hit)
    end
end

-- A swing at a neighbour's rock pays both of you part of what you each make.
local function help(profile, owner)
    if not allowed(profile) then return end
    profile.mined = profile.mined + 1
    profile.hit = math.max(1, math.floor(profile.power * profile.value * rules.help))
    earn(profile, profile.hit)
    earn(owner, math.max(1, math.floor(owner.power * owner.value * rules.help)))
    owner.helped = (owner.helped or 0) + 1
end

-- Ore nodes in the caverns are shared: anyone down there can work them, and a
-- node crumbles after enough swings and grows back a little later.
local nodes = {} -- entity ID -> {left, back}

local function strike(profile, entity)
    local node = entity:get("Node")
    local state = nodes[entity.id] or {left = rules.node_hits}
    nodes[entity.id] = state
    if state.back or node.layer > profile.depth or not allowed(profile) then return end
    profile.combo = now - profile.last <= rules.combo_gap * HZ and math.min(shared.COMBO_MAX, profile.combo + 1) or 1
    profile.last = now
    -- The deepest cavern you have reached pays best; the ones above it pay less.
    local gain = profile.power * profile.value * rules.node * (1 + node.layer) / (1 + profile.depth) * (1 + rules.combo * (profile.combo - 1))
    profile.mined = profile.mined + 1
    profile.hit = math.max(1, math.floor(gain))
    earn(profile, profile.hit)
    state.left = state.left - 1
    if state.left <= 0 then
        state.back = now + rules.node_rest * HZ
        entity:set("Model", {id = "rubble"})
    end
end

local function claim(player, profile, plot)
    if profile.plot then
        outbox[player.id] = "You already have a plot."
    elseif owners[plot] then
        outbox[player.id] = "That plot is taken."
    else
        profile.plot, profile.home = plot, plot
        owners[plot] = player.id
        save(player)
        build(plot)
        outbox[player.id] = "This plot is yours. Swing at the rock face to start."
    end
end

-- Send a player to a cavern they have opened, or back to the surface.
local function ride(player, layer)
    local profile = profiles[player.id]
    if not profile then return end
    local to = LAYERS[layer]
    local home = PLOTS[profile.plot or 0]
    if layer == 0 then -- up to their own plot, or to town without one
        player:teleport({x = home and home.x + shared.LIFT_X - 3 or 0, y = 0.9, z = home and home.z + shared.LIFT_OUT * home.out or 0}, 0)
    elseif to and layer <= profile.depth then
        player:teleport({x = to.x, y = shared.FLOOR + 0.9, z = to.z + 4}, 0)
    else
        return
    end
    profile.where = layer
end
-- A message is one byte: which cavern.
net.receive("ride", function(bits, player)
    if bits == 8 then ride(player, net.readUInt(8)) end
end)

-- The way down is blocked. Each swing at the blockage spends coins on digging
-- it out, so going deeper takes both money and time. What is spent is kept.
local function dig(player, profile)
    local cost = digCost(profile)
    if not cost or not allowed(profile) then return end
    local left = cost - profile.dug
    local swing = math.min(left, math.ceil(cost / (DIG_SWINGS * (profile.depth + 1))))
    if profile.coins < 1 then
        outbox[player.id] = "Digging costs coins: " .. left .. " more to reach " .. LAYERS[profile.depth + 1].name .. "."
        return
    end
    swing = math.min(swing, math.floor(profile.coins))
    profile.coins = profile.coins - swing
    profile.dug = profile.dug + swing
    profile.mined = profile.mined + 1
    profile.hit = -swing
    if profile.dug >= cost then
        profile.dug = 0
        profile.depth = profile.depth + 1
        tally(profile)
        outbox[player.id] = "The shaft reaches " .. LAYERS[profile.depth].name .. "! Ride the lift down."
    end
    build(profile.plot)
end

local function sell(player, profile)
    if profile.smelter then
        outbox[player.id] = "The smelter sells your ore for you."
    elseif profile.stock == 0 then
        outbox[player.id] = "Mine the rock face first, then sell here."
    else
        earn(profile, profile.stock * profile.value)
        profile.stock = 0
        profile.sold = (profile.sold or 0) + 1
    end
end

-- Buying is confirmed from a popup on the client, so it only counts for the
-- shelf the server saw this player press E at, and only for a little while.
-- Buying is confirmed from a popup on the client, which says which shelf it
-- was opened at. The server checks the player is standing in the shop.
net.receive("buy", function(bits, player)
    if bits ~= 8 then return end
    local profile = profiles[player.id]
    local i = net.readUInt(8)
    if not profile or not tracks[i] then return end
    if player.x and (math.abs(player.x) > 10 or player.z > -11 or player.z < -25) then return end
    local cost = price(profile, i)
    if not profile.plot then
        outbox[player.id] = "Claim a plot first: you need somewhere to put it."
    elseif profile.crate > 0 then
        outbox[player.id] = "Carry home the crate you have first."
    elseif profile.coins < cost then
        outbox[player.id] = tracks[i].name .. " costs " .. cost .. " coins."
    else
        profile.coins = profile.coins - cost
        profile.crate = i
        save(player)
        outbox[player.id] = "Carry it to your plot and press B to unbox it."
    end
end)

-- F puts down what the player carries, where they stand: a crate is unboxed,
-- and a machine picked up to be moved is set down again. The first machine of
-- each kind, and any machine being moved, needs clear ground on the plot.
local function setDown(player, profile)
    local i = profile.moving or profile.crate
    local at = centre(profile.plot or 0)
    if not at or i == 0 or not player.x then return end
    local track = tracks[i]
    local dx, dz = player.x - at.x, player.z - at.z
    if math.abs(dx) > shared.PLOT or math.abs(dz) > shared.PLOT then
        outbox[player.id] = "Stand on your own plot to put it down."
        return
    end
    if track.machine and (profile.moving or profile[track.key] == 0) then
        local taken = {
            {x = 0, z = shared.ROCK_OUT * at.out}, {x = shared.DEPOT_X, z = 0},
            {x = shared.LIFT_X, z = shared.LIFT_OUT * at.out}, {x = 0, z = shared.SIGN_OUT * at.out},
            {x = shared.BLOCK_X, z = shared.BLOCK_OUT * at.out},
        }
        for k, other in ipairs(tracks) do
            if other.machine and k ~= i and profile[other.key] > 0 then taken[#taken + 1] = spot(profile, k) end
        end
        for _, t in ipairs(taken) do
            if math.abs(dx - t.x) < 3 and math.abs(dz - t.z) < 3 then
                outbox[player.id] = "Too close to something else. Step away a little."
                return
            end
        end
        profile["x" .. i], profile["z" .. i] = math.floor(dx * 10 + 0.5) + 1000, math.floor(dz * 10 + 0.5) + 1000
    end
    if profile.moving then
        profile.moving = nil
        outbox[player.id] = track.name .. " moved."
    else
        profile[track.key] = profile[track.key] + 1
        profile.crate = 0
        profile.bought = profile.bought + 1
        tally(profile)
        if profile.smelter and profile.stock > 0 then -- the smelter clears the depot
            earn(profile, profile.stock * profile.value)
            profile.stock = 0
        end
        outbox[player.id] = track.name .. " unboxed: level " .. profile[track.key]
    end
    save(player)
    build(profile.plot)
end

hook.Add("Input", "Quarry.use", function(player, key, entity)
    local profile = profiles[player.id]
    if not profile then return end
    if key == "F" or key == "B" then
        -- No plot yet: this claims the free plot they are standing on, with no aiming needed.
        if not profile.plot and player.x then
            for plot, at in ipairs(PLOTS) do
                if math.abs(player.x - at.x) <= shared.PLOT and math.abs(player.z - at.z) <= shared.PLOT then claim(player, profile, plot) end
            end
        else
            setDown(player, profile)
        end
        return
    end
    if not entity then return end
    local machine = entity:get("Machine")
    if machine then -- pick up your own machine to move it
        if key ~= "E" or machine.plot ~= profile.plot then return end
        if profile.crate > 0 or profile.moving then
            outbox[player.id] = "Put down what you are carrying first."
        else
            profile.moving = machine.track
            build(profile.plot)
            outbox[player.id] = "Carry it where you want it and press B."
        end
        return
    end
    if entity:has("Block") then
        if entity:get("Block").plot == profile.plot then dig(player, profile) end
        return
    elseif entity:has("Node") then
        strike(profile, entity)
        return
    elseif entity:has("Lift") then
        -- Going down is chosen from a menu on the client; any lift below goes up.
        if key == "E" and entity:get("Lift").layer > 0 then ride(player, 0) end
        return
    end
    if entity:has("Crate") then return end -- the client opens the shop's popup
    local sign = entity:get("Sign")
    if sign then
        if key == "E" and sign.free then claim(player, profile, sign.plot) end
        return
    end
    local part = entity:get("Rock") or entity:get("Depot")
    if not part then return end
    if part.plot ~= profile.plot then
        local owner = profiles[owners[part.plot]]
        if entity:has("Rock") and owner then
            help(profile, owner)
        elseif key == "E" then
            outbox[player.id] = "That is " .. (owner or profile).name .. "'s quarry."
        end
    elseif entity:has("Rock") then
        mine(profile)
    elseif key ~= "E" then
        return -- a mouse click only swings the pick
    else
        sell(player, profile)
    end
end)

-- The pickaxe everyone holds. A swing counts when its holder stands at a rock
-- face: their own, or a neighbour's to lend a hand.
ecs.on("PrimaryPressed", {"Pick", "ToolInput"}, function(tool)
    local holder = tool:get("Owner")
    local profile = holder and profiles[holder.id]
    if not profile then return end
    local tick = tool:get("ToolInput").tick
    tool:set("Animation", {clip = "swing", start = tick, finish = tick + 14})
    for plot = 1, shared.PLOTS do
        local owner = profiles[owners[plot]]
        local at = centre(plot)
        local dx, dz = holder.x - at.x, holder.z - (at.z + shared.ROCK_OUT * at.out)
        if owner and dx * dx + dz * dz <= 16 then
            if owner == profile then mine(profile) else help(profile, owner) end
        end
        -- The pickaxe digs at your own blocked shaft too.
        dx, dz = holder.x - at.x - shared.BLOCK_X, holder.z - at.z - shared.BLOCK_OUT * at.out
        if owner == profile and dx * dx + dz * dz <= 12 then dig(holder, profile) end
    end
    local layer = LAYERS[profile.where or 0]
    if not layer then return end
    for k, spot in ipairs(NODES) do
        local dx, dz = holder.x - layer.x - spot.x, holder.z - layer.z - spot.z
        local entity = ecs.find("node" .. (profile.where or 0) .. "_" .. k)
        if entity and dx * dx + dz * dz <= 16 then strike(profile, entity) end
    end
end)


-- Clients print numbers with a decimal point, so everything shown is sent as text.
local function viewOf(profile)
    local dig = digCost(profile)
    local data = {
        plot = profile.plot, crate = profile.crate, moving = profile.moving or 0,
        coins = short(profile.coins), stock = "" .. profile.stock, smelter = profile.smelter,
        rate = "+" .. short(profile.rate) .. " /s", swing = (profile.hit or 0) < 0 and "-" .. short(-profile.hit) or "+" .. short(profile.hit or 0),
        depth = profile.depth, where = profile.where or 0, chain = "x" .. profile.combo, helped = profile.helped or 0,
        combo = now - profile.last <= rules.combo_gap * HZ and profile.combo or 0,
        seam = math.max(0, ((profile.seamUntil or 0) - now) / HZ),
        daily = now < (profile.awayUntil or 0) and profile.daily or nil,
        next = dig and "Dig to " .. LAYERS[profile.depth + 1].name or "The bottom of the world",
        progress = dig and profile.dug / dig or 1,
        dig = dig and short(dig - profile.dug) or "", digReady = dig ~= nil and profile.coins >= dig - profile.dug,
        mined = profile.mined, bought = profile.bought, sold = profile.sold or 0,
        away = now < (profile.awayUntil or 0) and profile.away or nil,
    }
    for i, row in ipairs(ranks) do data["b" .. i] = row end
    -- What each shelf charges this player, and how many of each they have unboxed.
    for i, track in ipairs(tracks) do
        data["p" .. i] = short(price(profile, i))
        data["l" .. i] = "Level " .. profile[track.key]
    end
    -- How many goats work each plot, so every client can draw the nearest ones.
    for plot = 1, shared.PLOTS do
        local owner = profiles[owners[plot]]
        data["w" .. plot] = owner and owner.workers or 0
    end
    return data
end

hook.Add("Step", "Quarry.run", function(tick, players)
    now = tick
    -- Once a second, rank the players here by what they have earned.
    if now % HZ == 0 then
        local list = {}
        for _, player in ipairs(players) do
            local profile = profiles[player.id]
            if profile and profile.plot then list[#list + 1] = profile end
        end
        for i = 2, #list do
            for k = i, 2, -1 do
                if list[k].total > list[k - 1].total then list[k], list[k - 1] = list[k - 1], list[k] end
            end
        end
        ranks = {}
        for i = 1, math.min(5, #list) do ranks[i] = i .. "   " .. list[i].name .. "   " .. short(list[i].total) end
    end
    local present = {}
    for _, player in ipairs(players) do
        local id = player.id
        local profile = profiles[id]
        present[id] = true
        if profile and not profile.plot then
            player.view = viewOf(profile) -- still looking for a plot
        elseif profile then
            -- Whole coins only: the fraction waits for the next step.
            profile.carry = profile.carry + profile.rate / HZ
            local whole = math.floor(profile.carry)
            if whole > 0 then
                profile.carry = profile.carry - whole
                earn(profile, whole)
            end
            -- Now and then the rock shows a rich seam, for whoever is there to swing at it.
            if (profile.power > 1 or profile.rate > 0 or profile.depth > 0) and now >= (profile.seamAt or 0) then
                if profile.seamAt then profile.seamUntil = now + shared.SEAM_SECONDS * HZ end
                profile.seamAt = now + (75 + (now + id * 37) % 60) * HZ
            end
            player.view = viewOf(profile)
        end
        player.notice = outbox[id]
        outbox[id] = nil
    end
    for id, state in pairs(nodes) do
        if state.back and now >= state.back then
            local entity = ecs.find(id)
            state.back, state.left = nil, rules.node_hits
            if entity then entity:set("Model", {id = "node" .. entity:get("Node").layer}) end
        end
    end
    for id, profile in pairs(profiles) do
        if not present[id] then
            profiles[id] = nil
            outbox[id] = nil
            if profile.plot then
                owners[profile.plot] = nil
                build(profile.plot)
            end
        end
    end
end)
