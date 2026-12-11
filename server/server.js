const http = require('http');
const fs = require('fs');
const path = require('path');
const url = require('url');
const crypto = require('crypto');

const PORT = process.env.PORT || 5001;
const PUBLIC_DIR = path.resolve(__dirname, 'public');
const DATA_DIR = path.resolve(__dirname, 'data');
const ORDERS_FILE = path.join(DATA_DIR, 'pos_orders.json');
const KOTS_FILE = path.join(DATA_DIR, 'pos_kots.json');
const VAULT_FILE = path.join(DATA_DIR, 'vault_snapshot.json');
const MAX_BODY_BYTES = 10 * 1024 * 1024; // 10 MB safety limit

if (!fs.existsSync(DATA_DIR)) {
  fs.mkdirSync(DATA_DIR, { recursive: true });
}

const MIME_TYPES = {
  '.html': 'text/html; charset=UTF-8',
  '.js': 'application/javascript; charset=UTF-8',
  '.mjs': 'application/javascript; charset=UTF-8',
  '.json': 'application/json; charset=UTF-8',
  '.css': 'text/css; charset=UTF-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.wasm': 'application/wasm',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.pdf': 'application/pdf',
  '.txt': 'text/plain; charset=UTF-8'
};

// Sliding-window rate limiter per remote IP (burst protection)
const RATE_WINDOW_MS = 1000;
const RATE_MAX_REQUESTS = 240;
const ipHits = new Map();

function isRateLimited(ip) {
  const now = Date.now();
  const entry = ipHits.get(ip);
  if (!entry || now - entry.windowStart > RATE_WINDOW_MS) {
    ipHits.set(ip, { windowStart: now, count: 1 });
    return false;
  }
  entry.count += 1;
  return entry.count > RATE_MAX_REQUESTS;
}

const CSP_HEADER = [
  "default-src 'self'",
  "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' blob:",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob: https://storage.googleapis.com https://images.unsplash.com",
  "font-src 'self' data:",
  "connect-src 'self' https://hotel-varkala-park-pms-default-rtdb.asia-southeast1.firebasedatabase.app https://generativelanguage.googleapis.com https://storage.googleapis.com",
  "frame-src 'self' blob:",
  "object-src 'self' blob:",
  "base-uri 'self'",
  "frame-ancestors 'none'"
].join('; ');

function applySecurityHeaders(req, res) {
  const origin = req.headers.origin;
  if (
    origin &&
    /^https?:\/\/(localhost|127\.0\.0\.1|192\.168\.\d+\.\d+|10\.\d+\.\d+\.\d+)(:\d+)?$/i.test(origin)
  ) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS, PUT, PATCH, DELETE');
  res.setHeader('Access-Control-Allow-Headers', 'X-Requested-With,content-type,Authorization');
  res.setHeader('Content-Security-Policy', CSP_HEADER);
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('Permissions-Policy', 'camera=(), microphone=(), geolocation=()');
  res.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
  res.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
  res.setHeader('X-Permitted-Cross-Domain-Policies', 'none');
  res.setHeader('X-XSS-Protection', '0');
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, proxy-revalidate');
  res.setHeader('Pragma', 'no-cache');
  res.setHeader('Expires', '0');
}

function sanitizeJsonValue(val) {
  if (Array.isArray(val)) return val.map(sanitizeJsonValue);
  if (val && typeof val === 'object') {
    const clean = {};
    for (const [k, v] of Object.entries(val)) {
      if (k === '__proto__' || k === 'constructor' || k === 'prototype') continue;
      clean[k] = sanitizeJsonValue(v);
    }
    return clean;
  }
  return val;
}

function readJsonFile(filePath, fallbackValue) {
  try {
    if (!fs.existsSync(filePath)) return fallbackValue;
    const raw = fs.readFileSync(filePath, 'utf8');
    if (!raw.trim()) return fallbackValue;
    return JSON.parse(raw);
  } catch (_) {
    return fallbackValue;
  }
}

