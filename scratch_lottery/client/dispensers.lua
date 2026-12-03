--[[
    Client: dispenser props, blips and interaction (ox_target / qb-target / [E] prompt).
]]

local D = Config.Dispenser
local dispensers = {}   -- list from the server
local props = {}        -- [id] = entity
local zones = {}        -- [id] = target zone handle/name
local blips = {}        -- [id] = blip
local targetMode = 'none'

local function detectTarget()
    local mode = Config.Target
    if mode == 'auto' then
        if GetResourceState('ox_target') == 'started' then mode = 'ox_target'
        elseif GetResourceState('qb-target') == 'started' then mode = 'qb-target'
        else mode = 'none' end
    end
    targetMode = mode
end

local function removeZone(id)
    local z = zones[id]
    if not z then return end
    if targetMode == 'ox_target' then
        exports.ox_target:removeZone(z)
    elseif targetMode == 'qb-target' then
        exports['qb-target']:RemoveZone(z)
    end
    zones[id] = nil
end

local function addZone(d)
    local coords = vector3(d.x, d.y, d.z + 0.5)
    if targetMode == 'ox_target' then
        zones[d.id] = exports.ox_target:addSphereZone({
            coords = coords,
            radius = 1.0,
            options = { {
                name = 'scratch_lottery_' .. d.id,
                icon = 'fa-solid fa-ticket',
                label = Config.Locale.target_label,
                distance = D.InteractDistance + 0.5,
                onSelect = function() OpenDispenser(d.id) end,
            } },
        })
    elseif targetMode == 'qb-target' then
        local name = 'scratch_lottery_' .. d.id
        exports['qb-target']:AddCircleZone(name, coords, 1.0, { name = name, useZ = true }, {
            options = { {
                icon = 'fas fa-ticket-alt',
                label = Config.Locale.target_label,
                action = function() OpenDispenser(d.id) end,
            } },
            distance = D.InteractDistance + 0.5,
        })
        zones[d.id] = name
    end
end

local function removeProp(id)
    local ent = props[id]
    if ent and DoesEntityExist(ent) then DeleteEntity(ent) end
    props[id] = nil
end

local function spawnProp(d)
    if not d.model or d.model == '' then return end
    local hash = joaat(d.model)
    if not IsModelInCdimage(hash) then return end
    RequestModel(hash)
    local tries = 0
    while not HasModelLoaded(hash) and tries < 100 do
        Wait(50)
        tries = tries + 1
    end
    if not HasModelLoaded(hash) then return end
    -- exact position chosen in placement mode (may be on a counter, so no snapping to ground)
    local ent = CreateObject(hash, d.x, d.y, d.z, false, false, false)
    SetEntityCoordsNoOffset(ent, d.x + 0.0, d.y + 0.0, d.z + 0.0, false, false, false)
    SetEntityHeading(ent, d.heading + 0.0)
    FreezeEntityPosition(ent, true)
    SetEntityInvincible(ent, true)
    SetModelAsNoLongerNeeded(hash)
    props[d.id] = ent
end

local function clearAll()
    for id in pairs(props) do removeProp(id) end
    for id in pairs(zones) do removeZone(id) end
    for id, blip in pairs(blips) do
        RemoveBlip(blip)
        blips[id] = nil
    end
end

local function applyList(list)
    clearAll()
    dispensers = type(list) == 'table' and list or {}
    for _, d in ipairs(dispensers) do
        addZone(d)
        if D.Blip and D.Blip.enabled then
            local blip = AddBlipForCoord(d.x, d.y, d.z)
            SetBlipSprite(blip, D.Blip.sprite)
            SetBlipColour(blip, D.Blip.colour)
            SetBlipScale(blip, D.Blip.scale)
            SetBlipAsShortRange(blip, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(D.Blip.label)
            EndTextCommandSetBlipName(blip)
            blips[d.id] = blip
        end
    end
end

RegisterNetEvent('scratch_lottery:sync', function(list)
    applyList(list)
end)

-- Initial load
CreateThread(function()
    while not NetworkIsSessionStarted() do Wait(500) end
    Wait(2000)
    detectTarget()
    -- the server only answers once the character is loaded, so keep asking until it does
    while true do
        local res = Request('getDispensers')
        if res.ok then
            applyList(res.list)
            break
        end
        Wait(5000)
    end
end)

-- Prop streaming + the nearest dispenser for the [E] prompt
local nearest

CreateThread(function()
    while true do
        local pos = GetEntityCoords(PlayerPedId())
        local best, bestDist
        for _, d in ipairs(dispensers) do
            local dist = #(pos - vector3(d.x, d.y, d.z))
            if dist < D.RenderDistance then
                if not props[d.id] then spawnProp(d) end
            elseif props[d.id] then
                removeProp(d.id)
            end
            if dist < D.InteractDistance + 1.0 and (not bestDist or dist < bestDist) then
                best, bestDist = d, dist
            end
        end
        nearest = best
        Wait(750)
    end
end)

CreateThread(function()
    while true do
        if targetMode == 'none' and nearest then
            BeginTextCommandDisplayHelp('STRING')
            AddTextComponentSubstringPlayerName(Config.Locale.prompt)
            EndTextCommandDisplayHelp(0, false, false, -1)
            if IsControlJustReleased(0, 38) then
                OpenDispenser(nearest.id)
                Wait(500)
            end
            Wait(0)
        else
            Wait(400)
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clearAll() end
end)
