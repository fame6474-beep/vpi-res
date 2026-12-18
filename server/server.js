const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');
const url = require('url');
const crypto = require('crypto');

// Load local .env next to server.js if present (never overrides explicit env vars)
(() => {
  try {
    const envPath = path.join(__dirname, '.env');
    if (fs.existsSync(envPath)) {
      const lines = fs.readFileSync(envPath, 'utf8').split(/\r?\n/);
      for (const line of lines) {
        const trimmed = line.trim();
        if (!trimmed || trimmed.startsWith('#')) continue;
        const eq = trimmed.indexOf('=');
        if (eq <= 0) continue;
        const k = trimmed.slice(0, eq).trim();
        let v = trimmed.slice(eq + 1).trim();
        if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) {
          v = v.slice(1, -1);
        }
        if (k && !(k in process.env)) {
          process.env[k] = v;
        }
      }
    }
  } catch (_) {}
})();

const PORT = process.env.PORT || 5001;
const HOST = process.env.HOST || '127.0.0.1';
const LOCAL_API_TOKEN = process.env.LOCAL_API_TOKEN || '';
const PUBLIC_DIR = (() => {
  const preferred = path.resolve(__dirname, 'public');
  if (fs.existsSync(preferred)) return preferred;
  return path.resolve(__dirname, '../build/web');
})();
const DATA_DIR = path.resolve(__dirname, 'data');
const ORDERS_FILE = path.join(DATA_DIR, 'pos_orders.json');
const KOTS_FILE = path.join(DATA_DIR, 'pos_kots.json');
const VAULT_FILE = path.join(DATA_DIR, 'vault_snapshot.json');
const OTA_SYNC_FILE = path.join(DATA_DIR, 'ota_sync.json');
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

const ipCleanupTimer = setInterval(() => {
  const now = Date.now();
  for (const [ip, entry] of ipHits.entries()) {
    if (now - entry.windowStart > RATE_WINDOW_MS * 10) {
      ipHits.delete(ip);
    }
  }
}, 60 * 1000);
ipCleanupTimer.unref();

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

function isLoopbackIp(ip) {
  if (!ip) return false;
  return ip === '127.0.0.1' || ip === '::1' || ip === '::ffff:127.0.0.1';
}

function isAuthorizedApiRequest(req) {
  if (LOCAL_API_TOKEN) {
    const auth = String(req.headers.authorization || '');
    if (!auth.startsWith('Bearer ')) return false;
    const provided = auth.slice('Bearer '.length).trim();
    const expectedHash = crypto.createHash('sha256').update(LOCAL_API_TOKEN).digest();
    const providedHash = crypto.createHash('sha256').update(provided).digest();
    return crypto.timingSafeEqual(expectedHash, providedHash);
  }
  return isLoopbackIp(req.socket?.remoteAddress);
}

const CSP_HEADER = [
  "default-src 'self'",
  "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' blob: https://www.gstatic.com",
  "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com",
  "img-src 'self' data: blob: https://storage.googleapis.com https://images.unsplash.com",
  "font-src 'self' data: https://fonts.gstatic.com",
  "media-src 'self' blob:",
  "connect-src 'self' data: blob: https://www.gstatic.com https://fonts.gstatic.com https://images.unsplash.com https://hotel-varkala-park-pms-default-rtdb.asia-southeast1.firebasedatabase.app https://generativelanguage.googleapis.com https://storage.googleapis.com https://identitytoolkit.googleapis.com https://securetoken.googleapis.com",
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
  res.setHeader('Permissions-Policy', 'camera=(self), microphone=(), geolocation=()');
  res.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
  res.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
  res.setHeader('X-Permitted-Cross-Domain-Policies', 'none');
  res.setHeader('X-XSS-Protection', '0');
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
  const tmpPath = `${filePath}.tmp.${process.pid}.${crypto.randomUUID()}`;
  fs.writeFileSync(tmpPath, JSON.stringify(data, null, 2), 'utf8');
  fs.renameSync(tmpPath, filePath);
}

