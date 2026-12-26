/**
 * DARTS PUB CLUB v2 - Serveur Local Freebox (PC Windows Ethernet + iPhone Wi-Fi)
 * Zéro dépendance externe : fonctionne directement avec Node.js standard !
 */

const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { exec } = require('child_process');

const DEFAULT_PORT = parseInt(process.env.PORT || '3000', 10);
let ACTIVE_PORT = DEFAULT_PORT;

// --- 1. Détection intelligente des adresses IP locales (priorité Ethernet Freebox 192.168.1.x / 192.168.0.x) ---
function getLocalIPs() {
  const interfaces = os.networkInterfaces();
  const candidates = [];
  const virtualRegex = /(vbox|virtual|vmware|docker|wsl|hyper-v|vethernet|hamachi|tailscale|zerotier|utun|awdl|llw|bridge|loopback)/i;

  for (const [name, addrs] of Object.entries(interfaces)) {
    if (!addrs) continue;
    for (const addr of addrs) {
      const isIPv4 = addr.family === 'IPv4' || addr.family === 4;
      if (!isIPv4 || addr.internal) continue;
      if (addr.address.startsWith('169.254.')) continue;

      let priority = 10;
      const isEthernet = /(ethernet|eth|en0|lan|connexion au r)/i.test(name);
      if (virtualRegex.test(name)) {
        priority = 90;
      } else if (addr.address.startsWith('192.168.1.')) {
        priority = isEthernet ? 1 : 2; // Plage par défaut Freebox (priorité câble Ethernet)
      } else if (addr.address.startsWith('192.168.0.')) {
        priority = isEthernet ? 3 : 4;
      } else if (addr.address.startsWith('192.168.')) {
        priority = 5;
      } else if (addr.address.startsWith('10.')) {
        priority = 6;
      }

      candidates.push({ name, address: addr.address, priority });
    }
  }

  candidates.sort((a, b) => a.priority - b.priority);
  if (candidates.length === 0) {
    candidates.push({ name: 'Localhost', address: '127.0.0.1', priority: 99 });
  }
  return candidates;
}

// --- 2. Générateur QR Code SVG 100% hors-ligne (Byte mode, ECC Level L, Versions 1 à 6) ---
const QR_VERSIONS_L = {
  1: [21, 19, 7, 1, []],
  2: [25, 34, 10, 1, [6, 18]],
  3: [29, 55, 15, 1, [6, 22]],
  4: [33, 80, 20, 1, [6, 26]],
  5: [37, 108, 26, 1, [6, 30]],
  6: [41, 136, 18, 2, [6, 34]]
};

function makeGF() {
  const exp = new Array(512).fill(0);
  const log = new Array(256).fill(0);
  let x = 1;
  for (let i = 0; i < 255; i++) {
    exp[i] = x;
    exp[i + 255] = x;
    log[x] = i;
    x <<= 1;
    if (x & 0x100) x ^= 0x11d;
  }
  return { exp, log };
}

function gfMul(x, y, exp, log) {
  if (x === 0 || y === 0) return 0;
  return exp[(log[x] + log[y]) % 255];
}

function rsEncode(data, nsym, exp, log) {
  let g = [1];
  for (let i = 0; i < nsym; i++) {
    const ng = new Array(g.length + 1).fill(0);
    const root = exp[i];
    for (let j = 0; j < g.length; j++) {
      ng[j] ^= g[j];
      ng[j + 1] ^= gfMul(g[j], root, exp, log);
    }
    g = ng;
  }
  const res = data.concat(new Array(nsym).fill(0));
  for (let i = 0; i < data.length; i++) {
    const coef = res[i];
    if (coef !== 0) {
      for (let j = 1; j < g.length; j++) {
        res[i + j] ^= gfMul(g[j], coef, exp, log);
      }
    }
  }
  return res.slice(data.length);
}

