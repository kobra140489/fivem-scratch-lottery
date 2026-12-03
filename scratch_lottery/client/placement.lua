--[[
    Admin placement mode: a see-through "ghost" of the dispenser follows where you look.
    Rotate it, nudge it up/down, confirm or cancel. The server re-checks admin rights
    and distance when the position is submitted.
]]

local placing = false

local KEY = {
    confirm = 191,      -- Enter
    confirmAlt = 38,    -- E
    cancel = 177,       -- Backspace / right mouse / Esc
    rotLeft = 174,      -- Arrow left
    rotRight = 175,     -- Arrow right
    up = 172,           -- Arrow up
    down = 173,         -- Arrow down
    scrollUp = 241,
    scrollDown = 242,
    fine = 21,          -- Left Shift = fine steps
}

local function lookPoint(maxDist)
    local cam = GetGameplayCamCoord()
    local rot = GetGameplayCamRot(2)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local dir = vector3(-math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx))
    local to = cam + dir * (maxDist + 6.0)
    -- 1 = world, 16 = objects (so it lands on shop counters and shelves)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(cam.x, cam.y, cam.z, to.x, to.y, to.z, 17, PlayerPedId(), 4)
    local _, hit, coords = GetShapeTestResult(handle)
    if hit == 1 then return coords, true end
    return nil, false
end

local function helpText()
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(
        '~INPUT_FRONTEND_RDOWN~ Place   ~INPUT_FRONTEND_RRIGHT~ Cancel~n~'
        .. '~INPUT_CELLPHONE_LEFT~ ~INPUT_CELLPHONE_RIGHT~ or scroll: Rotate~n~'
        .. '~INPUT_CELLPHONE_UP~ ~INPUT_CELLPHONE_DOWN~ Raise / lower   ~INPUT_SPRINT~ Fine')
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function loadModel(model)
    if not model or model == '' then return nil end
    local hash = joaat(model)
    if not IsModelInCdimage(hash) or not IsModelValid(hash) then return nil end
    RequestModel(hash)
    local tries = 0
    while not HasModelLoaded(hash) and tries < 100 do
        Wait(50)
        tries = tries + 1
    end
    return HasModelLoaded(hash) and hash or nil
end

--- Starts placement. Calls done(x, y, z, heading) on confirm, done(nil) on cancel.
function StartDispenserPlacement(model, done)
    if placing then return end
    placing = true

    CreateThread(function()
        local ped = PlayerPedId()
        local hash = loadModel(model)
        if model ~= '' and not hash then
            Notify(('Model "%s" does not exist in this game build.'):format(model), 'error')
            placing = false
            return done(nil)
        end

        local ghost
        if hash then
            local p = GetEntityCoords(ped)
            ghost = CreateObject(hash, p.x, p.y, p.z - 50.0, false, false, false)
            SetEntityCollision(ghost, false, false)
            FreezeEntityPosition(ghost, true)
            SetEntityAlpha(ghost, 170, false)
            SetEntityDrawOutline(ghost, true)
            SetEntityDrawOutlineColor(80, 255, 120, 255)
            SetModelAsNoLongerNeeded(hash)
        end

        local heading = (GetEntityHeading(ped) + 180.0) % 360.0
        local lift = 0.0
        local pos, result
        local maxDist = 8.0

        while placing do
            Wait(0)
            helpText()
            -- keep the mouse wheel and attack keys from doing anything else
            for _, c in ipairs({ 14, 15, 16, 17, 24, 25, 37, 140, 141, 142, 199, 200, 257, 261, 262 }) do
                DisableControlAction(0, c, true)
            end

            local fine = IsControlPressed(0, KEY.fine)
            local rotStep = fine and 1.0 or 5.0
            local liftStep = fine and 0.005 or 0.02

            if IsControlPressed(0, KEY.rotLeft) then heading = heading + rotStep * 0.4 end
            if IsControlPressed(0, KEY.rotRight) then heading = heading - rotStep * 0.4 end
            if IsDisabledControlJustPressed(0, KEY.scrollUp) then heading = heading + rotStep end
            if IsDisabledControlJustPressed(0, KEY.scrollDown) then heading = heading - rotStep end
            if IsControlPressed(0, KEY.up) then lift = math.min(lift + liftStep, 2.0) end
            if IsControlPressed(0, KEY.down) then lift = math.max(lift - liftStep, -1.0) end
            heading = heading % 360.0

            local hitPos, hit = lookPoint(maxDist)
            local pedPos = GetEntityCoords(ped)
            local valid = hit and #(hitPos - pedPos) <= maxDist
            if valid then pos = vector3(hitPos.x, hitPos.y, hitPos.z + lift) end

            if pos then
                if ghost then
                    SetEntityCoordsNoOffset(ghost, pos.x, pos.y, pos.z, false, false, false)
                    SetEntityHeading(ghost, heading)
                    SetEntityDrawOutlineColor(valid and 80 or 255, valid and 255 or 70, valid and 120 or 70, 255)
                else
                    -- no prop: show the interaction point itself
                    DrawMarker(28, pos.x, pos.y, pos.z + 0.15, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.15, 0.15, 0.15,
                        valid and 80 or 255, valid and 255 or 70, valid and 120 or 70, 160, false, false, 2, false)
                end
                -- arrow showing which way the front faces
                local rad = math.rad(heading)
                local front = vector3(pos.x - math.sin(rad) * 0.6, pos.y + math.cos(rad) * 0.6, pos.z + 0.05)
                DrawLine(pos.x, pos.y, pos.z + 0.05, front.x, front.y, front.z, 80, 255, 120, 255)
            end

            if (IsControlJustPressed(0, KEY.confirm) or IsControlJustPressed(0, KEY.confirmAlt)) and pos and valid then
                result = { pos.x, pos.y, pos.z, heading }
                placing = false
            elseif IsControlJustPressed(0, KEY.cancel) or IsDisabledControlJustPressed(0, 25) then
                placing = false
            end
        end

        if ghost and DoesEntityExist(ghost) then
            SetEntityDrawOutline(ghost, false)
            DeleteEntity(ghost)
        end

        if result then
            done(result[1], result[2], result[3], result[4])
        else
            done(nil)
        end
    end)
end

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then placing = false end
end)
