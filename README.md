# Scratch Lottery for FiveM

Scratch-off lottery tickets sold from dispensers that admins place and players (or jobs) own,
stock and run for profit. Free and open source - every line is here to read.

![Dispenser models](tools/model/preview.png)

<p>
<img src="scratch_lottery/web/img/tickets/clover.svg" width="130">
<img src="scratch_lottery/web/img/tickets/cherry.svg" width="130">
<img src="scratch_lottery/web/img/tickets/gold.svg" width="130">
<img src="scratch_lottery/web/img/tickets/diamond.svg" width="130">
<img src="scratch_lottery/web/img/tickets/nights.svg" width="130">
<img src="scratch_lottery/web/img/tickets/millionaire.svg" width="130">
</p>

## Features

- 6 tickets with custom art, two game types, and a real scratch-off panel you rub with the mouse
- 2 custom dispenser models (counter display and floor machine), placed with a live ghost preview
- Player-owned or job-owned dispensers: buy stock at wholesale, set your own price, withdraw earnings
- One config file for tickets, prizes, odds, prices, art and text
- QBCore, Qbox and ESX; ox_inventory or qb-inventory; ox_target, qb-target or a built-in prompt

## Built to not be exploited

- The client never sends amounts, prizes or serial numbers. Triggering events by hand does nothing.
- Every ticket is a database row with a unique serial; its prize is rolled on the server when sold.
- A serial pays exactly once. Duplicated or spawned ticket items are destroyed and logged.
- Stock, prices, balances, distance and ownership are all checked on the server.
- The payout maths is checked at startup: a ticket that pays back too much is refused.
- A circuit breaker pauses the lottery if payouts spike, and everything is logged (optional Discord webhook).

## Install and docs

Download the latest zip from **Releases**, then follow
[scratch_lottery/README.md](scratch_lottery/README.md).

**Tested on** Qbox + ox_inventory + ox_target. QBCore and ESX support is included but has not
been run on a live server yet - please open an issue if something is off.

## Repository layout

| Path | What |
|---|---|
| `scratch_lottery/` | the resource - this is what goes in your server |
| `tools/model/` | source for the dispenser models and their texture |

## Licence

MIT - see [LICENSE](LICENSE).
