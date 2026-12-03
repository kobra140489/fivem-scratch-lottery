--[[
    QBCore inventory (qb-inventory / ps-inventory / lj-inventory)
      ->  paste these into  qb-core/shared/items.lua
    Then copy the PNGs from  scratch_lottery/web/img/icons/  into your inventory's  html/images/

    Do not change:  unique = true  (each ticket carries its own serial number).
    Not needed if you use ox_inventory - use items_ox_inventory.lua instead.
]]

scratch_clover      = { name = 'scratch_clover',      label = 'Lucky Clover Scratch-Off',         weight = 5, type = 'item', image = 'scratch_clover.png',      unique = true, useable = true, shouldClose = true, description = 'Match 3 amounts to win.' },
scratch_cherry      = { name = 'scratch_cherry',      label = 'Cherry Bomb Scratch-Off',          weight = 5, type = 'item', image = 'scratch_cherry.png',      unique = true, useable = true, shouldClose = true, description = 'Match 3 amounts to win.' },
scratch_gold        = { name = 'scratch_gold',        label = 'Gold Rush Scratch-Off',            weight = 5, type = 'item', image = 'scratch_gold.png',        unique = true, useable = true, shouldClose = true, description = 'Match your numbers to the winning numbers.' },
scratch_diamond     = { name = 'scratch_diamond',     label = 'Diamond Dynasty Scratch-Off',      weight = 5, type = 'item', image = 'scratch_diamond.png',     unique = true, useable = true, shouldClose = true, description = 'Match 3 amounts to win.' },
scratch_nights      = { name = 'scratch_nights',      label = 'Los Santos Nights Scratch-Off',    weight = 5, type = 'item', image = 'scratch_nights.png',      unique = true, useable = true, shouldClose = true, description = 'Match your numbers to the winning numbers.' },
scratch_millionaire = { name = 'scratch_millionaire', label = 'Vinewood Millionaire Scratch-Off', weight = 5, type = 'item', image = 'scratch_millionaire.png', unique = true, useable = true, shouldClose = true, description = 'Match 3 amounts to win.' },