function generateQRSvg(text) {
  const raw = Array.from(Buffer.from(text, 'utf8'));
  let ver = 1;
  while (ver <= 6) {
    if (raw.length + 2 <= QR_VERSIONS_L[ver][1]) break;
    ver++;
  }
  if (ver > 6) throw new Error('Texte QR trop long');
  const [size, cap, eccLen, blocks, align] = QR_VERSIONS_L[ver];
  const { exp, log } = makeGF();

  const bits = [0, 1, 0, 0];
  for (let i = 7; i >= 0; i--) bits.push((raw.length >> i) & 1);
  for (const b of raw) {
    for (let i = 7; i >= 0; i--) bits.push((b >> i) & 1);
  }
  const term = Math.min(4, cap * 8 - bits.length);
  for (let i = 0; i < term; i++) bits.push(0);
  while (bits.length % 8 !== 0) bits.push(0);

  const codewords = [];
  for (let i = 0; i < bits.length; i += 8) {
    let val = 0;
    for (let j = 0; j < 8; j++) val = (val << 1) | bits[i + j];
    codewords.push(val);
  }
  const pads = [0xec, 0x11];
  let pidx = 0;
  while (codewords.length < cap) {
    codewords.push(pads[pidx % 2]);
    pidx++;
  }

  const blockSize = Math.floor(cap / blocks);
  const dataBlocks = [];
  const eccBlocks = [];
  for (let b = 0; b < blocks; b++) {
    const db = codewords.slice(b * blockSize, (b + 1) * blockSize);
    dataBlocks.push(db);
    eccBlocks.push(rsEncode(db, eccLen, exp, log));
  }

  const finalBytes = [];
  for (let i = 0; i < blockSize; i++) {
    for (let b = 0; b < blocks; b++) finalBytes.push(dataBlocks[b][i]);
  }
  for (let i = 0; i < eccLen; i++) {
    for (let b = 0; b < blocks; b++) finalBytes.push(eccBlocks[b][i]);
  }

  const grid = Array.from({ length: size }, () => new Array(size).fill(0));
  const isFunc = Array.from({ length: size }, () => new Array(size).fill(false));

  function setFunc(r, c, val) {
    if (r >= 0 && r < size && c >= 0 && c < size) {
      grid[r][c] = val ? 1 : 0;
      isFunc[r][c] = true;
    }
  }

  function drawFinder(r0, c0) {
    for (let dr = -1; dr <= 7; dr++) {
      for (let dc = -1; dc <= 7; dc++) {
        const r = r0 + dr, c = c0 + dc;
        if (r >= 0 && r < size && c >= 0 && c < size) {
          const inOuter = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
          const border = dr === 0 || dr === 6 || dc === 0 || dc === 6;
          const center = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4;
          setFunc(r, c, inOuter && (border || center));
        }
      }
    }
  }

  drawFinder(0, 0);
  drawFinder(0, size - 7);
  drawFinder(size - 7, 0);

  for (const ar of align) {
    for (const ac of align) {
      if ((ar === 6 && ac === 6) || (ar === 6 && ac === size - 7) || (ar === size - 7 && ac === 6)) continue;
      for (let dr = -2; dr <= 2; dr++) {
        for (let dc = -2; dc <= 2; dc++) {
          setFunc(ar + dr, ac + dc, Math.abs(dr) === 2 || Math.abs(dc) === 2 || (dr === 0 && dc === 0));
        }
      }
    }
  }

  for (let i = 8; i < size - 8; i++) {
    setFunc(6, i, i % 2 === 0);
    setFunc(i, 6, i % 2 === 0);
  }

  setFunc(size - 8, 8, true);
  for (let i = 0; i < 9; i++) {
    if (!isFunc[8][i]) setFunc(8, i, false);
    if (!isFunc[i][8]) setFunc(i, 8, false);
  }
  for (let i = 0; i < 8; i++) {
    if (!isFunc[8][size - 1 - i]) setFunc(8, size - 1 - i, false);
    if (!isFunc[size - 1 - i][8]) setFunc(size - 1 - i, 8, false);
  }

  const allBits = [];
  for (const byte of finalBytes) {
    for (let i = 7; i >= 0; i--) allBits.push((byte >> i) & 1);
  }

  let bitIdx = 0;
  let up = true;
  let col = size - 1;
  while (col > 0) {
    if (col === 6) col--;
    for (let step = 0; step < size; step++) {
      const r = up ? size - 1 - step : step;
      for (const dc of [0, -1]) {
        const c = col + dc;
        if (!isFunc[r][c]) {
          let b = bitIdx < allBits.length ? allBits[bitIdx] : 0;
          bitIdx++;
          if ((r + c) % 2 === 0) b ^= 1;
          grid[r][c] = b;
        }
      }
    }
    up = !up;
    col -= 2;
  }

  const fmtData = (0b01 << 3) | 0b000;
  let rem = fmtData << 10;
  for (let i = 14; i >= 10; i--) {
    if ((rem >> i) & 1) rem ^= 0x537 << (i - 10);
  }
  const fmt = ((fmtData << 10) | rem) ^ 0x5412;

  const tlCoords = [
    [8,0],[8,1],[8,2],[8,3],[8,4],[8,5],[8,7],[8,8],
    [7,8],[5,8],[4,8],[3,8],[2,8],[1,8],[0,8]
  ];
  for (let i = 0; i < tlCoords.length; i++) {
    const [r, c] = tlCoords[i];
    grid[r][c] = (fmt >> (14 - i)) & 1;
  }
  for (let i = 0; i < 7; i++) grid[size - 1 - i][8] = (fmt >> (14 - i)) & 1;
  for (let i = 7; i < 15; i++) grid[8][size - 15 + i] = (fmt >> (14 - i)) & 1;

  const margin = 3;
  const total = size + margin * 2;
  let rects = '';
  for (let r = 0; r < size; r++) {
    for (let c = 0; c < size; c++) {
      if (grid[r][c]) {
        rects += `<rect x="${c + margin}" y="${r + margin}" width="1" height="1" fill="#18120B"/>`;
      }
    }
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${total} ${total}" shape-rendering="crispEdges"><rect width="${total}" height="${total}" rx="2" fill="#FFFDF7"/>${rects}</svg>`;
}

// --- 3. Gestion des Salons Temps Réel (SSE + POST) ---
const rooms = new Map();
let defaultRoomCode = String(Math.floor(1000 + Math.random() * 9000));

function getOrCreateRoom(code) {
  const clean = String(code || defaultRoomCode).trim();
  if (!rooms.has(clean)) {
    rooms.set(clean, {
      code: clean,
      state: null,
      clients: new Set(),
      updatedAt: Date.now()
    });
  }
  return rooms.get(clean);
}

function countRemotes(room) {
  let n = 0;
  for (const c of room.clients) {
    if (c.role === 'remote') n++;
  }
  return n;
}

function broadcastToRoom(room, eventType, payload, excludeClientId = null) {
  const msg = `data: ${JSON.stringify({
    type: eventType,
    payload,
    remotesCount: countRemotes(room),
    ts: Date.now()
  })}\n\n`;
  for (const client of room.clients) {
    if (excludeClientId && client.clientId === excludeClientId) continue;
    try {
      client.res.write(msg);
    } catch (e) {
      room.clients.delete(client);
    }
  }
}

setInterval(() => {
  for (const room of rooms.values()) {
    for (const client of room.clients) {
      try {
        client.res.write(': ping\n\n');
      } catch (e) {
        room.clients.delete(client);
      }
    }
  }
}, 20000);

// --- 4. Serveur HTTP ---
const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon'
};

