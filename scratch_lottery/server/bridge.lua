--[[
    Framework / inventory bridge (server).
    Supports: qbx_core, qb-core, es_extended  +  ox_inventory or the QBCore inventory.
    If you run something else, this is the only server file you need to adapt.
]]

Bridge = { framework = nil, inventory = nil }

local QBCore, ESX

local function started(res)
    local s = GetResourceState(res)
    return s == 'started' or s == 'starting'
end

-- Detect -------------------------------------------------------------------
do
    local fw = Config.Framework
    if fw == 'auto' then
        if started('qbx_core') then fw = 'qbx'
        elseif started('qb-core') then fw = 'qb'
        elseif started('es_extended') then fw = 'esx'
        else fw = nil end
    end
    Bridge.framework = fw

    if fw == 'qb' then
        QBCore = exports['qb-core']:GetCoreObject()
    elseif fw == 'esx' then
        ESX = exports['es_extended']:getSharedObject()
    end

    local inv = Config.Inventory
    if inv == 'auto' then
        if started('ox_inventory') then inv = 'ox'
        elseif fw == 'qb' then inv = 'qb'
        else inv = nil end -- Qbox and ESX only work with ox_inventory
    end
    if fw == 'qbx' and inv == 'qb' then inv = nil end
    Bridge.inventory = inv
end

function Bridge.Ready()
    if not Bridge.framework then
        return false, 'No supported framework found (qbx_core, qb-core or es_extended).'
    end
    if not Bridge.inventory then
        return false, 'No supported inventory found. ESX and Qbox require ox_inventory.'
    end
    return true
end

-- Players ------------------------------------------------------------------
function Bridge.GetPlayer(src)
    if Bridge.framework == 'qbx' then
        return exports.qbx_core:GetPlayer(src)
    elseif Bridge.framework == 'qb' then
        return QBCore.Functions.GetPlayer(src)
    elseif Bridge.framework == 'esx' then
        return ESX.GetPlayerFromId(src)
    end
end

function Bridge.GetIdentifier(src)
    local p = Bridge.GetPlayer(src)
    if not p then return nil end
    if Bridge.framework == 'esx' then return p.identifier end
    return p.PlayerData.citizenid
end

function Bridge.GetName(src)
    local p = Bridge.GetPlayer(src)
    if not p then return GetPlayerName(src) or 'unknown' end
    if Bridge.framework == 'esx' then return p.getName() end
    local c = p.PlayerData.charinfo
    return c and (('%s %s'):format(c.firstname, c.lastname)) or (GetPlayerName(src) or 'unknown')
end

---@return string|nil jobName, number grade
function Bridge.GetJob(src)
    local p = Bridge.GetPlayer(src)
    if not p then return nil, 0 end
    if Bridge.framework == 'esx' then
        return p.job and p.job.name, p.job and tonumber(p.job.grade) or 0
    end
    local job = p.PlayerData.job
    if not job then return nil, 0 end
    local grade = type(job.grade) == 'table' and job.grade.level or job.grade
    return job.name, tonumber(grade) or 0
end

function Bridge.IsAdmin(src)
    if IsPlayerAceAllowed(src, Config.AdminAce) then return true end
    if Bridge.framework == 'qb' then
        for _, g in ipairs(Config.AdminGroups) do
            if QBCore.Functions.HasPermission(src, g) then return true end
        end
    elseif Bridge.framework == 'qbx' then
        for _, g in ipairs(Config.AdminGroups) do
            if IsPlayerAceAllowed(src, g) or IsPlayerAceAllowed(src, 'group.' .. g) then return true end
        end
    elseif Bridge.framework == 'esx' then
        local p = ESX.GetPlayerFromId(src)
        local group = p and p.getGroup and p.getGroup()
        for _, g in ipairs(Config.AdminGroups) do
            if group == g then return true end
        end
    end
    return false
end

-- Money --------------------------------------------------------------------
local function esxAccount(account)
    return account == 'cash' and 'money' or account
end

function Bridge.GetMoney(src, account)
    local p = Bridge.GetPlayer(src)
    if not p then return 0 end
    if Bridge.framework == 'esx' then
        local acc = p.getAccount(esxAccount(account))
        return acc and acc.money or 0
    end
    return p.PlayerData.money[account] or 0
end

---@return boolean success
function Bridge.RemoveMoney(src, account, amount, reason)
    if math.type(amount) ~= 'integer' or amount <= 0 then return false end
    local p = Bridge.GetPlayer(src)
    if not p then return false end
    if Bridge.framework == 'esx' then
        local name = esxAccount(account)
        local acc = p.getAccount(name)
        if not acc or acc.money < amount then return false end
        -- old ESX returns nothing, new ESX returns true/false and can throw on bad input
        local ok, res = pcall(p.removeAccountMoney, name, amount, reason)
        return ok and res ~= false
    end
    -- QBCore/Qbox let some accounts go negative, so the balance is checked here first
    if (p.PlayerData.money[account] or 0) < amount then return false end
    return p.Functions.RemoveMoney(account, amount, reason) == true
end