function sendJson(res, statusCode, payload) {
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=UTF-8',
    'Cache-Control': 'no-store, no-cache, must-revalidate'
  });
  res.end(JSON.stringify(payload));
}

function parseJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    let tooLarge = false;
    req.on('data', (chunk) => {
      if (tooLarge) return;
      total += chunk.length;
      if (total > MAX_BODY_BYTES) {
        tooLarge = true;
        chunks.length = 0;
        req.resume();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      if (tooLarge) {
        reject(new Error('PAYLOAD_TOO_LARGE'));
        return;
      }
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

function postGeminiModel(model, apiKey, serialized) {
  return new Promise((resolve, reject) => {
    const req = https.request(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json; charset=UTF-8',
          'Content-Length': Buffer.byteLength(serialized),
          'x-goog-api-key': apiKey
        },
        timeout: 45000
      },
      (upstreamRes) => {
        const chunks = [];
        upstreamRes.on('data', (c) => chunks.push(c));
        upstreamRes.on('end', () => {
          const text = Buffer.concat(chunks).toString('utf8');
          let parsed = null;
          try {
            parsed = JSON.parse(text);
          } catch (_) {
            parsed = { raw: text };
          }
          resolve({ statusCode: upstreamRes.statusCode || 502, body: parsed });
        });
      }
    );
    req.on('timeout', () => req.destroy(new Error('GEMINI_TIMEOUT')));
    req.on('error', reject);
    req.write(serialized);
    req.end();
  });
}

async function forwardGeminiRequest(apiKey, payload) {
  const serialized = JSON.stringify(payload);
  const models = ['gemini-3.5-flash-lite', 'gemini-2.5-flash'];
  let last = { statusCode: 502, body: { error: 'Upstream Gemini request failed' } };
  for (const model of models) {
    last = await postGeminiModel(model, apiKey, serialized);
    if (last.statusCode !== 404) return last;
  }
  return last;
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

function isSafeExternalIcalUrl(rawUrl) {
  let parsed;
  try {
    parsed = new URL(String(rawUrl || '').trim());
  } catch (_) {
    return null;
  }
  if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') return null;
  const host = parsed.hostname.toLowerCase();
  if (
    !host ||
    host === 'localhost' ||
    host.endsWith('.local') ||
    host === '::1' ||
    /^127\./.test(host) ||
    /^10\./.test(host) ||
    /^192\.168\./.test(host) ||
    /^169\.254\./.test(host) ||
    /^172\.(1[6-9]|2\d|3[01])\./.test(host) ||
    /^0\./.test(host)
  ) {
    return null;
  }
  return parsed.toString();
}

function escapeIcalText(value) {
  return String(value || '')
    .replace(/\\/g, '\\\\')
    .replace(/;/g, '\\;')
    .replace(/,/g, '\\,')
    .replace(/\r?\n/g, '\\n');
}

function buildIcalFeed(channelSlug) {
  const vault = readJsonFile(VAULT_FILE, null);
  const rawReservations = vault?.snapshot?.reservations;
  const reservations = Array.isArray(rawReservations)
    ? rawReservations
    : (rawReservations && typeof rawReservations === 'object' ? Object.values(rawReservations) : []);

  const now = new Date();
  const pad = (n) => String(n).padStart(2, '0');
  const nowStamp = `${now.getUTCFullYear()}${pad(now.getUTCMonth() + 1)}${pad(now.getUTCDate())}T${pad(now.getUTCHours())}${pad(now.getUTCMinutes())}${pad(now.getUTCSeconds())}Z`;
  const cleanChannel = String(channelSlug || 'direct').replace(/[^a-zA-Z0-9_-]/g, '');

  const lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Hotel Varkala Park International//PMS Channel Manager//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    `X-WR-CALNAME:Varkala Park - ${cleanChannel.toUpperCase()} Calendar`,
    'X-WR-TIMEZONE:Asia/Kolkata',
  ];

  let count = 0;
  for (const r of reservations) {
    if (!r || String(r.status || '').toUpperCase() === 'CANCELLED') continue;
    const checkIn = String(r.checkInDate || '').replace(/[^0-9]/g, '');
    const checkOut = String(r.checkOutDate || '').replace(/[^0-9]/g, '');
    if (checkIn.length !== 8 || checkOut.length !== 8) continue;
    const uid = escapeIcalText(`${r.id || r.reservationNumber || count}@varkalapark.com`);
    const summary = escapeIcalText(`Reserved - Room ${r.roomNumber || '-'} (${r.guestName || 'Guest'})`);
    const desc = escapeIcalText(`Booking Ref: ${r.reservationNumber || '-'} | Status: ${r.status || 'CONFIRMED'} | Channel: ${r.channelName || 'Direct'}`);
    lines.push(
      'BEGIN:VEVENT',
      `UID:${uid}`,
      `DTSTAMP:${nowStamp}`,
      `DTSTART;VALUE=DATE:${checkIn}`,
      `DTEND;VALUE=DATE:${checkOut}`,
      `SUMMARY:${summary}`,
      `DESCRIPTION:${desc}`,
      'STATUS:CONFIRMED',
      'END:VEVENT'
    );
    count++;
  }
  lines.push('END:VCALENDAR');
  return { content: lines.join('\r\n') + '\r\n', count };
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
        geminiConfigured: Boolean((process.env.GEMINI_API_KEY || '').trim()),
        vaultSavedAt: vault?.savedAt || null,
        vaultChecksum: vault?.serverChecksum || null
      });
    }

    if (!isAuthorizedApiRequest(req)) {
      return sendJson(res, 403, { error: 'Forbidden: loopback or valid bearer token required' });
    }

    if (req.method === 'GET' && /^\/api\/ical\/[a-zA-Z0-9_-]+\.ics$/.test(pathname)) {
      const slug = pathname.slice('/api/ical/'.length, -4);
      const feed = buildIcalFeed(slug);
      res.writeHead(200, {
        'Content-Type': 'text/calendar; charset=utf-8',
        'Content-Disposition': `attachment; filename="varkala_park_${slug.toLowerCase()}.ics"`,
        'Cache-Control': 'no-cache, no-store, must-revalidate',
      });
      res.end(feed.content);
      return;
    }

    if (pathname === '/api/ota/sync') {
      if (req.method === 'GET') {
        const state = readJsonFile(OTA_SYNC_FILE, {});
        return sendJson(res, 200, {
          ok: true,
          bridge: 'local-ota-bridge',
          channels: state,
        });
      }
      if (req.method === 'POST') {
        const started = Date.now();
        const body = await parseJsonBody(req);
        const channelCode = String(body.channelCode || body.code || 'OTA').toUpperCase();
        const slug = channelCode.toLowerCase().replace(/[^a-z0-9_-]/g, '');
        const feed = buildIcalFeed(slug);
        const syncedAt = new Date().toISOString();
        const latencyMs = Math.max(1, Date.now() - started);
        const state = readJsonFile(OTA_SYNC_FILE, {});
        state[channelCode] = {
          channelId: body.channelId || null,
          channelCode,
          hotelId: body.hotelId || null,
          icalImportUrl: body.icalImportUrl || null,
          exportedFeedUrl: `/api/ical/${slug}.ics`,
          exportedEvents: feed.count,
          syncedAt,
          latencyMs,
          status: 'CONNECTED',
        };
        writeJsonAtomic(OTA_SYNC_FILE, state);
        return sendJson(res, 200, {
          ok: true,
          status: 'CONNECTED',
          channelCode,
          syncedAt,
          latencyMs,
          exportedFeedUrl: `/api/ical/${slug}.ics`,
          exportedEvents: feed.count,
        });
      }
    }

    if (pathname === '/api/ota/fetch-ical' && req.method === 'POST') {
      const body = await parseJsonBody(req);
      const safeUrl = isSafeExternalIcalUrl(body.url);
      if (!safeUrl) {
        return sendJson(res, 400, {
          ok: false,
          error: 'Invalid or disallowed iCal URL. Provide a public https:// .ics feed URL from Agoda/OTA.'
        });
      }
      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), 12000);
      try {
        const upstream = await fetch(safeUrl, {
          method: 'GET',
          headers: {
            'User-Agent': 'VarkalaParkPMS-ChannelSync/1.0',
            Accept: 'text/calendar, text/plain, */*'
          },
          signal: ctrl.signal
        });
        const text = await upstream.text();
        if (!upstream.ok) {
          return sendJson(res, 502, {
            ok: false,
            error: `OTA server returned HTTP ${upstream.status}. Verify your Agoda iCal link is public/valid.`
          });
        }
        if (Buffer.byteLength(text, 'utf8') > 2 * 1024 * 1024) {
          return sendJson(res, 413, { ok: false, error: 'iCal feed exceeds 2 MB limit.' });
        }
        if (!text.includes('BEGIN:VCALENDAR')) {
          return sendJson(res, 422, {
            ok: false,
            error: 'URL did not return a valid iCal (.ics) calendar feed (missing BEGIN:VCALENDAR).'
          });
        }
        return sendJson(res, 200, {
          ok: true,
          url: safeUrl,
          bytes: Buffer.byteLength(text, 'utf8'),
          ics: text
        });
      } catch (e) {
        return sendJson(res, 502, {
          ok: false,
          error: `Could not reach Agoda/OTA feed: ${e.message || e}`
        });
      } finally {
        clearTimeout(timer);
      }
    }

    if (pathname === '/api/gemini/scan-inventory' && req.method === 'POST') {
      const apiKey = (process.env.GEMINI_API_KEY || '').trim();
      if (!apiKey) {
        return sendJson(res, 503, {
          error: 'GEMINI_API_KEY is not configured on the local server.'
        });
      }
      const body = await parseJsonBody(req);
      const payload = {
        contents: body.contents || [],
        ...(body.generationConfig ? { generationConfig: body.generationConfig } : {})
      };
      const upstream = await forwardGeminiRequest(apiKey, payload);
      return sendJson(res, upstream.statusCode, upstream.body);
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
    if (err.message === 'GEMINI_TIMEOUT') {
      return sendJson(res, 504, { error: 'Gemini upstream request timed out' });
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
    const baseName = path.basename(filePath);
    const contentType = MIME_TYPES[ext] || 'application/octet-stream';
    const cacheHeader =
      ext === '.html' ||
      baseName === 'flutter_bootstrap.js' ||
      baseName === 'main.dart.js' ||
      baseName === 'version.json' ||
      baseName === 'flutter_service_worker.js'
        ? 'no-cache, no-store, must-revalidate'
        : 'public, max-age=86400';

    fs.readFile(filePath, (readErr, content) => {
      if (readErr) {
        res.writeHead(500, { 'Content-Type': 'text/plain; charset=UTF-8' });
        res.end('500 Server Internal Error');
        return;
      }
      res.writeHead(200, {
        'Content-Type': contentType,
        'Cache-Control': cacheHeader
      });
      res.end(content);
    });
  });
});

server.listen(PORT, HOST, () => {
  console.log('=======================================================');
  console.log('  Hotel Varkala Park PMS + POS - Self-Reliant Server');
  console.log(`  Running on: http://${HOST}:${PORT}`);
  console.log('  Public Dir: ' + PUBLIC_DIR);
  console.log('  Local Disk Persistence: ' + DATA_DIR);
  console.log('  Cloud Sync Isolation: /test_env_integrated');
  console.log('  Security: CSP, Loopback/Token API guard, Rate limit');
  console.log('=======================================================');
});
