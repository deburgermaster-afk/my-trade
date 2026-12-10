// Optional Cloudflare Worker that forwards requests to Binance futures and
// adds CORS headers, for when the browser blocks direct calls.
//
//   https://<worker>/live/fapi/v1/klines?...     -> https://fapi.binance.com/fapi/v1/klines?...
//   https://<worker>/testnet/fapi/v1/order?...   -> https://testnet.binancefuture.com/fapi/v1/order?...
//
// Deploy:  npx wrangler deploy tools/binance-proxy-worker.js --name drew-binance-proxy
// Then paste the worker URL into Settings → CORS proxy.
//
// The worker never sees your secret (requests are signed in the app); it does
// see your API key header. Set ALLOWED_ORIGIN to your app's URL.

const HOSTS = {
  live: 'https://fapi.binance.com',
  testnet: 'https://testnet.binancefuture.com',
};
const ALLOWED_ORIGIN = '*'; // e.g. 'https://drew-trader.pages.dev'

export default {
  async fetch(req) {
    const cors = {
      'Access-Control-Allow-Origin': ALLOWED_ORIGIN,
      'Access-Control-Allow-Methods': 'GET, POST, DELETE, PUT, OPTIONS',
      'Access-Control-Allow-Headers': 'X-MBX-APIKEY, Content-Type',
    };
    if (req.method === 'OPTIONS') return new Response(null, { headers: cors });

    const url = new URL(req.url);
    const [, venue, ...rest] = url.pathname.split('/');
    const host = HOSTS[venue];
    if (!host || !rest.join('/').startsWith('fapi/')) {
      return new Response('Not found', { status: 404, headers: cors });
    }
    const target = `${host}/${rest.join('/')}${url.search}`;
    const headers = {};
    const key = req.headers.get('X-MBX-APIKEY');
    if (key) headers['X-MBX-APIKEY'] = key;

    const r = await fetch(target, { method: req.method, headers });
    const body = await r.text();
    return new Response(body, {
      status: r.status,
      headers: { ...cors, 'Content-Type': 'application/json' },
    });
  },
};
