--[[
    ox_inventory  ->  paste these into  ox_inventory/data/items.lua
    Then copy the PNGs from  scratch_lottery/web/img/icons/  into  ox_inventory/web/images/

    Do not change:  stack = false, consume = 0, or the server export line.
    If you add your own ticket to config.lua, copy one block and change the name/label/image.
]]

['scratch_clover'] = {
    label = 'Lucky Clover Scratch-Off', weight = 5, stack = false, close = true, consume = 0,
    description = 'Match 3 amounts to win.',
    client = { image = 'scratch_clover.png' },
    server = { export = 'scratch_lottery.useTicket' },
},
['scratch_cherry'] = {
    label = 'Cherry Bomb Scratch-Off', weight = 5, stack = false, close = true, consume = 0,
    description = 'Match 3 amounts to win.',
    client = { image = 'scratch_cherry.png' },
    server = { export = 'scratch_lottery.useTicket' },
},
['scratch_gold'] = {
    label = 'Gold Rush Scratch-Off', weight = 5, stack = false, close = true, consume = 0,
    description = 'Match your numbers to the winning numbers.',
    client = { image = 'scratch_gold.png' },
    server = { export = 'scratch_lottery.useTicket' },
},
['scratch_diamond'] = {
    label = 'Diamond Dynasty Scratch-Off', weight = 5, stack = false, close = true, consume = 0,
    description = 'Match 3 amounts to win.',
    client = { image = 'scratch_diamond.png' },
    server = { export = 'scratch_lottery.useTicket' },
},
['scratch_nights'] = {
    label = 'Los Santos Nights Scratch-Off', weight = 5, stack = false, close = true, consume = 0,
    description = 'Match your numbers to the winning numbers.',
    client = { image = 'scratch_nights.png' },
    server = { export = 'scratch_lottery.useTicket' },
},
['scratch_millionaire'] = {
    label = 'Vinewood Millionaire Scratch-Off', weight = 5, stack = false, close = true, consume = 0,
    description = 'Match 3 amounts to win.',
    client = { image = 'scratch_millionaire.png' },
    server = { export = 'scratch_lottery.useTicket' },
},
