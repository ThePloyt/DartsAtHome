#!/bin/bash
cd "$(dirname "$0")"

# 1. Retire automatiquement le flag de quarantaine macOS Gatekeeper sur tout le dossier
xattr -dr com.apple.quarantine . 2>/dev/null || true
clear

echo "============================================================"
echo "   🎯 DARTS PUB CLUB v16 — LANCEUR AUTOMATIQUE MAC"
echo "============================================================"
echo ""

# Ajout des chemins habituels sur Mac (Intel & Apple Silicon M1/M2/M3/M4)
NVM_BIN=""
if [ -d "$HOME/.nvm/versions/node" ]; then
  LATEST_NVM=$(ls "$HOME/.nvm/versions/node" 2>/dev/null | tail -n 1)
  [ -n "$LATEST_NVM" ] && NVM_BIN="$HOME/.nvm/versions/node/$LATEST_NVM/bin:"
fi
export PATH="${NVM_BIN}/opt/homebrew/bin:/usr/local/bin:$HOME/.volta/bin:$PATH"

# Priorite 1 : Node.js si present
if command -v node >/dev/null 2>&1; then
  echo "✅ Moteur détecté : Node.js — Démarrage Grand Écran + Wi-Fi iPhone..."
  node "app/server.js"
  exit 0
fi

# Priorite 2 : Python 3 Homebrew / Framework python.org (sans declencher de popup Xcode !)
for PY_CAND in /opt/homebrew/bin/python3 /usr/local/bin/python3 /Library/Frameworks/Python.framework/Versions/Current/bin/python3; do
  if [ -x "$PY_CAND" ]; then
    echo "✅ Moteur détecté : Python 3 — Démarrage Grand Écran + Wi-Fi iPhone..."
    "$PY_CAND" "app/server.py"
    exit 0
  fi
done

# Python 3 systeme macOS UNIQUEMENT si les outils Xcode CLT sont deja presents (evite toute popup systeme)
if xcode-select -p >/dev/null 2>&1 && [ -x "/usr/bin/python3" ]; then
  echo "✅ Moteur détecté : Python 3 macOS — Démarrage Grand Écran + Wi-Fi iPhone..."
  /usr/bin/python3 "app/server.py"
  exit 0
fi

# Priorite 3 : Moteur Ruby Natif macOS (inclus par defaut sur tous les Mac, 0 installation !)
if [ -x "/usr/bin/ruby" ] || command -v ruby >/dev/null 2>&1; then
  echo "✅ Moteur Natif macOS détecté (0 installation) — Démarrage Grand Écran + Wi-Fi iPhone..."
  ruby "app/server.rb"
  exit 0
fi

# Secours absolu : ouverture directe du jeu complet dans Safari / Chrome !
echo "💡 Ouverture directe du Mode Autonome Mac dans ton navigateur..."
open "app/Jouer_Direct_Sans_Telephone.html"
exit 0
