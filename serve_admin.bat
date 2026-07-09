@echo off
REM ── NEXUS Admin local server launcher ─────────────────────────────────────
REM Opening nexus_admin.html directly as a file:// URL is blocked by the
REM browser (ES modules + fetch need a real origin). This serves it over
REM http://localhost:8000 instead, which fixes the "unique security origin"
REM / "Unsafe attempt to load URL file://" errors.
REM Just double-click this file. Keep the black window open while using the
REM admin page; close it when you're done.

cd /d "%~dp0"
set PORT=8000
set PAGE=nexus_admin.html

echo Starting local server for %PAGE% on http://localhost:%PORT% ...
echo (Keep this window open. Press Ctrl+C or close it to stop.)
echo.

REM 1) Python 3 (python)
where python >nul 2>nul
if %errorlevel%==0 (
  start "" http://localhost:%PORT%/%PAGE%
  python -m http.server %PORT%
  goto :end
)

REM 2) Python launcher (py)
where py >nul 2>nul
if %errorlevel%==0 (
  start "" http://localhost:%PORT%/%PAGE%
  py -m http.server %PORT%
  goto :end
)

REM 3) Node.js fallback
where node >nul 2>nul
if %errorlevel%==0 (
  start "" http://localhost:%PORT%/%PAGE%
  npx --yes http-server -p %PORT% -c-1
  goto :end
)

echo.
echo Could not find Python or Node.js on this PC.
echo Install Python from https://www.python.org/downloads/ (tick "Add to PATH"),
echo then double-click this file again.
pause

:end
