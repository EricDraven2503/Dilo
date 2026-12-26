@echo off
setlocal
cd /d "%~dp0"
where node.exe >nul 2>&1
if errorlevel 1 goto :missing
node.exe -e "process.exit(Number(process.versions.node.split('.')[0]) >= 22 ? 0 : 1)"
if errorlevel 1 goto :missing
if not exist "Server\node_modules\jose\package.json" (
  call npm.cmd --prefix Server ci --ignore-scripts --no-audit --no-fund
  if errorlevel 1 goto :failed
)
node.exe Server\server.mjs
if errorlevel 1 goto :failed
exit /b 0
:missing
echo Installa Node.js 22 o successivo da https://nodejs.org/ e riapri questo file.
pause
exit /b 1
:failed
echo Avvio fallito. Controlla la connessione e verifica che Dilo non sia gia aperto.
pause
exit /b 1
