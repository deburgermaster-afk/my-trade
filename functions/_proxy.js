// Cloudflare Pages Function: same-origin proxy to Binance futures.
//   /live/fapi/...     -> https://fapi.binance.com/fapi/...
//   /testnet/fapi/...  -> https://testnet.binancefuture.com/fapi/...
// Requests are signed in the app; the secret never reaches this function.
const HOSTS = {
  live: 'https://fapi.binance.com',
  testnet: 'https://testnet.binancefuture.com',
};

export async function proxy(venue, request, params) {
  const parts = Array.isArray(params.path) ? params.path : [params.path || ''];
  if (parts[0] !== 'fapi') return new Response('Not found', { status: 404 });
  const url = new URL(request.url);
  const target = `${HOSTS[venue]}/${parts.join('/')}${url.search}`;
  const headers = {};
  const key = request.headers.get('X-MBX-APIKEY');
  if (key) headers['X-MBX-APIKEY'] = key;
  const r = await fetch(target, { method: request.method, headers });
  return new Response(await r.text(), {
    status: r.status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
}
