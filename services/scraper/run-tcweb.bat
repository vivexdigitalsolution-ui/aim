@echo off
rem The TC-web scrape, started by Windows Task Scheduler (see docs/tcweb-setup.md). Double-click it to run it by hand too.
rem It reads every TC-web target one model at a time. A model already done in this round is skipped, so a second start (the schedule repeats) only continues what is left.
rem --take-over: TC-web lets one ID be used by one browser only. This signs out whoever uses the ID now (also you, by hand), so use this ID on this PC only.
rem The window shows the progress live; the same lines go to logs\tcweb.log.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run-tcweb.ps1"