const server = http.createServer((req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    return res.end();
  }

  const parsedUrl = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const pathname = parsedUrl.pathname;

  if (pathname === '/api/info' && req.method === 'GET') {
    const ips = getLocalIPs();
    const room = parsedUrl.searchParams.get('room') || defaultRoomCode;
    const selectedIp = parsedUrl.searchParams.get('ip') || ips[0].address;
    const hostname = os.hostname();
    const remoteUrl = `http://${selectedIp}:${ACTIVE_PORT}/?role=remote&room=${room}`;
    let qrSvg = '';
    try {
      qrSvg = generateQRSvg(remoteUrl);
    } catch (e) {
      qrSvg = '';
    }
    res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
    return res.end(JSON.stringify({
      app: 'darts-pub-club',
      engine: 'nodejs',
      port: ACTIVE_PORT,
      defaultRoom: defaultRoomCode,
      room,
      ips,
      selectedIp,
      hostname,
      remoteUrl,
      qrSvg,
      remotesCount: countRemotes(getOrCreateRoom(room))
    }));
  }

  if (pathname === '/api/events' && req.method === 'GET') {
    const roomCode = parsedUrl.searchParams.get('room') || defaultRoomCode;
    const role = parsedUrl.searchParams.get('role') || 'host';
    const clientId = parsedUrl.searchParams.get('clientId') || Math.random().toString(36).slice(2);
    const room = getOrCreateRoom(roomCode);

    res.writeHead(200, {
      'Content-Type': 'text/event-stream; charset=utf-8',
      'Cache-Control': 'no-cache, no-transform',
      'Connection': 'keep-alive',
      'X-Accel-Buffering': 'no'
    });

    const clientObj = { res, role, clientId };
    room.clients.add(clientObj);

    res.write(`data: ${JSON.stringify({
      type: 'INIT',
      payload: room.state,
      room: roomCode,
      remotesCount: countRemotes(room)
    })}\n\n`);

    broadcastToRoom(room, 'PRESENCE', { role, event: 'joined' }, clientId);

    req.on('close', () => {
      room.clients.delete(clientObj);
      broadcastToRoom(room, 'PRESENCE', { role, event: 'left' });
    });
    return;
  }

  if (pathname === '/api/message' && req.method === 'POST') {
    let body = '';
    req.on('data', chunk => {
      body += chunk;
      if (body.length > 10 * 1024 * 1024) req.destroy();
    });
    req.on('end', () => {
      try {
        const data = JSON.parse(body || '{}');
        const roomCode = data.room || defaultRoomCode;
        const room = getOrCreateRoom(roomCode);

        if (data.type === 'STATE_SYNC') {
          room.state = data.payload;
          room.updatedAt = Date.now();
          broadcastToRoom(room, 'STATE_SYNC', data.payload, data.clientId);
        } else if (data.type === 'REMOTE_ACTION') {
          broadcastToRoom(room, 'REMOTE_ACTION', data.payload, data.clientId);
        }

        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ ok: true, remotesCount: countRemotes(room) }));
      } catch (err) {
        res.writeHead(400, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ ok: false, error: err.message }));
      }
    });
    return;
  }

  let filePath = pathname === '/' ? '/index.html' : pathname;
  const safePath = path.normalize(filePath).replace(/^(\.\.[\/\\])+/, '');
  const absPath = path.join(__dirname, 'public', safePath);

  fs.readFile(absPath, (err, content) => {
    if (err) {
      fs.readFile(path.join(__dirname, 'public', 'index.html'), (err2, fallback) => {
        if (err2) {
          res.writeHead(404);
          return res.end('Fichier introuvable');
        }
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(fallback);
      });
      return;
    }
    const ext = path.extname(absPath).toLowerCase();
    res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
    res.end(content);
  });
});

