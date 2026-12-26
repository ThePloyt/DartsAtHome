# 🎯 DARTS PUB CLUB (v16) — Guide d'Installation Windows, Mac & iPhone

**Darts Pub Club** fonctionne 100 % en local chez toi, sans compte, sans abonnement et sans aucun module externe (`npm install` n'est pas nécessaire).

Tu peux l'utiliser de **deux façons** :
1. **Mode Duo Grand Écran (PC ou Mac) + Télécommande iPhone (Wi-Fi / Freebox) :** l'ordinateur affiche le spectacle, les sons, la webcam et les animations pendant que l'iPhone sert de télécommande au pied de la cible (via un simple **QR Code**).
2. **Mode Autonome en 1 clic (sans serveur ni téléphone) :** tu ouvres directement le fichier `.html` inclus dans ton navigateur web et tu joues à la souris / trackpad.

---

## 🪟 1. Installation sur WINDOWS (PC fixe ou portable)

### A. Avec la Télécommande iPhone connectée en Wi-Fi (Recommandé)

#### Étape 1 — Installer Node.js (une seule fois, 2 minutes)
1. Ouvre ton navigateur et va sur **[https://nodejs.org/fr/download](https://nodejs.org/fr/download)**.
2. Clique sur le bouton **Installateur Windows (`.msi`)** (64-bit) pour télécharger le programme d'installation officiel *(évite de copier les lignes de code PowerShell affichées sur le site)*.
3. Lance le fichier `.msi` téléchargé et clique sur **Next** jusqu'au bout en laissant les options par défaut.
   > **Note PowerShell :** Si tu vois un message Windows indiquant que `npm` est désactivé parce que l'exécution de scripts est bloquée sur le système, **ignore-le** : Darts Pub Club utilise directement `node.exe` et n'a pas besoin de `npm`.

#### Étape 2 — Décompresser le dossier du jeu
1. Fais un **Clic droit** sur l'archive `DARTS_PUB_CLUB_Freebox-v12.zip` > **Extraire tout...** (par exemple sur ton Bureau).
2. *Important :* Ouvre bien le vrai dossier décompressé `darts-pub-club` (ne lance pas les scripts depuis l'aperçu interne du fichier `.zip`).

#### Étape 3 — Autoriser la communication PC (Ethernet) ↔ iPhone (Wi-Fi)
Sous Windows 10/11, un PC branché en câble Ethernet sur une box (ex. Freebox) est souvent classé en profil réseau « Public », ce qui bloque l'accès depuis l'iPhone par défaut.
1. Une seule fois : fais un **Clic droit** sur **`Debloquer_PareFeu_Windows.bat`** > **Exécuter en tant qu'administrateur** (puis clique sur **Oui**).
2. Cela ouvre proprement le port local `3000` dans le Pare-feu Windows.

#### Étape 4 — Lancer la soirée et relier l'iPhone
1. Double-clique sur **`Lancer_Darts_Windows.bat`**.
   - Garde la fenêtre noire ouverte en arrière-plan pendant toute ta session.
   - Ton navigateur s'ouvre automatiquement sur `http://localhost:3000`.
2. Vérifie que ton **iPhone est connecté au Wi-Fi principal de ta box** *(pas sur le « Wi-Fi Invité », qui isole les appareils)*.
3. Sur l'écran du PC, clique en haut à droite sur **`📱 Relier iPhone (QR)`**.
4. Vise le **QR Code** avec l'appareil photo de ton iPhone et touche la bannière jaune Safari :
   - Ton iPhone s'ouvre en **Télécommande tactile** (onglets **Joueurs**, **Multi** et **Solo**).
   - L'écran du PC bascule automatiquement en **Mode Grand Écran Spectacle** !

### B. Mode rapide sur Windows SANS téléphone (zéro installation)
- Pas envie d'installer Node.js ni de sortir le téléphone ? Double-clique simplement sur **`Jouer_Direct_Sans_Telephone.html`** dans le dossier : le jeu complet s'ouvre immédiatement dans Chrome ou Edge et se joue à 100 % à la souris.

---

## 🍎 2. Installation sur MAC (macOS)

### A. Mode rapide sur Mac SANS téléphone (Contourne tout blocage Mac / Entreprise)
Si ton Mac bloque les scripts téléchargés (Apple Gatekeeper) ou s'il s'agit d'un **Mac professionnel géré par une entreprise** qui interdit le Terminal ou l'installation de logiciels :
1. Décompresse le fichier `.zip` en double-cliquant dessus dans le Finder.
2. Double-clique directement sur **`Jouer_Direct_Sans_Telephone.html`** (ou *Clic droit > Ouvrir avec > Google Chrome / Safari*).
3. Tout fonctionne immédiatement hors-ligne dans ton navigateur (tous les modes, cible cliquable au trackpad/souris, raccourcis clavier, jukebox musical et animations).

### B. Avec la Télécommande iPhone en Wi-Fi sur un Mac personnel

#### Étape 1 — Installer Node.js (une seule fois)
1. Rends-toi sur **[https://nodejs.org/fr/download](https://nodejs.org/fr/download)**.
2. Télécharge et lance l'**Installateur macOS (`.pkg`)**.

#### Étape 2 — Lancer le serveur local sur le Mac
1. Ouvre le dossier décompressé `darts-pub-club` dans le Finder.
2. Fais un **Clic droit (ou `Ctrl + Clic`)** sur **`Lancer_Darts_Mac.command`** > **Ouvrir**.
   - **Si macOS affiche « Développeur non vérifié » :** ouvre **Réglages Système > Confidentialité et sécurité**, descends tout en bas et clique sur **Ouvrir quand même**.
   - *(Alternative rapide dans l'application Terminal : tape `xattr -dr com.apple.quarantine ` avec un espace à la fin, glisse le dossier `darts-pub-club` dans la fenêtre du Terminal, appuie sur **Entrée**, puis relance `Lancer_Darts_Mac.command`).*
3. Si macOS te demande d'autoriser `node` à accepter les connexions réseau entrantes, clique sur **Autoriser**.
4. Clique sur **`📱 Relier iPhone (QR)`** en haut à droite de l'écran du Mac et scanne le QR Code avec ton iPhone sur le même Wi-Fi.

---

## 📱 3. Astuces iPhone & Dépannage Réseau Local

* **Ajouter l'application en plein écran sur l'iPhone :** une fois la télécommande ouverte dans Safari via le QR Code, touche **Partager** (carré avec flèche vers le haut) > **Sur l'écran d'accueil**.
* **Safari mouline après le scan du QR Code :**
  1. Vérifie sur l'iPhone dans **Réglages > Confidentialité et sécurité > Réseau local** que **Safari** (ou Chrome) est bien autorisé.
  2. Vérifie sur l'ordinateur (sous le QR Code) que l'adresse IP sélectionnée dans le menu déroulant commence bien par **`192.168.1.XX`** ou **`192.168.0.XX`** (et non par une carte virtuelle VPN / WSL / VirtualBox).
  3. Coupe temporairement tout VPN actif sur le PC, le Mac ou l'iPhone.
* **Jouer uniquement sur l'iPhone sans ordinateur :** utilise le fichier **`Jouer_Direct_Mobile.html`** (via l'application gratuite *Documents by Readdle* sur l'App Store, un raccourci iOS, ou en le déposant en 10 secondes sur *tiiny.host*).

---

## 🎮 4. Annexe — Résumé des Modes de Jeu

* **🎯 501 & ⚡ 301 :** Décompte jusqu'à `0` pile. Au choix dans le Salon : **Single Out** (accessible à tous) ou **Double Out** (officiel, il faut finir par un Double ou le Bullseye). Inclut l'**Assistant de Checkout** recalculé à chaque flèche.
* **🦗 Cricket Classique & 🗡️ Cricket Cut-Throat :** Il faut toucher 3 fois les numéros `15` à `20` ainsi que la `Bulle` pour les fermer. Une fois un numéro fermé par toi, toucher ce numéro marque des points tant qu'un adversaire ne l'a pas fermé (en *Classique*, les points sont pour toi ; en *Cut-Throat*, ils s'ajoutent comme pénalité aux adversaires non fermés — le plus petit score gagne).
* **🔪 Killer (Édition Suprême) :**
  * Chaque joueur reçoit une zone dédiée (jamais collée à celle d'un adversaire) : **2 chiffres voisins** en *Facile* (Doubles = x2, Triples = x3) ou **1 seul chiffre** en *Difficile* (1 flèche = 1 vie).
  * **Armement & Fusion :** Tout le monde démarre avec `3` (ou `5`) vies et doit charger `3/3` dans sa zone pour passer *Killer*. Dès ce premier passage, **la barre de vies et la barre de charge fusionnent** : jauge pleine = *Killer* ; perdre une vie fait perdre le statut *Killer* jusqu'à recharge complète *(toucher sa propre zone quand on est déjà Killer au maximum n'enlève aucune vie)*.
  * **Sursis & Options :** Impossible d'être éliminé d'un coup tant qu'il restait au moins 1 cœur allumé : on tombe d'abord à `0 ❤️` (**En Sursis**) et il faut 1 flèche supplémentaire pour éliminer. Options activables à la carte : **Bonus « FINISH HIM ! »** (+1 flèche bonus si mise en sursis sur la 3e flèche), **Mode Équipe / Recrutement** (un joueur éliminé rejoint ton équipe et alterne ses tours avec toi sur ta barre de vie) et **Bombe Bullseye** (-1 ❤️ à tous en mode Facile).
* **🏰 Guerre de Territoire :** Chaque joueur démarre avec un quartier QG sur la cible et ne peut attaquer ou capturer que les **quartiers directement adjacents** à son empire (Simple = 1 dégât/bouclier, Double = 2, Triple = 3) jusqu'à conquérir la majorité de la cible.
* **🎓 Académie Solo (accessible sur PC/Mac ET dans l'onglet `🎓 Solo` du téléphone) :** 4 exercices d'entraînement ciblés — *Checkout Master* (finitions), *Bob's 27* (doubles), *Horloge Turbo* (régularité 1–20 + Bull) et *Objectif Tonne* (scoring sur 10 volées).
