fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'scratch_lottery'
description 'Scratch-off lottery tickets with player-owned dispensers'
version '1.0.0'

-- IMPORTANT: keep this folder named "scratch_lottery".
-- ox_inventory looks the item export up by resource name (scratch_lottery.useTicket).

shared_scripts {
    'config.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/bridge.lua',
    'server/core.lua',
    'server/tickets.lua',
    'server/dispensers.lua',
    'server/admin.lua',
    'server/boot.lua',
}

client_scripts {
    'client/main.lua',
    'client/placement.lua',
    'client/dispensers.lua',
}

ui_page 'web/index.html'

files {
    'web/index.html',
    'web/style.css',
    'web/app.js',
    'web/img/*.svg',
    'web/img/*.png',
    'web/img/tickets/*.svg',
    'web/img/tickets/*.png',
    'web/img/tickets/*.jpg',
    'web/img/tickets/*.webp',
    'web/img/icons/*.png',
    'web/img/icons/*.svg',
    'stream/scratch_lottery.ytyp',
}

-- custom dispenser models (stream/*.ydr are picked up automatically)
data_file 'DLC_ITYP_REQUEST' 'stream/scratch_lottery.ytyp'

dependencies {
    'oxmysql',
}
