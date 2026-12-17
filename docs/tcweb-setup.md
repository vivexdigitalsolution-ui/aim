# TC-web scraper (TAA / CAA and the other AA auction houses)

Reads the AA auction cars (bid date, bid time when the list shows it) and the AA One-Priced cars. Stock is not read (ASNET has it).
Cars are saved with `source = 'tcweb'`: AA auction cars in `lots`, One-Priced cars in `one_price_lots`. The venue is the auction house and place ("TAA Yokohama").

## Setup (once, on the PC that runs it)
1. Run `supabase/migrations/162_tcweb_source.sql` in the Supabase SQL Editor.
2. `services/scraper/.env`: add `TCWEB_URL` (the sign-in page address), `TCWEB_NUMBER`, `TCWEB_ID`, `TCWEB_PASS`. Type them yourself; never send them by chat or email.
3. **One ID is one browser.** A second sign-in shows "Someone has already logged in" and signs the first one out. Run TC-web on ONE PC at a time (or ask TC-web for a second ID), and do not use the same ID by hand while the scraper runs. `--take-over` is the flag that signs the other browser out; without it the scraper stops.

## Commands (in `services/scraper`)
- `node tcweb.js --maker LEXUS --model NX --year-from 2022 --take-over` : dry run of one model, saves nothing.
- add `--write` to save; `--type aa|one|all` picks AA auction cars, One-Priced cars or both; `--pages 1` reads the first page only.
- `node tcweb-targets.js --take-over` : builds the TC-web targets from the USS targets (dry run, `out/tcweb-targets-plan.csv`); `--write` saves them.
- `node tcweb.js --from-db --write --take-over` : the saved targets, one model at a time (claimed in the database, so a model another PC claimed or finished today is skipped; `--again` runs finished ones).
- `node test-tcweb.js` : offline tests.
- `node tcweb-probe.js` : looks at the site and saves its pages in `out/tcweb/` (used to write the scraper; read only).

## Rules
- A saved car only has its price and bid time refreshed. Pictures are fetched again only when it has none or its cover link is dead.
- AA auction cars' pictures are under `l/` (R2 deletes them after a few days, like USS). One-Priced pictures are under `a/` (kept; one_price_lots cars have a deadline = their auction date).
- A One-Priced car that a complete read no longer finds is removed (more than 5 and more than half of a model at once is held back: `--remove-many`).
- The list shows only the era year of a car ("7/1"): 1-8 is read as Reiwa (2019-2026). A Heisei 1-8 car (1989-1996) would be misread; use a Year filter from 1997 or later.
- Enrich (Claude) will treat the new cars like any other: it costs Claude credit per new car.
