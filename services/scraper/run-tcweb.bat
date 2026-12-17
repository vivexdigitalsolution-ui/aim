@echo off
rem The TC-web scrape, started by Windows Task Scheduler (see docs/tcweb-setup.md). Double-click it to run it by hand too.
rem It reads every TC-web target one model at a time. A model already done today is skipped, so a second start (the schedule repeats) only continues what is left.
rem --take-over: TC-web lets one ID be used by one browser only. This signs out whoever uses the ID now (also you, by hand), so use this ID on this PC only.
cd /d "%~dp0"
if not exist logs mkdir logs
echo ==== %date% %time% ==== >> logs\tcweb.log
node tcweb.js --from-db --write --take-over >> logs\tcweb.log 2>&1
echo ==== finished %date% %time% (exit %errorlevel%) ==== >> logs\tcweb.log
