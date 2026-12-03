--[[
    Client: UI plumbing only. Nothing here decides prices, stock or prizes -
    it shows what the server sends and asks the server to do things.
]]

local pending, nextId = {}, 0
local uiOpen, scratching = false, false

--- Ask the server something and wait for the reply.
function Request(name, ...)
    nextId = nextId + 1
    local id = nextId
    local p = promise.new()
    pending[id] = p
    TriggerServerEvent('scratch_lottery:req', id, name, ...)
    SetTimeout(15000, function()
        if pending[id] then
            pending[id] = nil
            p:resolve({ ok = false, msg = Config.Locale.error })
        end
    end)
    return Citizen.Await(p)
end

RegisterNetEvent('scratch_lottery:res', function(id, res)
    local p = pending[id]
    if p then
        pending[id] = nil
        p:resolve(type(res) == 'table' and res or { ok = false })
    end
end)

-- Notifications ------------------------------------------------------------
function Notify(msg, kind)
    if not msg or msg == '' then return end
    if GetResourceState('ox_lib') == 'started' then
        exports.ox_lib:notify({ title = 'Lottery', description = msg, type = kind or 'inform' })
    elseif GetResourceState('qb-core') == 'started' then
        TriggerEvent('QBCore:Notify', msg, kind == 'inform' and 'primary' or kind)
    elseif GetResourceState('es_extended') == 'started' then
        TriggerEvent('esx:showNotification', msg)
    else
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName(msg)
        EndTextCommandThefeedPostTicker(false, true)
    end
end

RegisterNetEvent('scratch_lottery:notify', function(msg, kind)
    Notify(msg, kind)
end)

-- Ticket info for the UI (display only) ------------------------------------
local function ticketDefs()
    local defs = {}
    for _, t in ipairs(Config.Tickets) do
        local top, chance = 0, 0.0
        for _, p in ipairs(t.prizes or {}) do
            if p.amount > top then top = p.amount end
            chance = chance + p.chance
        end
        defs[#defs + 1] = {
            item = t.item, label = t.label, description = t.description, image = t.image,
            theme = t.theme or {}, game = t.game, top = top, winChance = chance,
        }
    end
    return defs
end

local function openUi(action, data)
    uiOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = action, data = data, tickets = ticketDefs(), currency = Config.Currency })
end

local function closeUi()
    if scratching then
        scratching = false
        TriggerServerEvent('scratch_lottery:done')
    end
    uiOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

-- Scratching ---------------------------------------------------------------
RegisterNetEvent('scratch_lottery:scratch', function(data)
    if type(data) ~= 'table' then return end
    scratching = true
    openUi('scratch', data)
end)

-- The ticket is fully revealed: tell the server we are done looking at it.
RegisterNUICallback('revealed', function(_, cb)
    if scratching then
        scratching = false
        TriggerServerEvent('scratch_lottery:done')
    end
    cb({ ok = true })
end)

RegisterNUICallback('close', function(_, cb)
    closeUi()
    cb({ ok = true })
end)

-- Dispenser ----------------------------------------------------------------
function OpenDispenser(id)
    if uiOpen then return end
    -- own thread: target scripts may call this from a context that cannot wait for a reply
    CreateThread(function()
        local res = Request('open', id)
        if not res.ok then return Notify(res.msg, 'error') end
        if not uiOpen then openUi('shop', res.data) end
    end)
end

local function relay(name, build)
    RegisterNUICallback(name, function(body, cb)
        local res = Request(name, build(body or {}))
        if res.msg then Notify(res.msg, res.ok and 'success' or 'error') end
        cb(res)
    end)
end

relay('buy', function(b) return b.id, b.item, b.qty end)
relay('restock', function(b) return b.id, b.item, b.qty end)
relay('setPrice', function(b) return b.id, b.item, b.price end)
relay('withdraw', function(b) return b.id, b.amount end)

-- Admin --------------------------------------------------------------------
RegisterCommand(Config.AdminCommand, function()
    if uiOpen then return end
    CreateThread(function()
        local res = Request('adminList')
        if not res.ok then return Notify(res.msg, 'error') end
        if not uiOpen then openUi('admin', res) end
    end)
end, false)

relay('adminList', function() end)
relay('adminSetOwner', function(b) return b.id, b.ownerType, b.target, b.grade end)
relay('adminDelete', function(b) return b.id end)
relay('adminResetBreaker', function() end)

-- Closes the panel and starts ghost placement (see client/placement.lua).
RegisterNUICallback('adminPlace', function(body, cb)
    cb({ ok = true })
    local label, model = body.label, body.model
    if type(label) ~= 'string' or type(model) ~= 'string' then return end
    closeUi()
    StartDispenserPlacement(model, function(x, y, z, heading)
        if not x then return end
        local res = Request('adminCreate', label, model, x, y, z, heading)
        Notify(res.ok and Config.Locale.admin_done or (res.msg or Config.Locale.error), res.ok and 'success' or 'error')
    end)
end)

RegisterNUICallback('adminWaypoint', function(body, cb)
    if type(body.x) == 'number' and type(body.y) == 'number' then
        SetNewWaypoint(body.x, body.y)
    end
    cb({ ok = true })
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and uiOpen then
        SetNuiFocus(false, false)
    end
end)
