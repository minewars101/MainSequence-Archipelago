# Main Sequence

## Where is the options page?

The [player options page for this game](../player-options) contains all the options you need to configure and
export a config file.

## What does randomization do to this game?

The research tree is shuffled into the multiworld. Researching a node sends a check, but the node's own
rewards (buildings, recipes and ship blocks) are held back. They only arrive when that technology's item is
found, by you or by another player. Optionally, buying a technology at the trader and reaching a new player rank
are checks too.

With the default `tree_progression: strict`, nodes still open in the game's normal order: you open a node by
researching the nodes before it. A received technology gives you its rewards, but does not open later nodes.
With `open`, a received technology also opens the nodes after it.

## What is the goal of Main Sequence when randomized?

Research every node in the research tree.

## What items and locations get shuffled?

Locations:

- Every research node except the ones you start with (84).
- With `trade_checks` (default on): every technology sold by the trader (6).
- With `rank_checks` (default on): reaching Lieutenant, Commander and Captain (3).

Items:

- One item per technology. It unlocks that technology's rewards.
- Filler: **Commendation** and **Rank Experience**. The amount each one gives is an option.

## Which items can be in another player's world?

All of them. Any Main Sequence item can be placed in another player's world, and any of your checks can hold
another player's item.

## What does another world's item look like in Main Sequence?

While the client is connected, every node in the research tree and every trader technology shows the Archipelago
logo and a placeholder name such as *AP Item 042*. With `show_item_names: true`, the name is the item that
check holds instead, for example *Hookshot (Bob)*. Rewards you have not received yet also show the Archipelago
logo.

## When the player receives an item, what happens?

The technology's rewards unlock immediately and get their real icons back, and an in-game message says what was
received. Filler gives its Commendations or Rank Experience at once.

## Is there anything else I should know?

The game is in Early Access, so a game update can break the mod until a new release supports it. The world is
single-player only (no co-op). Use a new save for each multiworld. The setup guide explains how to install the
mod and the client.
