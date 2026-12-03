--[[
    Core: config validation, database, logging, rate limits, locks, request router.

    SECURITY MODEL (read before editing anything in server/):
      * The client never tells the server an amount of money, a prize, or a serial.
      * Every ticket is a database row created by the server when it is sold.
        Its prize is rolled at that moment and never changes.
      * A ticket pays out by an atomic "UPDATE ... WHERE status = 'sold'" - a row can
        only leave that state once, so a duplicated item pays once, ever.
      * Ticket items without a known serial (spawned, given by another script) are destroyed.
      * All stock / balance changes are single atomic SQL statements with guards.
]]

Lottery = {
    Tickets = {},   -- [item] = ticket definition (validated)
    Order = {},     -- item names in config order
    Ready = false,
}

local L = Config.Locale

-- Helpers ------------------------------------------------------------------

--- Returns n as an integer if it is a whole number inside [min, max], else nil.
function Lottery.int(n, min, max)
    if type(n) ~= 'number' or n ~= n then return nil end
    if n < min or n > max then return nil end
    if n ~= math.floor(n) then return nil end
    return math.tointeger(n)
end

function Lottery.money(n)
    local s = tostring(math.tointeger(n) or n)
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    if out:sub(1, 1) == ',' then out = out:sub(2) end
    return Config.Currency .. out
end

local function say(level, msg)
    print(('^%s[scratch_lottery] %s^7'):format(level, msg))
end
Lottery.say = say

-- Logging ------------------------------------------------------------------
function Lottery.log(src, action, details, alert)
    local ident = 'system'
    if src and src > 0 then
        ident = Bridge.GetIdentifier(src) or GetPlayerIdentifierByType(src, 'license') or ('src:' .. src)
    end
    local text = type(details) == 'table' and json.encode(details) or tostring(details or '')
    MySQL.insert('INSERT INTO lottery_log (identifier, action, details) VALUES (?, ?, ?)', { ident, action, text })
    if alert then
        say(3, ('%s | %s | %s'):format(action, ident, text))
        local hook = Config.Safety.Webhook
        if hook and hook ~= '' then
            PerformHttpRequest(hook, function() end, 'POST', json.encode({
                username = 'Scratch Lottery',
                embeds = { {
                    title = action,
                    description = ('**Player:** %s (%s)\n```%s```'):format(
                        src and src > 0 and (GetPlayerName(src) or '?') or 'system', ident, text:sub(1, 1500)),
                    color = 16753920,
                } },
            }), { ['Content-Type'] = 'application/json' })
        end
    end
end

-- Per-player lock: one money/stock operation at a time ---------------------
local busy = {}

--- Runs fn exclusively for this player. Returns false if they already have an operation running.
function Lottery.lock(src, fn)
    if busy[src] then return false end
    busy[src] = true
    local ok, a, b = pcall(fn)
    busy[src] = nil
    if not ok then
        say(1, ('error in locked operation: %s'):format(a))
        return true, { ok = false, msg = L.error }
    end
    return true, a, b
end

AddEventHandler('playerDropped', function()
    busy[source] = nil
end)

-- Rate limiting ------------------------------------------------------------
local stamps = {}

--- true if `key` has not fired for this player within `ms`.
function Lottery.cooldown(src, key, ms)
    local now = GetGameTimer()
    local id = src .. ':' .. key
    if stamps[id] and now - stamps[id] < ms then return false end
    stamps[id] = now
    return true
end

local reqCount = {}
local function flood(src)
    local now = GetGameTimer()
    local r = reqCount[src]
    if not r or now - r.t > 1000 then
        reqCount[src] = { t = now, n = 1 }
        return false
    end
    r.n = r.n + 1
    if r.n == 30 then
        Lottery.log(src, 'security:request_flood', 'more than 30 requests in one second', true)
    end
    return r.n > 8
end

-- Circuit breaker ----------------------------------------------------------
local payouts, tripped = {}, false

function Lottery.isOpen()
    return not tripped
end

function Lottery.resetBreaker()
    tripped = false
    payouts = {}
end

