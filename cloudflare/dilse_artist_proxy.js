/**
 * DilSe Edge Artist Portrait Proxy Module (`/jio/artists` & `/deezer/artist`)
 *
 * Eliminates browser CORS restrictions on Flutter Web (`localhost:8080` / web builds)
 * while normalizing `50x50`/`150x150` portraits to `500x500` HTTPS URLs and rejecting
 * stock placeholder silhouettes (`artist-default`, empty Deezer MD5 hashes).
 *
 * Mount in the main Cloudflare Worker router:
 *   if (url.pathname === '/jio/artists') return handleJioArtistsProxyRequest(request, env, corsHeaders);
 *   if (url.pathname === '/deezer/artist') return handleDeezerArtistProxyRequest(request, env, corsHeaders);
 */

const EDGE_TIMEOUT_MS = 4000;
const EDGE_CACHE_HEADER = 'public, max-age=86400';

function decodeHtml(raw) {
  return String(raw || '')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .trim();
}

function upgradePortraitUrl(rawUrl) {
  const url = String(rawUrl || '')
    .trim()
    .replace(/^http:\/\//i, 'https://')
    .replace(/50x50/g, '500x500')
    .replace(/150x150/g, '500x500');
  const lower = url.toLowerCase();
  if (!lower.startsWith('https://')) return '';
  if (
    lower.includes('artist-default') ||
    lower.includes('default_artist') ||
    lower.includes('d41d8cd98f00b204e9800998ecf8427e') ||
    lower.includes('/images/artist//')
  ) {
    return '';
  }
  return url;
}

function jsonResponse(payload, corsHeaders, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': EDGE_CACHE_HEADER,
      ...corsHeaders,
    },
  });
}

async function fetchWithTimeout(url, options = {}) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), EDGE_TIMEOUT_MS);
  try {
    return await fetch(url, { ...options, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

export async function handleJioArtistsProxyRequest(request, _env, corsHeaders) {
  const url = new URL(request.url);
  const q = (url.searchParams.get('q') || '').trim();
  const limit = Math.min(20, Math.max(1, parseInt(url.searchParams.get('limit') || '10', 10) || 10));
  if (!q) {
    return jsonResponse({ results: [] }, corsHeaders);
  }

  try {
    const targetUrl =
      'https://www.jiosaavn.com/api.php?__call=search.getArtistResults' +
      `&_format=json&_marker=0&api_version=4&ctx=web6dot0&n=${limit}&p=1&q=${encodeURIComponent(q)}`;
    const upstream = await fetchWithTimeout(targetUrl, {
      headers: {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        Accept: 'application/json',
      },
    });
    if (!upstream.ok) {
      return jsonResponse({ results: [] }, corsHeaders);
    }

    const data = await upstream.json();
    const rawList = Array.isArray(data?.results) ? data.results : [];
    const results = rawList
      .map((item) => {
        const name = decodeHtml(item?.name || item?.title);
        const thumbnailUrl = upgradePortraitUrl(item?.image);
        return {
          id: String(item?.id || ''),
          name,
          role: decodeHtml(item?.role || item?.description || 'Artist') || 'Artist',
          thumbnailUrl,
        };
      })
      .filter((a) => a.name.length > 0);

    return jsonResponse({ results }, corsHeaders);
  } catch (_) {
    return jsonResponse({ results: [] }, corsHeaders);
  }
}

export async function handleDeezerArtistProxyRequest(request, _env, corsHeaders) {
  const url = new URL(request.url);
  const q = (url.searchParams.get('q') || '').trim();
  const limit = Math.min(15, Math.max(1, parseInt(url.searchParams.get('limit') || '8', 10) || 8));
  if (!q) {
    return jsonResponse({ results: [] }, corsHeaders);
  }

  try {
    const targetUrl = `https://api.deezer.com/search/artist?q=${encodeURIComponent(q)}&limit=${limit}`;
    const upstream = await fetchWithTimeout(targetUrl, {
      headers: { Accept: 'application/json' },
    });
    if (!upstream.ok) {
      return jsonResponse({ results: [] }, corsHeaders);
    }

    const data = await upstream.json();
    const rawList = Array.isArray(data?.data) ? data.data : [];
    const results = rawList
      .map((item) => {
        const name = decodeHtml(item?.name);
        const rawImg =
          item?.picture_xl ||
          item?.picture_big ||
          item?.picture_medium ||
          item?.picture ||
          '';
        const normalizedImg = String(rawImg)
          .trim()
          .replace(/\/(?:56x56|250x250|1000x1000)-/, '/500x500-');
        const thumbnailUrl = upgradePortraitUrl(normalizedImg);
        return {
          id: `deezer_art_${String(item?.id || '')}`,
          name,
          role: 'Artist',
          thumbnailUrl,
          nbFan: Number(item?.nb_fan || 0),
        };
      })
      .filter((a) => a.name.length > 0 && a.thumbnailUrl.length > 0);

    return jsonResponse({ results }, corsHeaders);
  } catch (_) {
    return jsonResponse({ results: [] }, corsHeaders);
  }
}
