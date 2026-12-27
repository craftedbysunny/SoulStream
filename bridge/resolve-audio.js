import http from 'node:http';
import { Innertube } from 'youtubei.js';

const PORT = Number(process.env.PORT ?? 8770);
const HOST = process.env.HOST ?? '0.0.0.0';
const CLIENTS = ['YTMUSIC', 'WEB', 'ANDROID'];
const TTL_MS = 5 * 60 * 1000;
const MAX_ENTRIES = 64;
const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;

const cache = new Map();
let yt = null;
let creating = null;

function session() {
  if (yt) return Promise.resolve(yt);
  if (!creating) {
    creating = Innertube.create({ retrieve_player: true, generate_session_locally: true })
      .then((instance) => (yt = instance))
      .finally(() => (creating = null));
  }
  return creating;
}

function remember(key, entry) {
  if (cache.size >= MAX_ENTRIES) cache.delete(cache.keys().next().value);
  cache.set(key, entry);
}

async function resolveAudio(videoId, low) {
  const key = `${videoId}:${low ? 'low' : 'high'}`;
  const hit = cache.get(key);
  if (hit && hit.expires > Date.now()) return hit;
  cache.delete(key);

  const innertube = await session();
  let last = null;

  for (const client of CLIENTS) {
    try {
      const info = await innertube.getInfo(videoId, { client });
      if (info.playability_status?.status !== 'OK') {
        last = new Error(`playability ${info.playability_status?.status}`);
        continue;
      }
      const format = info.chooseFormat({
        type: 'audio',
        quality: low ? 'bestefficiency' : 'best',
      });
      const url = await format.decipher(innertube.session.player);
      const parsed = new URL(url);
      if (parsed.protocol !== 'https:' || !parsed.hostname.endsWith('.googlevideo.com')) {
        last = new Error('non-googlevideo host');
        continue;
      }
      const serverExpiry = info.streaming_data?.expires?.getTime?.();
      const entry = {
        url,
        mimeType: format.mime_type,
        bitrate: format.average_bitrate ?? format.bitrate ?? null,
        itag: format.itag,
        expires: Math.min(Date.now() + TTL_MS, serverExpiry ?? Infinity),
      };
      if (entry.expires <= Date.now()) continue;
      remember(key, entry);
      return entry;
    } catch (error) {
      last = error;
    }
  }
  throw last ?? new Error('no audio format');
}

http.createServer(async (req, res) => {
  const send = (code, body) => {
    const payload = JSON.stringify(body);
    res.writeHead(code, {
      'content-type': 'application/json',
      'content-length': Buffer.byteLength(payload),
      'cache-control': 'no-store',
    });
    res.end(payload);
  };

  if (req.method === 'GET' && req.url === '/health') return send(200, { ok: true, session: yt !== null });
  if (req.method !== 'POST' || req.url !== '/audio/resolve') return send(404, { error: 'not found' });

  let raw = '';
  for await (const chunk of req) {
    raw += chunk;
    if (raw.length > 4096) return send(413, { error: 'body too large' });
  }

  let body;
  try { body = JSON.parse(raw || '{}'); } catch { return send(400, { error: 'invalid json' }); }
  if (!VIDEO_ID.test(body.videoId ?? '')) return send(400, { error: 'invalid videoId' });

  try {
    const entry = await resolveAudio(body.videoId, body.lowQuality === true);
    send(200, {
      url: entry.url,
      mimeType: entry.mimeType,
      bitrate: entry.bitrate,
      itag: entry.itag,
      expiresInMs: Math.max(0, entry.expires - Date.now()),
    });
  } catch {
    send(502, { error: 'resolve failed' });
  }
}).listen(PORT, HOST, () => console.log(`resolve-audio on http://${HOST}:${PORT}`));
