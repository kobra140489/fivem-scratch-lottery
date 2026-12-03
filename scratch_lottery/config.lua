--[[
    SCRATCH LOTTERY - CONFIG
    Everything a server owner would want to change lives in this file.
    After editing, restart the resource:  ensure scratch_lottery
    The server console prints a payout report for every ticket on start. READ IT.
]]

Config = {}

-- 'auto' detects qbx_core / qb-core / es_extended in that order.
Config.Framework = 'auto'      -- 'auto' | 'qbx' | 'qb' | 'esx'
-- 'auto' uses ox_inventory if it is running, otherwise the QBCore inventory.
-- ESX REQUIRES ox_inventory (tickets need item metadata to carry a serial number).
Config.Inventory = 'auto'      -- 'auto' | 'ox' | 'qb'
-- 'auto' uses ox_target or qb-target if running, otherwise a built-in [E] prompt.
Config.Target = 'auto'         -- 'auto' | 'ox_target' | 'qb-target' | 'none'

Config.Currency = '$'

-- Which money account is used for what.  'cash' or 'bank'
Config.BuyAccount   = 'cash'   -- customers pay for tickets with this
Config.PrizeAccount = 'cash'   -- prizes are paid into this
Config.OwnerAccount = 'bank'   -- shop owners pay for stock / receive withdrawals with this

-- Admin access: anyone with this ACE permission can place/remove dispensers.
--   add_ace group.admin lottery.admin allow
Config.AdminAce = 'lottery.admin'
-- Also allow these framework groups/permissions (QBCore permissions / ESX groups).
Config.AdminGroups = { 'admin', 'god', 'superadmin' }
Config.AdminCommand = 'lotteryadmin'   -- opens the dispenser admin panel
Config.GiveCommand  = 'lotterygive'    -- /lotterygive [player id] [ticket item] [amount]  (admin only, logged)