function openBrowserCrossPlatform(url) {
  if (process.env.NO_OPEN) return;
  const platform = process.platform;
  if (platform === 'win32') exec(`start "" "${url}"`);
  else if (platform === 'darwin') exec(`open "${url}"`);
  else exec(`xdg-open "${url}"`);
}

function checkAlreadyRunning(port, cb) {
  const req = http.get({ host: '127.0.0.1', port, path: '/api/info', timeout: 550 }, (res) => {
    if (res.statusCode !== 200) return cb(null);
    let raw = '';
    res.on('data', c => raw += c);
    res.on('end', () => {
      try {
        const info = JSON.parse(raw);
        if (info && info.defaultRoom && info.qrSvg !== undefined) return cb(info);
      } catch (e) {}
      cb(null);
    });
  });
  req.on('error', () => cb(null));
  req.on('timeout', () => { req.destroy(); cb(null); });
}

function tryListen(portCandidate, maxPort) {
  server.once('error', (err) => {
    if ((err.code === 'EADDRINUSE' || err.code === 'EACCES') && portCandidate < maxPort) {
      tryListen(portCandidate + 1, maxPort);
    } else {
      console.error('❌ Impossible d\'ouvrir un port local :', err.message);
      process.exit(1);
    }
  });

  server.listen(portCandidate, '0.0.0.0', () => {
    ACTIVE_PORT = portCandidate;
    const ips = getLocalIPs();
    const mainIp = ips[0].address;
    const hostUrl = `http://localhost:${ACTIVE_PORT}/?role=host&room=${defaultRoomCode}`;
    const iphoneUrl = `http://${mainIp}:${ACTIVE_PORT}/?role=remote&room=${defaultRoomCode}`;

    console.log('\n============================================================');
    console.log('   🎯 DARTS PUB CLUB v16 - SERVEUR WI-FI ACTIF (NODE.JS)');
    console.log('============================================================');
    console.log(` 🖥️  Grand Écran Ordinateur     : ${hostUrl}`);
    console.log(` 📱 Télécommande iPhone/Mobile : ${iphoneUrl}`);
    console.log(` 🔑 Code Salon actif           : ${defaultRoomCode}`);
    console.log('------------------------------------------------------------');
    console.log(' 💡 Scanne le QR Code à l\'écran avec ton téléphone en Wi-Fi.');
    console.log('    (Garde cette fenêtre ouverte pendant la partie)');
    console.log('============================================================\n');

    openBrowserCrossPlatform(hostUrl);
  });
}

checkAlreadyRunning(DEFAULT_PORT, (existing) => {
  if (existing) {
    const url = `http://localhost:${DEFAULT_PORT}/?role=host&room=${existing.defaultRoom}`;
    console.log(`🎯 Darts Pub Club est déjà actif ! Réouverture de ${url} ...`);
    openBrowserCrossPlatform(url);
    setTimeout(() => process.exit(0), 300);
    return;
  }
  tryListen(DEFAULT_PORT, DEFAULT_PORT + 10);
});
