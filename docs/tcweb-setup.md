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

## Daily automatic run (Windows Task Scheduler)
`services/scraper/run-tcweb.bat` starts `run-tcweb.ps1`, which runs `node tcweb.js --from-db --write --take-over`. A window opens and shows it live: the time, which model it is on and "12 of 474 models done in this round", and what was saved. The same lines are appended to `services/scraper/logs/tcweb.log`. The window title says it is running; the last line says FINISHED.
It is its own task, not a step of `daily.js` (the USS job): TC-web has its own ID and its own browser, and it can run on the same PC or another one.

Schedule it once. Open **Windows PowerShell** (normal, not administrator), paste these four lines, press Enter:
```
$a = New-ScheduledTaskAction -Execute "C:\Users\Alex\Projects\aim\services\scraper\run-tcweb.bat"
$t = New-ScheduledTaskTrigger -Daily -At 7:30PM
$t.Repetition = (New-ScheduledTaskTrigger -Once -At 7:30PM -RepetitionInterval (New-TimeSpan -Hours 2) -RepetitionDuration (New-TimeSpan -Hours 12)).Repetition
$s = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 11)
Register-ScheduledTask -TaskName "AIM TC-web scrape" -Action $a -Trigger $t -Settings $s -Force
```
- **When:** every day at 7:30 pm (Malaysia time, the PC's clock), and again every 2 hours until 7:30 am. A start while the earlier one is still running is ignored (`-MultipleInstances IgnoreNew`). A start after a finished run finds every model done in this round and ends at once. A start after an interrupted run (PC asleep, network, stop after 3 failed models) continues with the models left. A missed start runs when the PC wakes (`-StartWhenAvailable`).
- **Rounds, not days:** a round starts at 7:00 pm and runs to the next 7:00 pm, so a run that passes midnight does not read every model again. The script sets this itself (`SKIP_DONE_SINCE`).
- **Already scheduled the old way (6:00 am)?** Paste the four lines again: `-Force` replaces the task. If one is running now, let it finish or close its window first.
- **Windows open on screen:** the PC must be switched on and signed in to Windows (a locked screen is fine). Two windows open: the progress window and the Chrome it drives. Do not close them.
- **The TC-web ID:** while the task runs, nobody may use the same ID by hand, and no other PC may run TC-web. Each start signs out any other browser (`--take-over`).
- **Check it:** `services/scraper/logs/tcweb.log` (read the end of it), or in Supabase: `select count(*) filter (where completed_at >= now() - interval '24 hours') from scrape_targets where source = 'tcweb'`.
- **Stop or remove it:** `Disable-ScheduledTask -TaskName "AIM TC-web scrape"` / `Unregister-ScheduledTask -TaskName "AIM TC-web scrape" -Confirm:$false`. Run it now by hand: `Start-ScheduledTask -TaskName "AIM TC-web scrape"`.
- Changing the path: edit the first line if the project is not in `C:\Users\Alex\Projects\aim`.