-----------------------------------------------------------------------------
-- DISPENSERS
-----------------------------------------------------------------------------
Config.Dispenser = {
    -- Models an admin can choose when placing a dispenser. '' = no prop
    -- (invisible interaction point, e.g. to put on an existing shop counter).
    -- The two scratch_lottery_* models ship with this resource (stream/ folder).
    -- You can add any other prop name here (stock GTA or your own streamed model)
    -- and it shows up in the admin panel. Placement shows a live preview.
    Models = {
        { label = 'Counter display',         model = 'scratch_lottery_counter' },
        { label = 'Floor machine',           model = 'scratch_lottery_stand' },
        { label = 'No prop (counter point)', model = '' },
    },
    InteractDistance = 1.8,     -- metres
    RenderDistance   = 60.0,    -- props spawn inside this range
    Blip = { enabled = false, sprite = 500, colour = 46, scale = 0.7, label = 'Lottery Tickets' },

    MaxPerPurchase = 5,         -- tickets a customer can buy in one click
    MaxStockPerTicket = 500,    -- most stock an owner can hold per ticket type
    MaxRestockPerOrder = 100,

    -- Owners choose their own retail price, inside these limits
    -- (multipliers of that ticket's wholesale cost).
    MinPriceMultiplier = 1.0,   -- 1.0 = cannot sell below what they paid
    MaxPriceMultiplier = 3.0,
}

-----------------------------------------------------------------------------
-- SAFETY  (leave these on)
-----------------------------------------------------------------------------
Config.Safety = {
    -- RTP = average prize money paid out per ticket / WHOLESALE cost.
    -- If a ticket pays back more than this share, it is DISABLED at startup,
    -- because anything near or above 1.0 is an infinite-money machine.
    -- Hard-capped at 0.98 in code no matter what you type here.
    MaxRTP = 0.90,

    UseCooldownMs = 1500,       -- min time between scratching two tickets
    ScratchTimeout = 90,        -- seconds; ticket auto-settles if the UI never reports back

    -- Circuit breaker: if more than MaxPayout is paid out server-wide inside
    -- WindowMinutes, ticket sales and scratching pause until an admin runs
    -- /lotteryadmin -> "Reset breaker" (or the resource restarts). Unscratched
    -- tickets stay valid. Set this ABOVE your biggest jackpot.
    Breaker = { enabled = true, WindowMinutes = 60, MaxPayout = 3000000 },

    -- Wins at or above this are written to the log / Discord.
    BigWinLog = 25000,
    -- Discord webhook for security alerts, big wins and admin actions ('' = off).
    Webhook = '',
    -- Delete finished ticket records older than this many days (0 = keep forever).
    PurgePaidAfterDays = 60,
}

-----------------------------------------------------------------------------
-- TICKETS
-----------------------------------------------------------------------------
--[[
    item        inventory item name (must also exist in your inventory's item list)
    label       name shown on the ticket and in the shop
    wholesale   what a shop owner pays the server per ticket   (money LEAVES the economy)
    price       price at server-run dispensers, and the default retail price for owners
    game        'match3'  - 9 panels, find three matching amounts
                'numbers' - match any of YOUR NUMBERS to a WINNING NUMBER
    image       ticket artwork, relative to web/  (svg/png/jpg/webp, 2:3 portrait, 800x1200 is ideal)
                Keep the lower ~60% of your art plain - the scratch panel sits there.
    theme       accent   = highlight colour
                coat     = colour of the scratch-off coating
                coatText = text printed on the coating
                panel    = colour behind the play area
    prizes      amount = money won, chance = PERCENT of tickets that win it.
                Whatever is left over from 100% is a losing ticket.

    Example: { amount = 100, chance = 5.0 }  -> 5 in every 100 tickets pay $100
]]
Config.Tickets = {
    {
        item = 'scratch_clover',
        label = 'Lucky Clover',
        description = 'Match 3 amounts to win. Top prize $2,500.',
        wholesale = 40,
        price = 50,
        game = 'match3',
        image = 'img/tickets/clover.svg',
        theme = { accent = '#7CFC6A', coat = '#b9c2b4', coatText = 'LUCKY', panel = '#0d3b1e' },
        prizes = {
            { amount = 25,   chance = 14.0 },
            { amount = 50,   chance = 12.0 },
            { amount = 100,  chance = 5.0 },
            { amount = 250,  chance = 2.0 },
            { amount = 500,  chance = 0.8 },
            { amount = 1000, chance = 0.3 },
            { amount = 2500, chance = 0.08 },
        },
    },
    {
        item = 'scratch_cherry',
        label = 'Cherry Bomb',
        description = 'Match 3 amounts to win. Top prize $10,000.',
        wholesale = 80,
        price = 100,
        game = 'match3',
        image = 'img/tickets/cherry.svg',
        theme = { accent = '#ff4d6d', coat = '#c9b8bd', coatText = 'BOOM', panel = '#3d0714' },
        prizes = {
            { amount = 50,    chance = 14.0 },
            { amount = 100,   chance = 12.0 },
            { amount = 200,   chance = 5.0 },
            { amount = 500,   chance = 2.0 },
            { amount = 1000,  chance = 0.8 },
            { amount = 2000,  chance = 0.3 },
            { amount = 5000,  chance = 0.08 },
            { amount = 10000, chance = 0.02 },
        },
    },
    {
        item = 'scratch_gold',
        label = 'Gold Rush',
        description = 'Match your numbers to the winning numbers. Top prize $50,000.',
        wholesale = 200,
        price = 250,
        game = 'numbers',
        image = 'img/tickets/gold.svg',
        theme = { accent = '#ffd24a', coat = '#c9b06a', coatText = 'GOLD', panel = '#3a2a05' },
        prizes = {
            { amount = 100,   chance = 15.0 },
            { amount = 250,   chance = 12.0 },
            { amount = 500,   chance = 5.0 },
            { amount = 1000,  chance = 2.2 },
            { amount = 2500,  chance = 0.8 },
            { amount = 5000,  chance = 0.3 },
            { amount = 10000, chance = 0.08 },
            { amount = 50000, chance = 0.01 },
        },
    },
    {
        item = 'scratch_diamond',
        label = 'Diamond Dynasty',
        description = 'Match 3 amounts to win. Top prize $150,000.',
        wholesale = 400,
        price = 500,
        game = 'match3',
        image = 'img/tickets/diamond.svg',
        theme = { accent = '#7fe7ff', coat = '#b4c4cf', coatText = 'ICE', panel = '#071d3d' },
        prizes = {
            { amount = 250,    chance = 14.0 },
            { amount = 500,    chance = 12.0 },
            { amount = 1000,   chance = 5.0 },
            { amount = 2500,   chance = 2.0 },
            { amount = 5000,   chance = 0.8 },
            { amount = 10000,  chance = 0.3 },
            { amount = 25000,  chance = 0.08 },
            { amount = 150000, chance = 0.01 },
        },
    },
    {
        item = 'scratch_nights',
        label = 'Los Santos Nights',
        description = 'Match your numbers to the winning numbers. Top prize $400,000.',
        wholesale = 800,
        price = 1000,
        game = 'numbers',
        image = 'img/tickets/nights.svg',
        theme = { accent = '#ff5fd2', coat = '#b7a9c9', coatText = 'NIGHTS', panel = '#1a0b3a' },
        prizes = {
            { amount = 500,    chance = 14.0 },
            { amount = 1000,   chance = 12.0 },
            { amount = 2000,   chance = 5.0 },
            { amount = 5000,   chance = 2.0 },
            { amount = 10000,  chance = 0.8 },
            { amount = 20000,  chance = 0.3 },
            { amount = 50000,  chance = 0.08 },
            { amount = 400000, chance = 0.01 },
        },
    },
    {
        item = 'scratch_millionaire',
        label = 'Vinewood Millionaire',
        description = 'Match 3 amounts to win. Top prize $1,000,000.',
        wholesale = 2000,
        price = 2500,
        game = 'match3',
        image = 'img/tickets/millionaire.svg',
        theme = { accent = '#ffe08a', coat = '#d4c08a', coatText = 'VIP', panel = '#141414' },
        prizes = {
            { amount = 1000,    chance = 15.0 },
            { amount = 2500,    chance = 12.0 },
            { amount = 5000,    chance = 5.0 },
            { amount = 10000,   chance = 2.2 },
            { amount = 25000,   chance = 0.8 },
            { amount = 50000,   chance = 0.3 },
            { amount = 100000,  chance = 0.1 },
            { amount = 1000000, chance = 0.008 },
        },
    },
}

-----------------------------------------------------------------------------
-- TEXT
-----------------------------------------------------------------------------
Config.Locale = {
    prompt          = 'Press ~INPUT_CONTEXT~ to use the lottery dispenser',
    target_label    = 'Lottery tickets',
    busy            = 'Slow down.',
    error           = 'Something went wrong.',
    closed          = 'The lottery is temporarily closed. Your tickets are still valid.',
    too_far         = 'You are too far away.',
    no_money        = 'You cannot afford that.',
    no_space        = 'You cannot carry that.',
    out_of_stock    = 'Not enough tickets in stock.',
    unavailable     = 'That ticket is not available.',
    bought          = 'You bought %sx %s for %s.',
    partial_refund  = '%s ticket(s) could not be given to you and were refunded.',
    counterfeit     = 'This ticket is a fake. It has been destroyed.',
    spent           = 'This ticket was already redeemed. It has been destroyed.',
    finish_first    = 'Finish the ticket you are scratching first.',
    won             = 'You won %s!',
    lost            = 'No win this time.',
    late_prize      = 'An unclaimed lottery prize of %s was paid to you.',
    not_owner       = 'You do not manage this dispenser.',
    restocked       = 'Stocked %sx %s for %s.',
    stock_full      = 'This dispenser cannot hold that many.',
    price_set       = 'Price updated.',
    price_range     = 'Price must be between %s and %s.',
    withdrawn       = 'You withdrew %s.',
    no_balance      = 'Not enough earnings to withdraw.',
    no_permission   = 'You do not have permission.',
    admin_done      = 'Done.',
    invalid         = 'Invalid input.',
    player_offline  = 'That player is not online.',
}
