@echo off
chcp 65001 >nul
title Autoriser Darts Pub Club dans le Pare-feu Windows (Ports 3000-3010)
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b 0
)
netsh advfirewall firewall delete rule name="Darts Pub Club Local Freebox" >nul 2>&1
netsh advfirewall firewall add rule name="Darts Pub Club Local Freebox" dir=in action=allow protocol=TCP localport=3000-3010 profile=private,public
echo [OK] Pare-feu Windows configure pour Darts Pub Club (Ports 3000-3010) !
timeout /t 3 >nul