function writeJsonAtomic(filePath, data) {
  const tmpPath = `${filePath}.tmp.${process.pid}.${Date.now()}`;
  fs.writeFileSync(tmpPath, JSON.stringify(data, null, 2), 'utf8');
  fs.renameSync(tmpPath, filePath);
}

function sendJson(res, statusCode, payload) {
  res.writeHead(statusCode, { 'Content-Type': 'application/json; charset=UTF-8' });
  res.end(JSON.stringify(payload));
}

function parseJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on('data', (chunk) => {
      total += chunk.length;
      if (total > MAX_BODY_BYTES) {
        reject(new Error('PAYLOAD_TOO_LARGE'));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      try {
        const raw = Buffer.concat(chunks).toString('utf8');
        if (!raw.trim()) return resolve({});
        resolve(sanitizeJsonValue(JSON.parse(raw)));
      } catch (_) {
        reject(new Error('INVALID_JSON'));
      }
    });
    req.on('error', reject);
  });
}

function upsertById(filePath, incomingItems) {
  const existing = readJsonFile(filePath, []);
  const byId = new Map();
  for (const item of existing) {
    if (item && item.id) byId.set(String(item.id), item);
  }
  for (const item of incomingItems) {
    if (item && item.id) byId.set(String(item.id), item);
  }
  const merged = Array.from(byId.values());
  writeJsonAtomic(filePath, merged);
  return merged;
}

function deleteById(filePath, id) {
  const existing = readJsonFile(filePath, []);
  const next = existing.filter((item) => String(item?.id || '') !== String(id));
  writeJsonAtomic(filePath, next);
  return next.length;
}

async function handleApiRoute(req, res, pathname) {
  try {
    if (req.method === 'GET' && pathname === '/api/health') {
      const orders = readJsonFile(ORDERS_FILE, []);
      const kots = readJsonFile(KOTS_FILE, []);
      const vault = readJsonFile(VAULT_FILE, null);
      return sendJson(res, 200, {
        ok: true,
        mode: 'self-reliant-integrated',
        port: PORT,
        uptimeSec: Math.round(process.uptime()),
        ordersCount: orders.length,
        kotsCount: kots.length,
        vaultSavedAt: vault?.savedAt || null,
        vaultChecksum: vault?.serverChecksum || null
      });
    }

    if (pathname === '/api/orders') {
      if (req.method === 'GET') {
        return sendJson(res, 200, { orders: readJsonFile(ORDERS_FILE, []) });
      }
      if (req.method === 'POST') {
        const body = await parseJsonBody(req);
        if (!body || !body.id) return sendJson(res, 400, { error: 'Missing order id' });
        upsertById(ORDERS_FILE, [body]);
        return sendJson(res, 200, { ok: true });
      }
    }

    if (pathname === '/api/orders/bulk' && req.method === 'POST') {
      const body = await parseJsonBody(req);
      const list = Array.isArray(body.orders) ? body.orders : [];
      upsertById(ORDERS_FILE, list);
      return sendJson(res, 200, { ok: true, count: list.length });
    }

    if (pathname.startsWith('/api/orders/') && req.method === 'DELETE') {
      const id = decodeURIComponent(pathname.slice('/api/orders/'.length));
      deleteById(ORDERS_FILE, id);
      return sendJson(res, 200, { ok: true });
    }

    if (pathname === '/api/kots') {
      if (req.method === 'GET') {
        return sendJson(res, 200, { kots: readJsonFile(KOTS_FILE, []) });
      }
      if (req.method === 'POST') {
        const body = await parseJsonBody(req);
        if (!body || !body.id) return sendJson(res, 400, { error: 'Missing kot id' });
        upsertById(KOTS_FILE, [body]);
        return sendJson(res, 200, { ok: true });
      }
    }

    if (pathname === '/api/kots/bulk' && req.method === 'POST') {
      const body = await parseJsonBody(req);
      const list = Array.isArray(body.kots) ? body.kots : [];
      upsertById(KOTS_FILE, list);
      return sendJson(res, 200, { ok: true, count: list.length });
    }

    if (pathname.startsWith('/api/kots/') && req.method === 'DELETE') {
      const id = decodeURIComponent(pathname.slice('/api/kots/'.length));
      deleteById(KOTS_FILE, id);
      return sendJson(res, 200, { ok: true });
    }

    if (pathname === '/api/vault/snapshot') {
      if (req.method === 'GET') {
        const vault = readJsonFile(VAULT_FILE, null);
        if (!vault) return sendJson(res, 200, { exists: false });
        return sendJson(res, 200, { exists: true, ...vault });
      }
      if (req.method === 'POST') {
        const body = await parseJsonBody(req);
        const serialized = JSON.stringify(body.snapshot || body);
        const serverChecksum = crypto.createHash('sha256').update(serialized).digest('hex');
        const record = {
          savedAt: new Date().toISOString(),
          serverChecksum,
          clientChecksum: body.integrityChecksum || null,
          snapshot: body.snapshot || body
        };
        writeJsonAtomic(VAULT_FILE, record);
        return sendJson(res, 200, {
          ok: true,
          savedAt: record.savedAt,
          serverChecksum
        });
      }
    }

    return sendJson(res, 404, { error: 'API endpoint not found' });
  } catch (err) {
    if (err.message === 'PAYLOAD_TOO_LARGE') {
      return sendJson(res, 413, { error: 'Payload exceeds 10MB limit' });
    }
    if (err.message === 'INVALID_JSON') {
      return sendJson(res, 400, { error: 'Invalid JSON body' });
    }
    return sendJson(res, 500, { error: 'Local storage error' });
  }
}

