# Binder

A Mac app that shows your Pokémon card collection like the showcase it deserves, and values it with Cardmarket's daily prices (EUR).

![The Showcase screen](docs/showcase.jpg)

## What it does

- **Showcase** with your most valuable card, the total value and shelves of highlights.
- **Binders** you can leaf through, with pages that turn (drag, arrow keys or buttons).
- **Holographic cards** that tilt and catch the light as you point at them.
- **Library**, **biggest movers**, **set completion** and a list of cards worth a second look.
- **Prices** refresh when you open the app. Value over time builds up from the days you open it.

![An open binder](docs/binder.jpg)

![The library with a card open](docs/library.jpg)

## Build it

Needs macOS 15 or later and Apple's Command Line Tools (`xcode-select --install`). Xcode is not needed.

```bash
tools/build.sh
```

```bash
open Binder.app
```

The first build downloads the card pictures and today's prices, so it needs a connection.

## Your own collection

The repository ships with a small demo collection. To show your own, edit `Resources/library.json`:

- `cards`: one entry per card. `key` must be unique and should never change, because your edits are stored under it.
- `pages`: the binder pages. A page with `pockets: 1` is shown as a card in a toploader.
- `sets`: each set you own cards from, with its full card list (from [TCGdex](https://tcgdex.dev)). Set completion uses it.
- `productId`: the card's Cardmarket product number, which its price comes from. Check it against the name and set.
- `image`: the catalogue picture, for example `cards/base1-4.webp`. Missing pictures are downloaded at build time.
- `photo`: your own photo of the card (for example `photos/charizard.jpg`), or the same path as `image`.
- `flag`: `fake` (left out of the total), `check` (needs a second look) or `noprice`.

Then run `tools/build.sh` again. An AI coding assistant can fill in the file from photos of your binder pages; check what it identifies.

Values you set in the app and the price history are kept in `~/Library/Application Support/Binder/`. Rebuilding does not touch them.

## Tests

```bash
tools/test.sh
```

`LIVE=1 tools/test.sh` also checks Cardmarket's real price file.

## Prices and pictures

Prices come from Cardmarket's public price guide file. They are trend prices, not an appraisal, and they do not distinguish languages or editions. Card pictures come from TCGdex.

This is an unofficial fan project, not affiliated with or endorsed by Nintendo, The Pokémon Company, Game Freak, Creatures, Cardmarket or TCGdex. Pokémon and the card artwork belong to their owners. The MIT licence covers the code only, not the artwork or price data.