function Lottery.recordPayout(amount)
    local cfg = Config.Safety.Breaker
    if not cfg or not cfg.enabled then return end
    local now = os.time()
    payouts[#payouts + 1] = { t = now, a = amount }
    local cutoff, sum, keep = now - cfg.WindowMinutes * 60, 0, {}
    for _, p in ipairs(payouts) do
        if p.t >= cutoff then
            keep[#keep + 1] = p
            sum = sum + p.a
        end
    end
    payouts = keep
    if sum > cfg.MaxPayout and not tripped then
        tripped = true
        Lottery.log(0, 'security:breaker_tripped',
            ('%s paid out in %d minutes (limit %s). Sales and scratching are paused.')
            :format(Lottery.money(sum), cfg.WindowMinutes, Lottery.money(cfg.MaxPayout)), true)
    end
end

-- Request router (client -> server with a reply) ---------------------------
local handlers = {}

function Lottery.on(name, fn)
    handlers[name] = fn
end

RegisterNetEvent('scratch_lottery:req', function(reqId, name, ...)
    local src = source
    if type(reqId) ~= 'number' or type(name) ~= 'string' then return end
    local handler = handlers[name]
    if not handler then return end

    local function reply(res)
        TriggerClientEvent('scratch_lottery:res', src, reqId, res)
    end

    if not Lottery.Ready then return reply({ ok = false, msg = L.error }) end
    if flood(src) then return reply({ ok = false, msg = L.busy }) end
    if not Bridge.GetPlayer(src) then return reply({ ok = false, msg = L.error }) end

    local args = table.pack(...)
    local ran, res = Lottery.lock(src, function()
        return handler(src, table.unpack(args, 1, args.n))
    end)
    if not ran then return reply({ ok = false, msg = L.busy }) end
    reply(res or { ok = false, msg = L.error })
end)

-- Config validation --------------------------------------------------------
local function validateTickets()
    local maxRtp = math.min(tonumber(Config.Safety.MaxRTP) or 0.9, 0.98)
    say(5, '---------------- ticket payout report ----------------')

    for i, t in ipairs(Config.Tickets) do
        local err
        local wholesale = Lottery.int(t.wholesale, 1, 100000000)
        local price = Lottery.int(t.price, 1, 100000000)

        if type(t.item) ~= 'string' or not t.item:match('^[%w_]+$') then
            err = 'item name must be letters/numbers/underscore'
        elseif Lottery.Tickets[t.item] then
            err = 'duplicate item name'
        elseif not wholesale then
            err = 'wholesale must be a whole number above 0'
        elseif not price or price < wholesale then
            err = 'price must be a whole number and not below wholesale'
        elseif t.game ~= 'match3' and t.game ~= 'numbers' then
            err = "game must be 'match3' or 'numbers'"
        elseif type(t.prizes) ~= 'table' or #t.prizes == 0 then
            err = 'no prizes defined'
        end

        local ev, total, top, seen = 0.0, 0.0, 0, {}
        if not err then
            for _, p in ipairs(t.prizes) do
                local amount = Lottery.int(p.amount, 1, 1000000000)
                if not amount then err = 'prize amounts must be whole numbers above 0' break end
                if type(p.chance) ~= 'number' or p.chance <= 0 or p.chance ~= p.chance then
                    err = 'prize chance must be a number above 0' break
                end
                if seen[amount] then err = ('prize %d is listed twice'):format(amount) break end
                seen[amount] = true
                ev = ev + amount * (p.chance / 100.0)
                total = total + p.chance
                if amount > top then top = amount end
            end
        end
        if not err and total > 100.0 then
            err = ('prize chances add up to %.3f%% (max 100)'):format(total)
        end

        local name = tostring(t.item or ('#' .. i))
        if err then
            say(1, ('%s: DISABLED - %s'):format(name, err))
        else
            local rtp = ev / wholesale
            local def = {
                item = t.item, label = tostring(t.label or t.item), game = t.game,
                wholesale = wholesale, price = price, prizes = t.prizes,
                top = top, winChance = total, rtp = rtp, enabled = rtp <= maxRtp,
            }
            Lottery.Tickets[t.item] = def
            Lottery.Order[#Lottery.Order + 1] = t.item
            if def.enabled then
                say(2, ('%-22s wholesale %-8s avg payout %-10s RTP %5.1f%%  wins %4.1f%%  top %s')
                    :format(name, Lottery.money(wholesale), ('%s%.2f'):format(Config.Currency, ev),
                        rtp * 100, total, Lottery.money(top)))
            else
                say(1, ('%s: SALES DISABLED - pays back %.1f%% of its wholesale cost (limit %.0f%%). '
                    .. 'Lower the prizes/chances or raise wholesale.'):format(name, rtp * 100, maxRtp * 100))
            end
        end
    end
    say(5, '-------------------------------------------------------')
end

-- Database -----------------------------------------------------------------
local schema = {
    [[CREATE TABLE IF NOT EXISTS lottery_tickets (
        serial VARCHAR(24) NOT NULL,
        item VARCHAR(50) NOT NULL,
        prize INT UNSIGNED NOT NULL DEFAULT 0,
        status ENUM('sold','scratching','paid','void') NOT NULL DEFAULT 'sold',
        dispenser_id INT NULL,
        buyer VARCHAR(80) NULL,
        scratcher VARCHAR(80) NULL,
        created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        scratched_at TIMESTAMP NULL DEFAULT NULL,
        paid_at TIMESTAMP NULL DEFAULT NULL,
        PRIMARY KEY (serial),
        KEY idx_pending (status, scratcher)
    )]],
    [[CREATE TABLE IF NOT EXISTS lottery_dispensers (
        id INT NOT NULL AUTO_INCREMENT,
        label VARCHAR(60) NOT NULL,
        model VARCHAR(60) NOT NULL DEFAULT '',
        x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL,
        heading FLOAT NOT NULL DEFAULT 0,
        owner_type ENUM('none','player','job') NOT NULL DEFAULT 'none',
        owner VARCHAR(80) NULL,
        owner_name VARCHAR(80) NULL,
        owner_grade INT NOT NULL DEFAULT 0,
        balance BIGINT UNSIGNED NOT NULL DEFAULT 0,
        PRIMARY KEY (id)
    )]],
    [[CREATE TABLE IF NOT EXISTS lottery_stock (
        dispenser_id INT NOT NULL,
        item VARCHAR(50) NOT NULL,
        stock INT UNSIGNED NOT NULL DEFAULT 0,
        price INT UNSIGNED NOT NULL,
        PRIMARY KEY (dispenser_id, item)
    )]],
    [[CREATE TABLE IF NOT EXISTS lottery_log (
        id BIGINT NOT NULL AUTO_INCREMENT,
        at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        identifier VARCHAR(80) NOT NULL,
        action VARCHAR(48) NOT NULL,
        details TEXT NULL,
        PRIMARY KEY (id),
        KEY idx_action (action)
    )]],
}

-- Called by server/boot.lua once every server file has loaded.
Lottery.schema = schema
Lottery.validateTickets = validateTickets
