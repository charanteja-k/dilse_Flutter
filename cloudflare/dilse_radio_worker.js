/**
 * DilSe Shared 24-Hour Beat-Wave Radio Worker Module (/dilse/radio)
 *
 * Uses Method 1 (Telugu, Hindi, Tamil, English) with:
 * - 7-day KV rolling exclusion (explores deep catalog & avoids repeating yesterday's hits)
 * - 4-tier Smooth Energy-Wave randomization (Chill -> Groove -> Pop -> Peak -> Pop -> Groove)
 * - Daily UTC Cron build (1 KV write/day, <50ms edge reads for all listeners)
 *
 * Expected Wrangler KV binding: `env.DILSE_USER_STORE`
 */

const SPAM_RE =
  /\b(trending(\s+version)?|1\s*min(\s*mix)?|reels?(\s*version)?|viral(\s*version)?|(speed|sped)(\s*up)?|slowed(\s*\+\s*reverb)?|vol(ume)?\.?\s*\d+|greatest\s+hits|best\s+of|jukebox|compilation|mashup|workout\s+songs)\b/i;

const LANG_QUERIES = {
  telugu: [
    ['telugu 2010s hits', '2010s hits'],
    ['telugu melodies romantic', 'melody romantic'],
    ['telugu mass party beats', 'mass party'],
    ['telugu acoustic unplugged', 'acoustic chill'],
  ],
  hindi: [
    ['hindi 2010s romantic hits', '2010s romantic'],
    ['hindi 2000s classics', '2000s retro'],
    ['hindi party dance hits', 'party dance'],
    ['hindi acoustic lofi unplugged', 'acoustic lofi'],
  ],
  tamil: [
    ['tamil anirudh melody hits', 'melody hits'],
    ['tamil 2010s hits', '2010s hits'],
    ['tamil kuthu dance beats', 'party dance'],
    ['tamil acoustic unplugged', 'acoustic chill'],
  ],
  english: [
    ['english pop hits 2024 2025', 'pop hits'],
    ['english 2010s pop classics', '2010s pop'],
    ['english dance workout edm', 'dance edm'],
    ['english chill acoustic indie', 'acoustic chill'],
  ],
};

function normalizeTitle(title) {
  return (title || '')
    .replace(/\([^)]*\)|\[[^\]]*\]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function classifyTier(title, hint) {
  const txt = `${title} ${hint}`.toLowerCase();
  if (/\b(lofi|lo-fi|acoustic|unplugged|sad|slow|sleep|chill|melody|melodies|classical)\b/.test(txt)) return 1;
  if (/\b(remix|dj|party|club|mass|workout|beats|dance|edm|fast|item|rock)\b/.test(txt)) return 4;
  if (/\b(romantic|love|retro|90s|2000s|indie|soul|duet)\b/.test(txt)) return 2;
  return 3;
}

function seededRandom(seed) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

function shuffleInPlace(arr, rand) {
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Math.floor(rand() * (i + 1));
    [arr[i], arr[j]] = [arr[j], arr[i]];
  }
}

async function fetchJioSearch(query, lang, hint, limit = 30) {
  const url = `https://www.jiosaavn.com/api.php?__call=search.getResults&_format=json&_marker=0&cc=in&api_version=4&ctx=web6dot0&n=${limit}&p=1&q=${encodeURIComponent(query)}`;
  const res = await fetch(url, { headers: { 'User-Agent': 'Mozilla/5.0' } });
  if (!res.ok) return [];
  const data = await res.json();
  const out = [];
  for (const item of data.results || []) {
    const title = (item.title || '').replace(/&quot;/g, '"').replace(/&amp;/g, '&').trim();
    const more = item.more_info || {};
    const dur = parseInt(more.duration || item.duration || '210', 10) || 210;
    if (!title || dur < 90 || dur > 600 || SPAM_RE.test(title)) continue;
    const artists = ((more.artistMap && more.artistMap.primary_artists) || [])
      .map((a) => a.name)
      .filter(Boolean)
      .join(', ');
    out.push({
      id: String(item.id || title),
      title,
      author: artists || 'Unknown',
      album: more.album || '',
      thumbnail: (item.image || '').replace('150x150', '500x500').replace('50x50', '500x500'),
      durationSeconds: dur,
      lang,
      tier: classifyTier(title, hint),
    });
  }
  return out;
}

