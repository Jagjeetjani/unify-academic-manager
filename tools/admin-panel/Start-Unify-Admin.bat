@echo off
setlocal
cd /d "%~dp0"

echo [Unify Admin] Checking dependencies...
if not exist "server\node_modules" (
  echo [Unify Admin] Installing server packages...
  pushd server
  call npm install
  if errorlevel 1 exit /b 1
  popd
)

if not exist "web\dist\index.html" (
  echo [Unify Admin] Installing and building frontend bundle...
  pushd web
  if not exist "node_modules" call npm install
  if errorlevel 1 exit /b 1
  call npm run build
  if errorlevel 1 exit /b 1
  popd
)

echo [Unify Admin] Launching http://localhost:4174 (127.0.0.1 only)...
start "" "http://localhost:4174"
pushd server
node index.js
popd
