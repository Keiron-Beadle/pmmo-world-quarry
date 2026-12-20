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
    help = 0.5,         -- share paid to both sides for a swing at a neighbour's rock
    streak_limit = 7,   -- days in a row that keep raising the daily bonus
    stock_limit = 250,  -- ore the depot holds before a smelter is built
    cap = 2000000000,   -- saved numbers are signed 32-bit
}
local POWER = {1, 2, 3, 5}   -- ore a swing, by pick
local VALUE = {1, 2, 5, 12}  -- coins an ore, by vein
local VEINS = {"Stone", "Copper", "Silver", "Gold"}
local stages = shared.STAGES
local DEEPER = 500000 -- digging a level deeper costs this, times four for each level
local BOARD_SIZE = 5

local now = 0
local profiles = {} -- player ID -> saved progress and what it adds up to
local owners = {}   -- plot number -> player ID
local outbox = {}   -- player ID -> notice
local top = {}      -- richest quarries, by coins ever earned

local function nextStage(profile)
    local stage = stages[profile.stage + 1]
    if stage then return {name = stage.name, cost = stage.cost} end
    local cost = DEEPER
    for i = 1, math.min(profile.depth, 6) do cost = cost * 4 end
    return {name = "Dig to level " .. profile.depth + 2, cost = math.min(rules.cap, cost), deeper = true}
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
local function centre(plot)
    local x = -30 + math.floor((plot - 1) / 2) * 20
    local out = plot % 2 == 1 and -1 or 1
    return {x = x, z = out * 18, out = out}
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
    if not profile then
        sign:set("Sign", {title = "Free plot", detail = "Join to claim it"})
        for _, part in ipairs({"rock", "depot", "pad", "drill"}) do remove(part .. plot) end
        return
    end
    sign:set("Sign", {title = profile.name, detail = VEINS[profile.tier] .. " quarry   level " .. profile.depth + 1})
    place("rock" .. plot, "rock" .. profile.tier, x, z + shared.ROCK_OUT * out, 3.4, 2.6):set("Rock", {plot = plot})
    place("depot" .. plot, profile.smelter and "smelter" or "depot", x + shared.DEPOT_X, z, 2.4, 2):set("Depot", {plot = plot})
    local nxt = nextStage(profile)
    local name, cost = nxt.name, nxt.cost
    place("pad" .. plot, "pad", x + shared.PAD_X, z, 1.8, 1.3):set("Pad", {plot = plot, name = name, cost = "" .. cost})
    if profile.drills > 0 then
        place("drill" .. plot, "drill", x + shared.DRILL_X, z + shared.DRILL_OUT * out, 1.8, 3.6)
    else
        remove("drill" .. plot)
    end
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
    local saved = place("board", "board", 0, -6, 0.9, 1.6):get("Board")
    if not saved then return end
    for i = 1, BOARD_SIZE do
        local name, score = saved["name" .. i], tonumber(saved["score" .. i] or "")
        if name and score then top[#top + 1] = {name = name, score = score} end
    end
    publish()
end)

-- ---- Saving -----------------------------------------------------------------
local KEYS = {"coins", "stock", "stage", "total", "seen", "depth", "day", "streak"}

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
    profile.plot = old and old.plot
    if not profile.plot then
        for plot = 1, shared.PLOTS do
            if not owners[plot] and not profile.plot then profile.plot = plot end
        end
    end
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
hook.Add("Join", "Quarry.arrive", function(player)
    arrive(player, false)
    player:spawnItem("pickaxe", true)
end)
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
    if profile.coins < cost then
        outbox[player.id] = name .. " costs " .. cost .. " coins."
        return
    end
    profile.coins = profile.coins - cost
    profile.stage = profile.stage + 1
    profile.bought = profile.bought + 1
    if nxt.deeper then -- start again one level down, where everything pays more
        profile.depth = profile.depth + 1
        profile.stage = 0
        profile.coins = 0
        profile.stock = 0
        profile.deeper = (profile.deeper or 0) + 1
    end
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
end)

local function short(n)
    n = math.floor(n)
    if n >= 1000000 then return math.floor(n / 100000) / 10 .. "M" end
    if n >= 10000 then return math.floor(n / 100) / 10 .. "k" end
    return "" .. n
end

-- Clients print numbers with a decimal point, so everything shown is sent as text.
local function viewOf(profile)
    local at = centre(profile.plot)
    local x, z, out = at.x, at.z, at.out
    local nxt = nextStage(profile)
    local name, cost = nxt.name, nxt.cost
    local data = {
        plot = profile.plot, px = x, pz = z, out = out,
        coins = short(profile.coins), stock = "" .. profile.stock, smelter = profile.smelter,
        rate = "+" .. short(profile.rate) .. " /s", swing = "+" .. short(profile.hit or 0),
        stage = profile.stage, level = "" .. profile.depth + 1, chain = "x" .. profile.combo, deeper = profile.deeper or 0, helped = profile.helped or 0,
        combo = now - profile.last <= rules.combo_gap * HZ and profile.combo or 0,
        seam = math.max(0, ((profile.seamUntil or 0) - now) / HZ),
        streak = "Day " .. profile.streak, daily = now < (profile.awayUntil or 0) and profile.daily or nil,
        next = name, cost = short(cost), ready = profile.coins >= cost,
        progress = math.min(1, profile.coins / cost),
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
        if profile and profile.plot then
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
