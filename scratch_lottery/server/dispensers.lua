--[[
    Dispensers: buying tickets, and owner management (restock, pricing, withdrawing).

    Money flow:
      owner restocks  -> pays WHOLESALE to the server          (money leaves the economy)
      customer buys   -> pays the owner's retail price         (goes to the dispenser balance)
      owner withdraws -> takes the balance
      prizes          -> paid by the server                    (money enters the economy)
    Because average prizes are always below wholesale (enforced at startup), nobody can
    profit by buying their own stock and scratching it.
]]

local L = Config.Locale
local D = Config.Dispenser
local Dispensers = {}   -- [id] = row (in-memory copy of lottery_dispensers, without balance)

Lottery.Dispensers = Dispensers

local function publicList()
    local list = {}
    for _, d in pairs(Dispensers) do
        list[#list + 1] = { id = d.id, label = d.label, model = d.model, x = d.x, y = d.y, z = d.z, heading = d.heading }
    end
    return list
end

function Lottery.syncDispensers(target)
    TriggerClientEvent('scratch_lottery:sync', target or -1, publicList())
end

function Lottery.loadDispensers()
    local rows = MySQL.query.await('SELECT id, label, model, x, y, z, heading, owner_type, owner, owner_name, owner_grade FROM lottery_dispensers')
    for k in pairs(Dispensers) do Dispensers[k] = nil end
    for _, r in ipairs(rows or {}) do Dispensers[r.id] = r end
    Lottery.syncDispensers()
end

local function near(src, d)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local c = GetEntityCoords(ped)
    return #(c - vector3(d.x, d.y, d.z)) <= (D.InteractDistance + 4.0)
end

local function canManage(src, d)
    if d.owner_type == 'player' then
        return d.owner ~= nil and Bridge.GetIdentifier(src) == d.owner
    elseif d.owner_type == 'job' then
        local job, grade = Bridge.GetJob(src)
        return job ~= nil and job == d.owner and grade >= (d.owner_grade or 0)
    end
    return false
end

local function priceLimits(def)
    local min = math.max(1, math.ceil(def.wholesale * D.MinPriceMultiplier))
    local max = math.max(min, math.floor(def.wholesale * D.MaxPriceMultiplier))
    return min, max
end

--- Fetches dispenser + ticket and runs the checks every handler needs.
local function resolve(src, id, item)
    id = Lottery.int(id, 1, 2147483647)
    local d = id and Dispensers[id]
    if not d then return nil, nil, L.invalid end
    if not near(src, d) then return nil, nil, L.too_far end
    if item == nil then return d end
    local def = type(item) == 'string' and Lottery.Tickets[item] or nil
    if not def then return nil, nil, L.unavailable end
    return d, def
end

-- What the client is shown when it opens a dispenser ------------------------
local function snapshot(src, d)
    local manage = canManage(src, d)
    local owned = d.owner_type ~= 'none'
    local stock = {}
    if owned then
        local rows = MySQL.query.await('SELECT item, stock, price FROM lottery_stock WHERE dispenser_id = ?', { d.id })
        for _, r in ipairs(rows or {}) do stock[r.item] = r end
    end

    local items = {}
    for _, item in ipairs(Lottery.Order) do
        local def = Lottery.Tickets[item]
        local row = stock[item]
        local min, max = priceLimits(def)
        local entry = {
            item = item,
            enabled = def.enabled,
            price = owned and (row and row.price or def.price) or def.price,
            stock = owned and (row and row.stock or 0) or -1,   -- -1 = unlimited (server-run)
        }
        if manage then
            entry.wholesale, entry.minPrice, entry.maxPrice = def.wholesale, min, max
        end
        items[#items + 1] = entry
    end

    local data = {
        id = d.id, label = d.label, owned = owned, canManage = manage, items = items,
        maxPerPurchase = D.MaxPerPurchase, maxStock = D.MaxStockPerTicket, maxRestock = D.MaxRestockPerOrder,
        open = Lottery.isOpen(),
    }
    if manage then
        data.balance = MySQL.scalar.await('SELECT balance FROM lottery_dispensers WHERE id = ?', { d.id }) or 0
    end
    return data
end

Lottery.on('getDispensers', function(src)
    Lottery.settlePending(src)
    return { ok = true, list = publicList() }
end)

Lottery.on('open', function(src, id)
    local d, _, err = resolve(src, id)
    if not d then return { ok = false, msg = err } end
    Lottery.settlePending(src)
    return { ok = true, data = snapshot(src, d) }
end)

-- Customer: buy -------------------------------------------------------------
Lottery.on('buy', function(src, id, item, qty)
    local d, def, err = resolve(src, id, item)
    if not d then return { ok = false, msg = err } end
    qty = Lottery.int(qty, 1, D.MaxPerPurchase)
    if not qty then return { ok = false, msg = L.invalid } end
    if not Lottery.isOpen() then return { ok = false, msg = L.closed } end
    if not def.enabled then return { ok = false, msg = L.unavailable } end

    local owned = d.owner_type ~= 'none'
    local price = def.price
    if owned then
        local row = MySQL.single.await('SELECT stock, price FROM lottery_stock WHERE dispenser_id = ? AND item = ?', { d.id, item })
        if not row or row.stock < qty then return { ok = false, msg = L.out_of_stock } end
        price = math.tointeger(row.price)
    end
    if not price or price < 1 then return { ok = false, msg = L.unavailable } end

    local total = price * qty
    if Bridge.GetMoney(src, Config.BuyAccount) < total then return { ok = false, msg = L.no_money } end
    if not Bridge.CanCarry(src, item, qty) then return { ok = false, msg = L.no_space } end

    -- 1. reserve stock (atomic; also fails if the owner changed the price a moment ago)
    if owned then
        local reserved = MySQL.update.await(
            'UPDATE lottery_stock SET stock = stock - ? WHERE dispenser_id = ? AND item = ? AND stock >= ? AND price = ?',
            { qty, d.id, item, qty, price })
        if reserved ~= 1 then return { ok = false, msg = L.out_of_stock } end
    end

    -- 2. take the money
    if not Bridge.RemoveMoney(src, Config.BuyAccount, total, 'lottery-ticket') then
        if owned then
            MySQL.update.await('UPDATE lottery_stock SET stock = stock + ? WHERE dispenser_id = ? AND item = ?', { qty, d.id, item })
        end
        return { ok = false, msg = L.no_money }
    end

    -- 3. hand over the tickets
    local given = 0
    for _ = 1, qty do
        if Lottery.giveTicket(src, item, d.id) then given = given + 1 end
    end

    -- 4. undo whatever could not be delivered
    local failed = qty - given
    if failed > 0 then
        Bridge.AddMoney(src, Config.BuyAccount, price * failed, 'lottery-refund')
        if owned then
            MySQL.update.await('UPDATE lottery_stock SET stock = stock + ? WHERE dispenser_id = ? AND item = ?', { failed, d.id, item })
        end
        Bridge.Notify(src, L.partial_refund:format(failed), 'error')
    end

    -- 5. credit the owner
    if owned and given > 0 then
        MySQL.update.await('UPDATE lottery_dispensers SET balance = balance + ? WHERE id = ?', { price * given, d.id })
    end

    if given > 0 then
        Lottery.log(src, 'buy', { dispenser = d.id, item = item, qty = given, price = price })
        Bridge.Notify(src, L.bought:format(given, def.label, Lottery.money(price * given)), 'success')
    end
    return { ok = given > 0, data = snapshot(src, d) }
end)

-- Owner: restock ------------------------------------------------------------
Lottery.on('restock', function(src, id, item, qty)
    local d, def, err = resolve(src, id, item)
    if not d then return { ok = false, msg = err } end
    if not canManage(src, d) then return { ok = false, msg = L.not_owner } end
    qty = Lottery.int(qty, 1, D.MaxRestockPerOrder)
    if not qty then return { ok = false, msg = L.invalid } end
    if not def.enabled then return { ok = false, msg = L.unavailable } end

    local cost = def.wholesale * qty
    if Bridge.GetMoney(src, Config.OwnerAccount) < cost then return { ok = false, msg = L.no_money } end

    MySQL.insert.await('INSERT IGNORE INTO lottery_stock (dispenser_id, item, stock, price) VALUES (?, ?, 0, ?)',
        { d.id, item, def.price })

    if not Bridge.RemoveMoney(src, Config.OwnerAccount, cost, 'lottery-restock') then
        return { ok = false, msg = L.no_money }
    end

    local added = MySQL.update.await(
        'UPDATE lottery_stock SET stock = stock + ? WHERE dispenser_id = ? AND item = ? AND stock + ? <= ?',
        { qty, d.id, item, qty, D.MaxStockPerTicket })
    if added ~= 1 then
        Bridge.AddMoney(src, Config.OwnerAccount, cost, 'lottery-restock-refund')
        return { ok = false, msg = L.stock_full }
    end

    Lottery.log(src, 'restock', { dispenser = d.id, item = item, qty = qty, cost = cost })
    Bridge.Notify(src, L.restocked:format(qty, def.label, Lottery.money(cost)), 'success')
    return { ok = true, data = snapshot(src, d) }
end)

-- Owner: set retail price ---------------------------------------------------
Lottery.on('setPrice', function(src, id, item, price)
    local d, def, err = resolve(src, id, item)
    if not d then return { ok = false, msg = err } end
    if not canManage(src, d) then return { ok = false, msg = L.not_owner } end

    local min, max = priceLimits(def)
    price = Lottery.int(price, min, max)
    if not price then
        return { ok = false, msg = L.price_range:format(Lottery.money(min), Lottery.money(max)) }
    end

    MySQL.insert.await(
        'INSERT INTO lottery_stock (dispenser_id, item, stock, price) VALUES (?, ?, 0, ?) ON DUPLICATE KEY UPDATE price = VALUES(price)',
        { d.id, item, price })
    Lottery.log(src, 'set_price', { dispenser = d.id, item = item, price = price })
    return { ok = true, msg = L.price_set, data = snapshot(src, d) }
end)

-- Owner: withdraw earnings --------------------------------------------------
Lottery.on('withdraw', function(src, id, amount)
    local d, _, err = resolve(src, id)
    if not d then return { ok = false, msg = err } end
    if not canManage(src, d) then return { ok = false, msg = L.not_owner } end
    amount = Lottery.int(amount, 1, 2000000000)
    if not amount then return { ok = false, msg = L.invalid } end

    local taken = MySQL.update.await(
        'UPDATE lottery_dispensers SET balance = balance - ? WHERE id = ? AND balance >= ?', { amount, d.id, amount })
    if taken ~= 1 then return { ok = false, msg = L.no_balance } end

    if not Bridge.AddMoney(src, Config.OwnerAccount, amount, 'lottery-earnings') then
        MySQL.update.await('UPDATE lottery_dispensers SET balance = balance + ? WHERE id = ?', { amount, d.id })
        return { ok = false, msg = L.error }
    end

    Lottery.log(src, 'withdraw', { dispenser = d.id, amount = amount })
    Bridge.Notify(src, L.withdrawn:format(Lottery.money(amount)), 'success')
    return { ok = true, data = snapshot(src, d) }
end)
