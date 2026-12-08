# Auction or Vendor

An addon for **WoW Forever** (interface 16001).

Hover over an item and the tooltip shows, below the vendor sell price:

- **AH lowest**: the cheapest buyout on the Auction House, per item
- **AH average**: the average buyout per item across all listings
- How many auctions were seen and how old the data is
- **Auction it** or **Vendor it**: whether the lowest AH price (after the 5% AH cut) beats the vendor price

## Getting prices

Prices come from the Auction House, so you need to scan it now and then:

1. Open the Auction House.
2. Click **Scan AH**, just above the top-right corner of the Auction House window, or type `/aov scan`. Shift-drag the button to move it.

The fast full scan can be used once every 15 minutes. If it is on cooldown, the addon scans page by page instead (slower; click the button again to stop).

It never scans in combat. The button is greyed out while you're in combat, and a scan that is running pauses when combat starts and carries on when it ends.

Anything you search for yourself in the Auction House is recorded too.

Prices are saved per realm and faction.

## Commands

| Command | What it does |
| --- | --- |
| `/aov` | Show how many items are priced and the command list |
| `/aov scan` | Scan the Auction House (it must be open) |
| `/aov vendor` | Show the vendor price line everywhere, or only at a merchant |
| `/aov verdict` | Turn the "Auction it / Vendor it" line on or off |
| `/aov button` | Move the Scan AH button back to its default spot |
| `/aov clear` | Forget all prices for this realm and faction |

## Install

Copy the `AuctionOrVendor` folder into:

```
World of Warcraft/forever/Interface/AddOns/
```

Restart the game, then enable **Auction or Vendor** in the AddOns list on the character select screen.