---@return boolean success
function Bridge.AddMoney(src, account, amount, reason)
    if math.type(amount) ~= 'integer' or amount <= 0 then return false end
    local p = Bridge.GetPlayer(src)
    if not p then return false end
    if Bridge.framework == 'esx' then
        local name = esxAccount(account)
        if not p.getAccount(name) then return false end
        local ok, res = pcall(p.addAccountMoney, name, amount, reason)
        return ok and res ~= false
    end
    if p.PlayerData.money[account] == nil then return false end
    return p.Functions.AddMoney(account, amount, reason) == true
end

-- Inventory ----------------------------------------------------------------
function Bridge.CanCarry(src, item, count)
    if Bridge.inventory == 'ox' then
        return exports.ox_inventory:CanCarryItem(src, item, count) == true
    end
    local ok, res = pcall(function()
        return exports['qb-inventory']:CanAddItem(src, item, count)
    end)
    if ok and res == false then return false end
    return true
end

---@return boolean success
function Bridge.AddTicket(src, item, serial, label)
    local meta = { serial = serial, description = ('Serial %s'):format(serial) }
    if Bridge.inventory == 'ox' then
        local ok = exports.ox_inventory:AddItem(src, item, 1, meta)
        return ok == true
    end
    local p = Bridge.GetPlayer(src)
    if not p then return false end
    -- qb-inventory adds these player methods while it is running; fall back to its exports
    if p.Functions.AddItem then
        return p.Functions.AddItem(item, 1, false, meta, 'scratch_lottery') == true
    end
    return exports['qb-inventory']:AddItem(src, item, 1, false, meta, 'scratch_lottery') == true
end

--- Reads the serial of the ticket sitting in a slot (server-side inventory data only).
---@return table|nil { name = string, serial = any }
function Bridge.GetSlot(src, slot)
    if Bridge.inventory == 'ox' then
        local data = exports.ox_inventory:GetSlot(src, slot)
        if not data then return nil end
        return { name = data.name, serial = data.metadata and data.metadata.serial }
    end
    local p = Bridge.GetPlayer(src)
    if not p then return nil end
    local data
    if p.Functions.GetItemBySlot then
        data = p.Functions.GetItemBySlot(slot)
    else
        data = exports['qb-inventory']:GetItemBySlot(src, slot)
    end
    if not data then return nil end
    return { name = data.name, serial = type(data.info) == 'table' and data.info.serial or nil }
end

---@return boolean success
function Bridge.RemoveTicket(src, item, slot, serial)
    if Bridge.inventory == 'ox' then
        if serial then
            -- Match on the serial (strict = false -> partial metadata match). ox_inventory removes
            -- from `slot` if that slot matches, otherwise from wherever this exact ticket was moved
            -- to. It can never take a different, unspent ticket of the same type.
            return exports.ox_inventory:RemoveItem(src, item, 1, { serial = serial }, slot, false, false) == true
        end
        -- no serial (counterfeit): only remove it if that slot still holds a serial-less ticket
        local data = exports.ox_inventory:GetSlot(src, slot)
        if not data or data.name ~= item or (data.metadata and data.metadata.serial) then return false end
        return exports.ox_inventory:RemoveItem(src, item, 1, nil, slot) == true
    end
    local p = Bridge.GetPlayer(src)
    if not p then return false end
    -- make sure the slot still holds the ticket we mean before removing from it
    local data = Bridge.GetSlot(src, slot)
    if not data or data.name ~= item or data.serial ~= serial then return false end
    if p.Functions.RemoveItem then
        return p.Functions.RemoveItem(item, 1, slot, 'scratch_lottery') == true
    end
    return exports['qb-inventory']:RemoveItem(src, item, 1, slot, 'scratch_lottery') == true
end

--- Registers what happens when a ticket item is used.
--- handler(src, itemName, slot) - note that NO data from the client is involved.
function Bridge.RegisterUsable(items, handler)
    if Bridge.inventory == 'ox' then
        -- ox_inventory item definition must contain:
        --   server = { export = 'scratch_lottery.useTicket' }
        exports('useTicket', function(event, item, inventory, slot)
            if event == 'usingItem' then
                local src, name = inventory.id, item.name
                CreateThread(function() handler(src, name, slot) end)
                return false -- we remove the item ourselves once the serial is claimed
            end
        end)
        return
    end

    local function onUse(src, item)
        if type(item) ~= 'table' then return end
        handler(src, item.name, item.slot)
    end
    for _, name in ipairs(items) do
        if Bridge.framework == 'qbx' then
            exports.qbx_core:CreateUseableItem(name, onUse)
        else
            QBCore.Functions.CreateUseableItem(name, onUse)
        end
    end
end

-- Player loaded hook -------------------------------------------------------
function Bridge.OnPlayerLoaded(cb)
    if Bridge.framework == 'esx' then
        AddEventHandler('esx:playerLoaded', function(playerId) cb(playerId) end)
    else
        -- server-side event in both qb-core and qbx_core; the argument is the Player object
        AddEventHandler('QBCore:Server:PlayerLoaded', function(player)
            local src = type(player) == 'table' and player.PlayerData and tonumber(player.PlayerData.source)
            if src and src > 0 then cb(src) end
        end)
    end
end

function Bridge.Notify(src, msg, kind)
    TriggerClientEvent('scratch_lottery:notify', src, msg, kind or 'inform')
end
