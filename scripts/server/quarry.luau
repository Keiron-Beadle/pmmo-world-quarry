-- Quarry Tycoon. Every player gets a plot. They mine its rock face by hand, sell
-- ore at the depot, and buy their way down one list of upgrades: better picks,
-- a smelter that sells for them, hired goats, drill rigs and richer veins. A
-- quarry with a smelter keeps earning while its owner is away.
--
-- The server owns all of it. Clients only draw, and react to numbers changing.
local rules = {
    click_limit = 12,   -- most swings a second that count
    worker_rate = 2,    -- ore a second from each goat
    drill_rate = 10,    -- ore a second from each drill rig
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
local POWER = {1, 2, 3, 5}   -- ore a swing, by pick
local VALUE = {1, 2, 5, 12}  -- coins an ore, by vein
local VEINS = {"Stone", "Copper", "Silver", "Gold"}
-- DATA BEGIN (written by tools/build.mjs; edit there)
local STAGES = {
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
local stages = STAGES
local DEEPER = 1500000 -- digging to the second cavern costs this; each one after costs more by the square of its number
local FIRST_DIG = 100 -- ponytail: cheap so the caverns can be looked at; raise it once they are known to work
local BOARD_SIZE = 5

local now = 0
local profiles = {} -- player ID -> saved progress and what it adds up to
local owners = {}   -- plot number -> player ID
local outbox = {}   -- player ID -> notice
local top = {}      -- richest quarries, by coins ever earned

local function nextStage(profile)
    local stage = stages[profile.stage + 1]
    if stage then return {name = stage.name, cost = stage.cost} end
    return {name = "Everything owned", cost = 0, done = true}
end

-- What it costs to dig the shaft down to the next cavern, or nil at the bottom.
local function digCost(profile)
    if profile.depth >= #LAYERS then return nil end
    return profile.depth == 0 and FIRST_DIG or math.min(rules.cap, DEEPER * profile.depth * profile.depth)
end

-- Work out what a quarry has from how many upgrades were bought.
local function tally(profile)
    local have = {pick = 0, worker = 0, drill = 0, vein = 0, smelter = 0}
    for i = 1, math.min(profile.stage, #stages) do
        local kind = stages[i].kind
        have[kind] = have[kind] + 1
    end
    profile.power = POWER[have.pick + 1]
    profile.tier = have.vein + 1
    profile.workers = have.worker
    profile.drills = have.drill
    profile.smelter = have.smelter > 0
    profile.value = VALUE[profile.tier] * (1 + profile.depth) -- each level down pays that much more
    profile.rate = (have.worker * rules.worker_rate + have.drill * rules.drill_rate) * profile.value -- coins a second
end

local function earn(profile, coins)
    profile.coins = math.min(rules.cap, profile.coins + coins)
    profile.total = math.min(rules.cap, profile.total + coins)
end

-- ---- Plots ------------------------------------------------------------------
local function centre(plot) return PLOTS[plot] end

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
    if not profile then
        sign:set("Sign", {title = "Free plot", detail = "Press E to claim it", plot = plot, free = true})
        for _, part in ipairs({"rock", "depot", "pad", "plift"}) do remove(part .. plot) end
        return
    end
    place("plift" .. plot, "lift", x + shared.LIFT_X, z + shared.LIFT_OUT * out, 3, 3.6):set("Lift", {layer = 0, plot = plot})
    sign:set("Sign", {plot = plot, title = profile.name, detail = profile.depth > 0 and "Reached " .. LAYERS[math.min(profile.depth, #LAYERS)].name or VEINS[profile.tier] .. " quarry"})
    place("rock" .. plot, "rock" .. profile.tier, x, z + shared.ROCK_OUT * out, 3.4, 2.6):set("Rock", {plot = plot})
    place("depot" .. plot, profile.drills > 0 and "rig" or profile.smelter and "smelter" or "depot", x + shared.DEPOT_X, z, 2.4, 2):set("Depot", {plot = plot})
    local nxt = nextStage(profile)
    local name, cost = nxt.name, nxt.cost
    place("pad" .. plot, "pad", x + shared.PAD_X, z, 1.8, 1.3):set("Pad", {plot = plot, name = name, cost = nxt.done and "" or cost .. " coins"})
end

local function publish()
    local fields, lines = {}, {}
    for i, entry in ipairs(top) do
        fields["name" .. i], fields["score" .. i] = entry.name, entry.score
        lines["n" .. i], lines["s" .. i] = i .. "   " .. entry.name, "" .. entry.score
    end
    local board = ecs.find("board")
    if board then
        board:set("Board", fields)
        board:set("Lines", lines)
    end
end

local function submit(name, score)
    local mine
    for _, entry in ipairs(top) do
        if entry.name == name then mine = entry end
    end
    if mine then
        if score <= mine.score then return end
        mine.score = score
    else
        if #top == BOARD_SIZE then
            if score <= top[BOARD_SIZE].score then return end
            top[BOARD_SIZE] = nil
        end
        top[#top + 1] = {name = name, score = score}
    end
    for i = #top, 2, -1 do
        if top[i].score > top[i - 1].score then top[i], top[i - 1] = top[i - 1], top[i] end
    end
    publish()
end

hook.Add("Start", "Quarry.setup", function()
    -- Plots belong to whoever is here now, so nothing from an earlier session stays.
    for plot = 1, shared.PLOTS do build(plot) end
    remove("lift0") -- the shared lift of an earlier version
    for plot = shared.PLOTS + 1, 16 do
        for _, part in ipairs({"sign", "rock", "depot", "pad"}) do remove(part .. plot) end
    end
    -- In every cavern, a lift back up and some ore.
    for i, layer in ipairs(LAYERS) do
        place("lift" .. i, "lift", layer.x, layer.z, 3, 3.6):set("Lift", {layer = i})
        for k, spot in ipairs(NODES) do
            place("node" .. i .. "_" .. k, "node" .. i, layer.x + spot.x, layer.z + spot.z, 2.6, 2.2):set("Node", {layer = i, spot = k, ore = layer.ore})
        end
    end
    local saved = place("board", "board", 0, -8, 0.9, 1.6):get("Board")
    if not saved then return end
    for i = 1, BOARD_SIZE do
        local name, score = saved["name" .. i], tonumber(saved["score" .. i] or "")
        if name and score then top[#top + 1] = {name = name, score = score} end
    end
    publish()
end)

-- ---- Saving -----------------------------------------------------------------
local KEYS = {"coins", "stock", "stage", "total", "seen", "depth", "day", "streak", "home"}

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
    if profile.total > 0 then submit(profile.name, profile.total) end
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
    profile.rides = (profile.rides or 0) + 1
end
net.receive("ride", function(player, data) ride(player, math.floor(tonumber(data.layer) or -1)) end)

-- Dig the shaft one cavern deeper. Nothing is lost, and everything pays more.
net.receive("dig", function(player)
    local profile = profiles[player.id]
    local cost = profile and profile.plot and digCost(profile)
    if not cost then return end
    if profile.coins < cost then
        outbox[player.id] = "Digging to " .. LAYERS[profile.depth + 1].name .. " costs " .. cost .. " coins."
        return
    end
    profile.coins = profile.coins - cost
    profile.depth = profile.depth + 1
    profile.deeper = (profile.deeper or 0) + 1
    tally(profile)
    save(player)
    build(profile.plot)
    outbox[player.id] = "The shaft reaches " .. LAYERS[profile.depth].name .. "!"
end)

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

local function buy(player, profile)
    local nxt = nextStage(profile)
    local name, cost = nxt.name, nxt.cost
    if nxt.done then
        outbox[player.id] = "You own every upgrade. Dig deeper from your lift."
        return
    end
    if profile.coins < cost then
        outbox[player.id] = name .. " costs " .. cost .. " coins."
        return
    end
    profile.coins = profile.coins - cost
    profile.stage = profile.stage + 1
    profile.bought = profile.bought + 1
    tally(profile)
    if profile.smelter and profile.stock > 0 then -- the new smelter clears the depot
        earn(profile, profile.stock * profile.value)
        profile.stock = 0
    end
    save(player)
    build(profile.plot)
    outbox[player.id] = "Bought: " .. name
end

hook.Add("Input", "Quarry.use", function(player, key, entity)
    local profile = profiles[player.id]
    if not profile or not entity then return end
    if entity:has("Node") then
        strike(profile, entity)
        return
    elseif entity:has("Lift") then
        -- Going down is chosen from a menu on the client; any lift below goes up.
        if key == "E" and entity:get("Lift").layer > 0 then ride(player, 0) end
        return
    end
    local sign = entity:get("Sign")
    if sign then
        if key == "E" and sign.free then claim(player, profile, sign.plot) end
        return
    end
    local part = entity:get("Rock") or entity:get("Depot") or entity:get("Pad")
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
    elseif entity:has("Depot") then
        sell(player, profile)
    else
        buy(player, profile)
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
    end
    local layer = LAYERS[profile.where or 0]
    if not layer then return end
    for k, spot in ipairs(NODES) do
        local dx, dz = holder.x - layer.x - spot.x, holder.z - layer.z - spot.z
        local entity = ecs.find("node" .. (profile.where or 0) .. "_" .. k)
        if entity and dx * dx + dz * dz <= 16 then strike(profile, entity) end
    end
end)

local function short(n)
    n = math.floor(n)
    if n >= 1000000 then return math.floor(n / 100000) / 10 .. "M" end
    if n >= 10000 then return math.floor(n / 100) / 10 .. "k" end
    return "" .. n
end

-- Clients print numbers with a decimal point, so everything shown is sent as text.
local function viewOf(profile)
    local at = centre(profile.plot or 0) -- nil until they claim a plot
    local nxt = nextStage(profile)
    local dig = digCost(profile)
    local goal = nxt.done and dig or nxt.cost -- what the progress bar counts towards
    local data = {
        plot = profile.plot, px = at and at.x, pz = at and at.z, out = at and at.out,
        coins = short(profile.coins), stock = "" .. profile.stock, smelter = profile.smelter,
        rate = "+" .. short(profile.rate) .. " /s", swing = "+" .. short(profile.hit or 0),
        stage = profile.stage, depth = profile.depth, where = profile.where or 0, rides = profile.rides or 0, chain = "x" .. profile.combo, deeper = profile.deeper or 0, helped = profile.helped or 0,
        combo = now - profile.last <= rules.combo_gap * HZ and profile.combo or 0,
        seam = math.max(0, ((profile.seamUntil or 0) - now) / HZ),
        streak = "Day " .. profile.streak, daily = now < (profile.awayUntil or 0) and profile.daily or nil,
        next = nxt.done and (dig and "Dig to " .. LAYERS[profile.depth + 1].name or "The bottom of the world") or nxt.name,
        cost = goal and short(goal) or "", ready = goal ~= nil and profile.coins >= goal,
        progress = goal and goal > 0 and math.min(1, profile.coins / goal) or 1,
        dig = dig and short(dig) or "", digReady = dig ~= nil and profile.coins >= dig,
        mined = profile.mined, bought = profile.bought, sold = profile.sold or 0,
        away = now < (profile.awayUntil or 0) and profile.away or nil,
    }
    -- How many goats work each plot, so every client can draw the nearest ones.
    for plot = 1, shared.PLOTS do
        local owner = profiles[owners[plot]]
        data["w" .. plot] = owner and owner.workers or 0
    end
    return data
end

hook.Add("Step", "Quarry.run", function(tick, players)
    now = tick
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
            if profile.stage + profile.depth > 0 and now >= (profile.seamAt or 0) then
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
