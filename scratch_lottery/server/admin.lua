--[[
    Admin: place / remove dispensers, assign owners, give tickets, reset the breaker.
    Every handler re-checks permission on the server. Every action is logged.
]]

local L = Config.Locale
local Dispensers = Lottery.Dispensers

local function cleanText(s, maxLen)
    if type(s) ~= 'string' then return nil end
    s = s:gsub('[%c<>]', ''):gsub('^%s+', ''):gsub('%s+$', '')
    if #s == 0 or #s > maxLen then return nil end
    return s
end

local function validModel(model)
    if type(model) ~= 'string' then return false end
    for _, m in ipairs(Config.Dispenser.Models) do
        if m.model == model then return true end
    end
    return false
end

local function adminList()
    local rows = MySQL.query.await([[
        SELECT d.id, d.label, d.model, d.x, d.y, d.z, d.owner_type, d.owner, d.owner_name, d.owner_grade, d.balance,
               COALESCE((SELECT SUM(s.stock) FROM lottery_stock s WHERE s.dispenser_id = d.id), 0) AS stock
        FROM lottery_dispensers d ORDER BY d.id]])
    local stats = MySQL.single.await([[
        SELECT COUNT(*) AS sold,
               COALESCE(SUM(status = 'paid'), 0) AS scratched,
               COALESCE(SUM(CASE WHEN status = 'paid' THEN prize ELSE 0 END), 0) AS paid
        FROM lottery_tickets WHERE status <> 'void']])
    return {
        ok = true,
        list = rows or {},
        stats = stats or {},
        models = Config.Dispenser.Models,
        breakerOpen = Lottery.isOpen(),
    }
end

local function guard(fn)
    return function(src, ...)
        if not Bridge.IsAdmin(src) then
            Lottery.log(src, 'security:admin_denied', 'non-admin called an admin request', true)
            return { ok = false, msg = L.no_permission }
        end
        return fn(src, ...)
    end
end

Lottery.on('adminList', guard(function()
    return adminList()
end))

Lottery.on('adminCreate', guard(function(src, label, model, x, y, z, heading)
    label = cleanText(label, 60)
    if not label or not validModel(model) then return { ok = false, msg = L.invalid } end
    if type(x) ~= 'number' or type(y) ~= 'number' or type(z) ~= 'number' or type(heading) ~= 'number' then
        return { ok = false, msg = L.invalid }
    end
    if x ~= x or y ~= y or z ~= z or heading ~= heading then return { ok = false, msg = L.invalid } end

    -- must be placed where the admin actually is
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or #(GetEntityCoords(ped) - vector3(x, y, z)) > 15.0 then
        return { ok = false, msg = L.too_far }
    end

    local id = MySQL.insert.await(
        'INSERT INTO lottery_dispensers (label, model, x, y, z, heading) VALUES (?, ?, ?, ?, ?, ?)',
        { label, model, x, y, z, heading % 360.0 })
    Lottery.log(src, 'admin:create_dispenser', { id = id, label = label, x = x, y = y, z = z }, true)
    Lottery.loadDispensers()
    return adminList()
end))

Lottery.on('adminSetOwner', guard(function(src, id, ownerType, target, grade)
    id = Lottery.int(id, 1, 2147483647)
    local d = id and Dispensers[id]
    if not d then return { ok = false, msg = L.invalid } end

    local owner, ownerName, ownerGrade = nil, nil, 0
    if ownerType == 'player' then
        local targetSrc = Lottery.int(tonumber(target), 1, 65535)
        local ident = targetSrc and Bridge.GetIdentifier(targetSrc)
        if not ident then return { ok = false, msg = L.player_offline } end
        owner, ownerName = ident, Bridge.GetName(targetSrc)
    elseif ownerType == 'job' then
        owner = cleanText(target, 50)
        if not owner or not owner:match('^[%w_%-]+$') then return { ok = false, msg = L.invalid } end
        ownerGrade = Lottery.int(tonumber(grade) or 0, 0, 100)
        if not ownerGrade then return { ok = false, msg = L.invalid } end
        ownerName = ('job: %s (grade %d+)'):format(owner, ownerGrade)
    elseif ownerType ~= 'none' then
        return { ok = false, msg = L.invalid }
    end

    MySQL.update.await(
        'UPDATE lottery_dispensers SET owner_type = ?, owner = ?, owner_name = ?, owner_grade = ? WHERE id = ?',
        { ownerType, owner, ownerName, ownerGrade, id })
    Lottery.log(src, 'admin:set_owner', { id = id, type = ownerType, owner = owner, grade = ownerGrade }, true)
    Lottery.loadDispensers()
    return adminList()
end))

Lottery.on('adminDelete', guard(function(src, id)
    id = Lottery.int(id, 1, 2147483647)
    local d = id and Dispensers[id]
    if not d then return { ok = false, msg = L.invalid } end

    local balance = MySQL.scalar.await('SELECT balance FROM lottery_dispensers WHERE id = ?', { id })
    MySQL.update.await('DELETE FROM lottery_stock WHERE dispenser_id = ?', { id })
    MySQL.update.await('DELETE FROM lottery_dispensers WHERE id = ?', { id })
    Lottery.log(src, 'admin:delete_dispenser', { id = id, label = d.label, owner = d.owner, balance_lost = balance }, true)
    Lottery.loadDispensers()
    return adminList()
end))

Lottery.on('adminResetBreaker', guard(function(src)
    Lottery.resetBreaker()
    Lottery.log(src, 'admin:reset_breaker', '', true)
    return adminList()
end))

-- /lotterygive [player id] [ticket item] [amount] ---------------------------
RegisterCommand(Config.GiveCommand, function(src, args)
    if src ~= 0 and not Bridge.IsAdmin(src) then
        return Bridge.Notify(src, L.no_permission, 'error')
    end
    local function out(msg)
        if src == 0 then Lottery.say(3, msg) else Bridge.Notify(src, msg, 'inform') end
    end
    if not Lottery.Ready then return out(L.error) end

    local target = Lottery.int(tonumber(args[1]), 1, 65535)
    local item = args[2]
    local count = Lottery.int(tonumber(args[3] or 1), 1, 20)
    if not target or not count or not Lottery.Tickets[item or ''] then
        return out(('Usage: /%s [player id] [ticket item] [amount 1-20]'):format(Config.GiveCommand))
    end
    if not Bridge.GetPlayer(target) then return out(L.player_offline) end

    CreateThread(function()
        local given = 0
        for _ = 1, count do
            if Lottery.giveTicket(target, item, nil) then given = given + 1 end
        end
        Lottery.log(src, 'admin:give_ticket', { target = Bridge.GetIdentifier(target), item = item, count = given }, true)
        out(('Gave %d x %s.'):format(given, item))
    end)
end, false)
