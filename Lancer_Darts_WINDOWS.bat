@echo off
chcp 65001 >nul
title DARTS PUB CLUB v16 - Lanceur Automatique Windows
cd /d "%~dp0"

REM 1. Verification anti-piege : l'ami a-t-il bien extrait le .ZIP ?
if not exist "%~dp0app\public\index.html" (
    echo ============================================================
    echo   ATTENTION : DOSSIER .ZIP NON DECOMPRESSE !
    echo ============================================================
    echo.
    echo   Tu as double-clique depuis l'apercu interne du fichier .ZIP.
    echo   1. Ferme cette fenetre et reviens sur le fichier .ZIP
    echo   2. Fais CLIC DROIT sur le .ZIP ^> "Extraire tout..."
    echo   3. Ouvre le vrai dossier extrait et relance Lancer_Darts_WINDOWS !
    echo.
    pause
    exit /b 1
)

echo ============================================================
echo    DARTS PUB CLUB v16 - LANCEUR AUTOMATIQUE WINDOWS
echo ============================================================
echo.

REM 2. Verification automatique du Pare-feu Windows (une seule fois a la 1ere utilisation !)
netsh advfirewall firewall show rule name="Darts Pub Club Local Freebox" >nul 2>&1
if %errorlevel% neq 0 (
    echo [1ere utilisation] Configuration du Wi-Fi pour relier les telephones ^(QR Code^)...
    echo ^> Clique sur "OUI" si Windows te demande d'autoriser l'ouverture du port local 3000.
    powershell -NoProfile -Command "Start-Process -FilePath 'cmd.exe' -ArgumentList '/c netsh advfirewall firewall delete rule name=\"Darts Pub Club Local Freebox\" >nul 2>&1 & netsh advfirewall firewall add rule name=\"Darts Pub Club Local Freebox\" dir=in action=allow protocol=TCP localport=3000-3010 profile=private,public' -Verb RunAs -Wait" >nul 2>&1
    echo.
)

REM 3. Detection automatique du meilleur moteur disponible sur ce PC (Zero installation requise !)
set "PATH=C:\Program Files\nodejs;C:\Program Files (x86)\nodejs;%LOCALAPPDATA%\Programs\nodejs;%APPDATA%\npm;%PATH%"

where node >nul 2>nul
if %errorlevel% equ 0 (
    echo [Moteur detecte : Node.js] Demarrage du serveur Grand Ecran + Wi-Fi Telephone...
    node "%~dp0app\server.js"
    goto :end
)

REM Verification d'un vrai Python 3 installe (en ignorant le faux raccourci Microsoft Store vide)
python -c "import http.server" >nul 2>nul
if %errorlevel% equ 0 (
    echo [Moteur detecte : Python 3] Demarrage du serveur Grand Ecran + Wi-Fi Telephone...
    python "%~dp0app\server.py"
    goto :end
)

py -3 -c "import http.server" >nul 2>nul
if %errorlevel% equ 0 (
    echo [Moteur detecte : Python 3 Launcher] Demarrage du serveur Grand Ecran + Wi-Fi Telephone...
    py -3 "%~dp0app\server.py"
    goto :end
)

REM Moteur Natif Windows 10/11 (PowerShell + .NET inclus par defaut sur 100% des PC Windows !)
where powershell >nul 2>nul
if %errorlevel% equ 0 (
    echo [Moteur Natif Windows 10/11] Demarrage sans installation ^(Grand Ecran + Wi-Fi QR Code^)...
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\server.ps1"
    if %errorlevel% equ 0 goto :end
)

REM Ultime secours si PC d'entreprise ultra-verrouille : ouverture directe du jeu autonome !
echo Ouverture directe du jeu dans ton navigateur ^(mode sans serveur^)...
start "" "%~dp0app\Jouer_Direct_Sans_Telephone.html"
exit /b 0

:end
if %errorlevel% neq 0 (
    echo.
    echo [Secours] Ouverture directe du jeu autonome dans le navigateur...
    start "" "%~dp0app\Jouer_Direct_Sans_Telephone.html"
    pause
)
