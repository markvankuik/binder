# Binder

A Mac app that shows your Pokémon card collection like the showcase it deserves, and values it with Cardmarket's daily prices (EUR).

![The Showcase screen](docs/showcase.jpg)

## What it does

- **Add cards from photos**: photograph your binder pages and Binder cuts out the cards, has Claude or ChatGPT name them, and looks up pictures and prices.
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

The first build downloads the demo card pictures and today's prices, so it needs a connection.

## Add your own cards

Open **Add cards** in the sidebar.

1. **Photograph** one binder page per picture, straight from above, with as little glare as you can. Choose the page layout (3 × 3, 2 × 2, 3 × 4, 4 × 3, 4 × 4 or a single card), type a binder name or pick one of yours under **Choose existing**, and drop the photos in.
2. **Check the outlines.** The cards are found on your Mac. If an outline is off, drag the four handles to the corners of the page.
3. **Name the cards** with whichever you have:
   - **Claude Code** or **Codex**, if installed and signed in. Binder runs it for you, using your own plan.
   - **Copy and paste**: paste one picture and the instructions into claude.ai or ChatGPT, then paste the answer back. No install or API key needed.
4. **Check the cards**, fix any wrong ones, and add them. The demo collection disappears once your own cards are in.

![Card outlines found on a binder page](docs/import-outlines.jpg)

![Checking the named cards before adding them](docs/import-review.jpg)

AI can misread a card, so look over the list, especially the orange ones. Sideways or face-down cards and Topps cards may need handling by hand.

**Privacy:** photos stay on your Mac except for the cut-out card pictures, which go to Anthropic or OpenAI only through the option you pick, under your own account. Card names are looked up on TCGdex.

Imported cards are saved in `~/Library/Application Support/Binder/`, with your own values and price history. Rebuilding the app does not touch them.

## Tests

```bash
tools/test.sh
```

`LIVE=1 tools/test.sh` also checks Cardmarket's real price file.

## Prices and pictures

Prices come from Cardmarket's public price guide file. They are trend prices, not an appraisal, and they do not distinguish languages or editions. Card pictures come from TCGdex.

This is an unofficial fan project, not affiliated with or endorsed by Nintendo, The Pokémon Company, Game Freak, Creatures, Cardmarket or TCGdex. Pokémon and the card artwork belong to their owners. The MIT licence covers the code only, not the artwork or price data.
