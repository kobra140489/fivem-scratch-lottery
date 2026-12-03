--[[
    Tickets: minting, scratching, paying.

    Lifecycle of a ticket row:
        sold  ->  scratching  ->  paid
    Each arrow is ONE atomic UPDATE guarded by the previous status, so it can only
    ever happen once per serial, no matter how many copies of the item exist or how
    many times any event is fired.
]]

local L = Config.Locale
local active = {}   -- [src] = { serial = string }  ticket currently on that player's screen

-- Random -------------------------------------------------------------------
-- Server-side only. Seeded once from several unrelated sources.
math.randomseed(os.time(), (math.floor(os.clock() * 1000000) ~ GetGameTimer()) + GetHashKey(GetConvar('sv_hostname', 'x')))

local SERIAL_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
local function newSerial()
    local out = {}
    for i = 1, 16 do
        local n = math.random(1, #SERIAL_CHARS)
        out[#out + 1] = SERIAL_CHARS:sub(n, n)
        if i % 4 == 0 and i < 16 then out[#out + 1] = '-' end
    end
    return table.concat(out)
end

local function rollPrize(def)
    local r = math.random() * 100.0
    local acc = 0.0
    for _, p in ipairs(def.prizes) do
        acc = acc + p.chance
        if r < acc then return math.tointeger(p.amount) end
    end
    return 0
end

local function shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(1, i)
        t[i], t[j] = t[j], t[i]
    end
    return t
end

-- Layout (display only - the prize is already decided) ---------------------

--- Distinct decoy amounts for a ticket, never containing `prize`. At least `need` entries.
local function decoyPool(def, prize, need)
    local pool, seen = {}, { [prize] = true }
    for _, p in ipairs(def.prizes) do
        if not seen[p.amount] then
            seen[p.amount] = true
            pool[#pool + 1] = math.tointeger(p.amount)
        end
    end
    local mult = 2
    while #pool < need do
        local extra = def.price * mult
        if not seen[extra] then
            seen[extra] = true
            pool[#pool + 1] = extra
        end
        mult = mult + 1
    end
    return pool
end

local function buildMatch3(def, prize)
    local cells = {}
    local fill = 9
    if prize > 0 then
        cells = { prize, prize, prize }
        fill = 6
    end
    -- every decoy amount may appear at most twice, so there is never an accidental match
    local bag = {}
    for _, amount in ipairs(decoyPool(def, prize, 5)) do
        bag[#bag + 1] = amount
        bag[#bag + 1] = amount
    end
    shuffle(bag)
    for i = 1, fill do cells[#cells + 1] = bag[i] end
    return { cells = shuffle(cells) }
end

local function buildNumbers(def, prize)
    local nums = {}
    for i = 1, 40 do nums[i] = i end
    shuffle(nums)
    local winning = { nums[1], nums[2] }
    local pool = shuffle(decoyPool(def, prize, 6))
    local yours = {}
    for i = 1, 6 do
        yours[i] = { n = nums[2 + i], amount = pool[((i - 1) % #pool) + 1] }
    end
    if prize > 0 then
        yours[math.random(1, 6)] = { n = winning[math.random(1, 2)], amount = prize }
    end
    return { winning = winning, yours = yours }
end

local function buildLayout(def, prize)
    if def.game == 'numbers' then return buildNumbers(def, prize) end
    return buildMatch3(def, prize)
end

-- Minting ------------------------------------------------------------------

--- Creates a ticket row and puts the matching item in the player's inventory.
---@return boolean success
function Lottery.giveTicket(src, item, dispenserId)
    local def = Lottery.Tickets[item]
    if not def then return false end

    local prize = rollPrize(def)
    local buyer = Bridge.GetIdentifier(src)
    local serial

    for _ = 1, 3 do
        local candidate = newSerial()
        local ok = pcall(function()
            MySQL.insert.await(
                'INSERT INTO lottery_tickets (serial, item, prize, status, dispenser_id, buyer) VALUES (?, ?, ?, ?, ?, ?)',
                { candidate, item, prize, 'sold', dispenserId, buyer })
        end)
        if ok then serial = candidate break end
    end
    if not serial then return false end

    if not Bridge.AddTicket(src, item, serial, def.label) then
        MySQL.update.await("UPDATE lottery_tickets SET status = 'void' WHERE serial = ? AND status = 'sold'", { serial })
        return false
    end
    return true
end

-- Paying -------------------------------------------------------------------

--- Pays a ticket that is in 'scratching' state for this player. Safe to call any number of times.
---@return boolean paid, integer prize
function Lottery.settle(src, serial, late)
    local ident = Bridge.GetIdentifier(src)
    if not ident then return false, 0 end

    local changed = MySQL.update.await(
        "UPDATE lottery_tickets SET status = 'paid', paid_at = NOW() WHERE serial = ? AND status = 'scratching' AND scratcher = ?",
        { serial, ident })
    if changed ~= 1 then return false, 0 end

    local row = MySQL.single.await('SELECT item, prize FROM lottery_tickets WHERE serial = ?', { serial })
    local prize = row and math.tointeger(row.prize) or 0
    if prize <= 0 then return true, 0 end

    if not Bridge.AddMoney(src, Config.PrizeAccount, prize, 'lottery-prize') then
        -- player vanished mid-payment: put the ticket back so it is paid when they return
        MySQL.update.await("UPDATE lottery_tickets SET status = 'scratching', paid_at = NULL WHERE serial = ? AND status = 'paid'",
            { serial })
        return false, 0
    end

    Lottery.recordPayout(prize)
    Bridge.Notify(src, (late and L.late_prize or L.won):format(Lottery.money(prize)), 'success')
    Lottery.log(src, 'win', { serial = serial, item = row.item, prize = prize },
        prize >= (Config.Safety.BigWinLog or math.huge))
    return true, prize
end

--- Pays out tickets a player started scratching but never finished (crash, disconnect, restart).
function Lottery.settlePending(src)
    local ident = Bridge.GetIdentifier(src)
    if not ident then return end
    local rows = MySQL.query.await(
        "SELECT serial FROM lottery_tickets WHERE status = 'scratching' AND scratcher = ? LIMIT 50", { ident })
    for _, row in ipairs(rows or {}) do
        if not (active[src] and active[src].serial == row.serial) then
            Lottery.settle(src, row.serial, true)
        end
    end
end

-- Scratching ---------------------------------------------------------------

--- Called by the inventory when a player uses a ticket. Everything here comes from
--- server-side inventory data; the client supplies nothing.
local function useTicket(src, item, slot)
    local def = Lottery.Tickets[item]
    if not def or not Lottery.Ready then return end
    if not Bridge.GetPlayer(src) then return end

    if active[src] then return Bridge.Notify(src, L.finish_first, 'error') end
    if not Lottery.cooldown(src, 'use', Config.Safety.UseCooldownMs or 1500) then
        return Bridge.Notify(src, L.busy, 'error')
    end
    if not Lottery.isOpen() then return Bridge.Notify(src, L.closed, 'error') end

    local ran = Lottery.lock(src, function()
        local data = Bridge.GetSlot(src, slot)
        if not data or data.name ~= item then return end

        local serial = data.serial
        if type(serial) ~= 'string' or #serial ~= 19 then
            Bridge.RemoveTicket(src, item, slot)
            Bridge.Notify(src, L.counterfeit, 'error')
            Lottery.log(src, 'security:no_serial', { item = item }, true)
            return
        end

        local ident = Bridge.GetIdentifier(src)
        local claimed = MySQL.update.await(
            "UPDATE lottery_tickets SET status = 'scratching', scratcher = ?, scratched_at = NOW() WHERE serial = ? AND item = ? AND status = 'sold'",
            { ident, serial, item })

        if claimed ~= 1 then
            -- unknown serial, wrong item type, or (most likely) a duplicate of a ticket already used
            local row = MySQL.single.await('SELECT status FROM lottery_tickets WHERE serial = ?', { serial })
            Bridge.RemoveTicket(src, item, slot, serial)
            Bridge.Notify(src, row and L.spent or L.counterfeit, 'error')
            Lottery.log(src, 'security:invalid_ticket',
                { item = item, serial = serial, status = row and row.status or 'unknown' }, true)
            return
        end

        if not Bridge.RemoveTicket(src, item, slot, serial) then
            -- The serial is already spent, so a leftover item is worthless, but flag it.
            Lottery.log(src, 'security:remove_failed', { item = item, serial = serial }, true)
        end

        local row = MySQL.single.await('SELECT prize FROM lottery_tickets WHERE serial = ?', { serial })
        local prize = row and math.tointeger(row.prize) or 0

        active[src] = { serial = serial }
        TriggerClientEvent('scratch_lottery:scratch', src, {
            item = item,
            serial = serial,
            prize = prize,
            layout = buildLayout(def, prize),
        })

        SetTimeout((Config.Safety.ScratchTimeout or 90) * 1000, function()
            local a = active[src]
            if a and a.serial == serial then
                active[src] = nil
                CreateThread(function() Lottery.settle(src, serial) end)
            end
        end)
    end)

    if not ran then Bridge.Notify(src, L.busy, 'error') end
end

-- The client only says "I have finished looking at my ticket". It sends no data.
RegisterNetEvent('scratch_lottery:done', function()
    local src = source
    local a = active[src]
    if not a then return end
    active[src] = nil
    local paid, prize = Lottery.settle(src, a.serial)
    if paid and prize == 0 then
        Bridge.Notify(src, L.lost, 'inform')
    end
end)

AddEventHandler('playerDropped', function()
    -- the row stays in 'scratching' and is paid by settlePending when they come back
    active[source] = nil
end)

Bridge.OnPlayerLoaded(function(src)
    SetTimeout(5000, function()
        CreateThread(function()
            if Lottery.Ready and Bridge.GetPlayer(src) then Lottery.settlePending(src) end
        end)
    end)
end)

function Lottery.registerItems()
    Bridge.RegisterUsable(Lottery.Order, useTicket)
end