export async function buildDailyRadioSchedule(env, utcDateStr) {
  const historyKey = 'dilse_radio_history_7d';
  const rawHistory = (await env.DILSE_USER_STORE?.get(historyKey, 'json')) || [];
  const excludedIds = new Set(rawHistory.slice(-1800));

  const tasks = [];
  for (const [lang, queries] of Object.entries(LANG_QUERIES)) {
    for (const [q, hint] of queries) {
      tasks.push(fetchJioSearch(q, lang, hint, 30).catch(() => []));
    }
  }
  const results = await Promise.all(tasks);

  const seenTitles = new Set();
  const buckets = { 1: [], 2: [], 3: [], 4: [] };
  for (const list of results) {
    for (const track of list) {
      if (excludedIds.has(track.id)) continue;
      const key = normalizeTitle(track.title);
      if (!key || seenTitles.has(key)) continue;
      seenTitles.add(key);
      buckets[track.tier].push(track);
    }
  }

  const numericSeed = parseInt(utcDateStr.replace(/-/g, ''), 10) || 20261201;
  const rand = seededRandom(numericSeed);
  for (const tier of [1, 2, 3, 4]) shuffleInPlace(buckets[tier], rand);

  const wave = [1, 2, 3, 4, 3, 2];
  const schedule = [];
  let totalSeconds = 0;
  let waveIdx = 0;
  let lastLang = null;

  while (totalSeconds < 86400 && (buckets[1].length || buckets[2].length || buckets[3].length || buckets[4].length)) {
    const targetTier = wave[waveIdx++ % wave.length];
    const chosenTier = [0, 1, -1, 2, -2, 3, -3]
      .map((o) => targetTier + o)
      .find((t) => buckets[t] && buckets[t].length > 0);
    if (!chosenTier) break;

    const bucket = buckets[chosenTier];
    let pickIdx = bucket.findIndex((t, idx) => idx < 8 && t.lang !== lastLang);
    if (pickIdx < 0) pickIdx = 0;
    const [track] = bucket.splice(pickIdx, 1);
    lastLang = track.lang;
    schedule.push(track);
    totalSeconds += track.durationSeconds;
  }

  const payload = { date: utcDateStr, totalSeconds, tracks: schedule };
  if (env.DILSE_USER_STORE) {
    await env.DILSE_USER_STORE.put(`dilse_radio_${utcDateStr}`, JSON.stringify(payload), { expirationTtl: 172800 });
    const nextHistory = [...rawHistory, ...schedule.map((t) => t.id)].slice(-2400);
    await env.DILSE_USER_STORE.put(historyKey, JSON.stringify(nextHistory));
  }
  return payload;
}

export async function handleDilSeRadioRequest(request, env, corsHeaders) {
  const url = new URL(request.url);
  const limit = Math.min(80, Math.max(10, parseInt(url.searchParams.get('limit') || '50', 10)));
  const offset = Math.max(0, parseInt(url.searchParams.get('offset') || '0', 10));

  const now = new Date();
  const utcDateStr = now.toISOString().slice(0, 10);
  const kvKey = `dilse_radio_${utcDateStr}`;

  let schedule = env.DILSE_USER_STORE ? await env.DILSE_USER_STORE.get(kvKey, 'json') : null;
  if (!schedule || !Array.isArray(schedule.tracks) || schedule.tracks.length === 0) {
    schedule = await buildDailyRadioSchedule(env, utcDateStr);
  }

  const tracks = schedule.tracks;
  const totalSec = schedule.totalSeconds || tracks.reduce((s, t) => s + t.durationSeconds, 0);
  const dayStartMs = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate());
  let elapsed = Math.floor((now.getTime() - dayStartMs) / 1000) % totalSec;

  let slotIndex = 0;
  for (let i = 0; i < tracks.length; i++) {
    if (elapsed < tracks[i].durationSeconds) {
      slotIndex = i;
      break;
    }
    elapsed -= tracks[i].durationSeconds;
  }

  const startIndex = (slotIndex + offset) % tracks.length;
  const rotated = [...tracks.slice(startIndex), ...tracks.slice(0, startIndex)];
  const nowPlaying = rotated[0];
  const upNext = rotated.slice(1, limit);

  return new Response(
    JSON.stringify({
      date: utcDateStr,
      serverUtcMs: now.getTime(),
      slotIndex,
      seekOffsetSeconds: offset === 0 ? elapsed : 0,
      totalTracks: tracks.length,
      nowPlaying,
      upNext,
    }),
    {
      headers: {
        'Content-Type': 'application/json',
        'Cache-Control': 'public, max-age=15',
        ...corsHeaders,
      },
    }
  );
}
