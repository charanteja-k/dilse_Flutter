/**
 * DilSe Website-Only JioSaavn CORS Proxy Worker Module (/jio/proxy)
 *
 * Used EXCLUSIVELY by the Flutter Web build (`kIsWeb`) so browsers can fetch
 * Artists, Playlists, and WebRadio metadata without CORS blocks, while Android
 * APKs continue calling JioSaavn directly with zero extra Worker load.
 */

const ALLOWED_JIO_CALLS = new Set([
  'search.getArtistResults',
  'artist.getArtistPageDetails',
  'playlist.getDetails',
  'webradio.createEntityStation',
  'webradio.getSong',
  'search.getResults',
  'lyrics.getLyrics',
]);

export async function handleJioWebProxyRequest(request, corsHeaders = {}) {
  const url = new URL(request.url);
  const callName = (url.searchParams.get('__call') || '').trim();

  if (!ALLOWED_JIO_CALLS.has(callName)) {
    return new Response(
      JSON.stringify({ error: 'Unsupported __call target' }),
      {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      }
    );
  }

  const upstream = new URL('https://www.jiosaavn.com/api.php');
  for (const [k, v] of url.searchParams.entries()) {
    upstream.searchParams.set(k, v);
  }

  const res = await fetch(upstream.toString(), {
    headers: {
      'User-Agent': 'Mozilla/5.0',
      'Accept': 'application/json',
    },
  });

  const body = await res.text();
  const cacheControl = callName.startsWith('webradio.')
    ? 'no-store'
    : 'public, max-age=300';

  return new Response(body, {
    status: res.status,
    headers: {
      'Content-Type': 'application/json',
      'Cache-Control': cacheControl,
      ...corsHeaders,
    },
  });
}
