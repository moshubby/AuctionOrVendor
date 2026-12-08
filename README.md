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
2. Click **Scan AH** at the top right of the window, or type `/aov scan`.

The fast full scan can be used once every 15 minutes. If it is on cooldown, the addon scans page by page instead (slower; click the button again to stop).

Anything you search for yourself in the Auction House is recorded too.

Prices are saved per realm and faction.

## Commands

| Command | What it does |
| --- | --- |
| `/aov` | Show how many items are priced and the command list |
| `/aov scan` | Scan the Auction House (it must be open) |
| `/aov vendor` | Show the vendor price line everywhere, or only at a merchant |
| `/aov verdict` | Turn the "Auction it / Vendor it" line on or off |
| `/aov clear` | Forget all prices for this realm and faction |

## Install

Copy the `AuctionOrVendor` folder into:

```
World of Warcraft/forever/Interface/AddOns/
```

Restart the game, then enable **Auction or Vendor** in the AddOns list on the character select screen.
