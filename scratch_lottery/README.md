# Scratch Lottery

Scratch-off lottery tickets for FiveM, sold from dispensers that admins place and players (or jobs) own and run for profit.

- 6 tickets with custom artwork, two game types (match-3 and winning-numbers)
- Real scratch-off panel you rub with the mouse
- Dispensers: owners buy stock at wholesale, set their own price, collect the earnings
- Everything is edited in one file: `config.lua`

## Requirements

| Needed | Notes |
|---|---|
| `oxmysql` | tables are created automatically on first start |
| QBCore, Qbox **or** ESX | detected automatically |
| An inventory with item metadata | `ox_inventory` (any framework) or qb-inventory on QBCore. **ESX and Qbox need ox_inventory.** |
| OneSync | on by default on modern servers; used for server-side distance checks |

**Tested on:** Qbox + ox_inventory + ox_target. The QBCore and ESX paths are written against
their current source but have not been run on a live server yet - please report issues.

Optional: `ox_target` or `qb-target` (otherwise a built-in **[E]** prompt is used), `ox_lib` (nicer notifications).

## Install

1. Put the `scratch_lottery` folder in your resources. **Do not rename it.**
2. Add the items:
   - ox_inventory: paste `install/items_ox_inventory.lua` into `ox_inventory/data/items.lua`
   - QBCore inventory: paste `install/items_qb.lua` into `qb-core/shared/items.lua`
3. Copy the icons in `web/img/icons/` into your inventory's image folder.
4. In `server.cfg`, after your framework, inventory and oxmysql:
   ```
   ensure scratch_lottery
   add_ace group.admin lottery.admin allow
   ```
5. Start the server and read the **ticket payout report** in the console.

## In game

| Who | What |
|---|---|
| Admin | `/lotteryadmin` - place a dispenser (live preview), pick who owns it, delete it, see totals |
| Admin | `/lotterygive [player id] [ticket item] [amount]` - hand out genuine tickets (logged) |
| Owner | Walk up to their dispenser -> **Manage** tab: buy stock, set prices, withdraw earnings |
| Player | Walk up to a dispenser, buy tickets, use the ticket from the inventory to scratch it |

A dispenser can be:

- **Server-run** - unlimited stock at the `price` from the config, nobody earns from it.
- **Player-owned** - one character manages it.
- **Job-owned** - anyone in that job at the grade you choose (or higher) manages it.

Owners pay `wholesale` per ticket to stock it, and choose a retail price between
`MinPriceMultiplier` and `MaxPriceMultiplier` times wholesale. The difference is their profit.

## Editing tickets, prizes and odds

Open `config.lua` -> `Config.Tickets`. Each prize is an amount and the **percent of tickets** that win it:

```lua
prizes = {
    { amount = 25,  chance = 14.0 },   -- 14 in every 100 tickets pay $25
    { amount = 500, chance = 0.8 },    -- 8 in every 1,000 tickets pay $500
}
```

Whatever is left over from 100% is a losing ticket.

To add a ticket: copy a block in `Config.Tickets`, give it a new `item` name, and add that item to
your inventory (copy one of the blocks in `install/`).

### The one rule you must not break

On start the console prints a line per ticket:

```
scratch_clover   wholesale $40   avg payout $28.50   RTP 71.3%   wins 34.2%   top $2,500
```

**RTP** is the average prize money paid per ticket, as a share of its wholesale cost.
If it reaches 100%, a shop owner can stock their own machine, scratch the tickets, and make money
forever. The script refuses to sell any ticket above `Config.Safety.MaxRTP` (default 90%) and tells
you so in red. Keep it around 60-80%.

## Custom graphics

- **Ticket art**: put an image in `web/img/tickets/` and point the ticket's `image` at it.
  SVG, PNG, JPG and WEBP work. Portrait, 2:3 (800x1200 is ideal). Put the title in the top third and
  keep the rest plain - the scratch panel covers it.
- **Colours**: `theme` in each ticket sets the highlight colour, the panel colour, the colour of the
  scratch coating and the word printed on it.
- **Dispenser banner**: replace `web/img/dispenser.svg`.
- **Inventory icons**: `web/img/icons/` (128x128 PNG). Replace them in your inventory's image folder.
- **Dispenser models**: two custom models ship in `stream/` (`scratch_lottery_counter`, a
  counter-top display, and `scratch_lottery_stand`, a floor machine). You can also add any
  GTA prop name to `Config.Dispenser.Models`.
- **Placing a dispenser**: `/lotteryadmin` → pick a model → *Choose spot*. A see-through
  preview follows where you look. Arrow keys / mouse wheel rotate, up / down raise and
  lower, Shift = fine steps, Enter or E places it, Backspace cancels.
- **Changing the art on the models**: the ticket pictures on the two models are baked into
  their texture. The source is in `tools/model/` of the download (`atlas.html` is the
  texture sheet, `build.ps1` rebuilds the `stream/` files; it needs Node.js, Edge and
  CodeWalker.Core). Or open the `.ydr` in OpenIV / CodeWalker and replace the texture
  `scratch_lottery_atlas`.

Preview without starting the game: open `web/index.html` in a browser and add
`?demo=scratch&ticket=scratch_gold`, `?demo=shop`, `?demo=manage` or `?demo=admin`.

## Why this one can't be exploited the way the last one was

Most scratch scripts break in one of two ways: the client tells the server how much was won, or the
maths lets someone buy tickets for less than they pay out. Here:

1. **The client never sends money, prizes or serial numbers.** The only thing the client says about
   a ticket is "I've finished looking at it". Firing events by hand does nothing.
2. **Every ticket is a database row with a unique serial.** The prize is rolled on the server when
   the ticket is sold and never changes.
3. **A serial pays once.** Paying is a single guarded database update that can only succeed one
   time, so a duplicated ticket item (from any inventory dupe glitch) pays for the first copy only.
   The other copies are destroyed and the attempt is logged.
4. **Spawned tickets are worthless.** A ticket item without a genuine serial (admin item spawner,
   another shop script, a cheat menu) is destroyed when used. Only dispensers and `/lotterygive`
   create real tickets.
5. **Stock, prices and balances** are checked on the server and changed with guarded database
   updates. Quantities and prices must be whole numbers inside the allowed range; negative,
   fractional, huge and non-number values are rejected.
6. **Distance and ownership** are checked on the server for every dispenser action.
7. **The payout maths is checked at startup** (see RTP above).
8. **Circuit breaker**: if more than `Config.Safety.Breaker.MaxPayout` is paid out inside the time
   window, sales and scratching pause and admins are alerted. Tickets stay valid. Reset it in
   `/lotteryadmin`. Set the limit above your biggest jackpot.
9. **Everything is logged** in the `lottery_log` table; security events, big wins and admin actions
   can also go to a Discord webhook (`Config.Safety.Webhook`).

A player who disconnects or crashes mid-scratch is paid the next time they are online.

### Things to know

- Do **not** sell the ticket items in other shops or give them with a generic give-item command -
  those tickets have no serial and will be destroyed. Use the dispensers or `/lotterygive`.
- Deleting a dispenser discards its stock and uncollected earnings. Changing its owner hands both to
  the new owner.
- Changing prizes only affects tickets sold afterwards; tickets already in pockets keep the prize
  they were sold with.
- `Config.AdminGroups` and the `lottery.admin` ACE decide who is an admin. Anyone you give that to
  can hand out tickets, so treat it like any other economy permission.

## Other frameworks

All framework and inventory calls are in `server/bridge.lua` (and `Notify` in `client/main.lua`).
Adapting to another framework means editing those functions only.
