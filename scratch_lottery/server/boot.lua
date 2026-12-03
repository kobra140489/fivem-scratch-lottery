--[[
    Boot: runs last, after every other server file has defined its functions.
]]

local say = Lottery.say

-- Boot ---------------------------------------------------------------------
CreateThread(function()
    local ok, why = Bridge.Ready()
    if not ok then
        say(1, 'NOT STARTED: ' .. why)
        return
    end

    for _, sql in ipairs(Lottery.schema) do
        MySQL.query.await(sql)
    end

    Lottery.validateTickets()

    local days = tonumber(Config.Safety.PurgePaidAfterDays) or 0
    if days > 0 then
        MySQL.update("DELETE FROM lottery_tickets WHERE status IN ('paid','void') AND created_at < (NOW() - INTERVAL ? DAY)",
            { math.floor(days) })
    end

    Lottery.loadDispensers()
    Lottery.registerItems()
    Lottery.Ready = true
    say(2, ('ready (%s / %s inventory, %d ticket types)'):format(Bridge.framework, Bridge.inventory, #Lottery.Order))
end)