const server = http.createServer(async (req, res) => {
  applySecurityHeaders(req, res);

  const clientIp = req.socket?.remoteAddress || 'unknown';
  if (isRateLimited(clientIp)) {
    res.writeHead(429, { 'Content-Type': 'text/plain; charset=UTF-8' });
    res.end('429 Too Many Requests');
    return;
  }

  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }

  const parsedUrl = url.parse(req.url || '/');
  let pathname;
  try {
    pathname = decodeURIComponent(parsedUrl.pathname || '/');
  } catch (_) {
    res.writeHead(400, { 'Content-Type': 'text/plain; charset=UTF-8' });
    res.end('400 Bad Request');
    return;
  }

  if (pathname.startsWith('/api/')) {
    await handleApiRoute(req, res, pathname);
    return;
  }

  if (pathname === '/') pathname = '/index.html';

  const normalizedRel = pathname.replace(/^\/+/, '');
  let filePath = path.resolve(PUBLIC_DIR, normalizedRel);
  if (filePath !== PUBLIC_DIR && !filePath.startsWith(PUBLIC_DIR + path.sep)) {
    res.writeHead(403, { 'Content-Type': 'text/plain; charset=UTF-8' });
    res.end('403 Forbidden');
    return;
  }

  fs.stat(filePath, (err, stats) => {
    if (err || !stats.isFile()) {
      // SPA fallback to index.html
      filePath = path.join(PUBLIC_DIR, 'index.html');
    }

    const ext = path.extname(filePath).toLowerCase();
    const contentType = MIME_TYPES[ext] || 'application/octet-stream';

    fs.readFile(filePath, (readErr, content) => {
      if (readErr) {
        res.writeHead(500, { 'Content-Type': 'text/plain; charset=UTF-8' });
        res.end('500 Server Internal Error');
        return;
      }
      res.writeHead(200, {
        'Content-Type': contentType,
        'Cache-Control': 'no-cache, no-store, must-revalidate'
      });
      res.end(content);
    });
  });
});

server.listen(PORT, '0.0.0.0', () => {
  console.log('=======================================================');
  console.log('  Hotel Varkala Park PMS + POS - Self-Reliant Server');
  console.log('  Running on: http://localhost:' + PORT);
  console.log('  Local Disk Persistence: ' + DATA_DIR);
  console.log('  Cloud Sync Isolation: /test_env_integrated');
  console.log('  Security: CSP, Traversal guard, LAN CORS, Rate limit');
  console.log('=======================================================');
});
