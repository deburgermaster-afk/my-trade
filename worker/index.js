// Static Flutter app + same-origin Binance proxy.
//   /live/fapi/...     -> https://fapi.binance.com/fapi/...
//   /testnet/fapi/...  -> https://testnet.binancefuture.com/fapi/...
// Orders are signed in the app; the API secret never reaches this worker.
const HOSTS = {
  live: 'https://fapi.binance.com',
  testnet: 'https://testnet.binancefuture.com',
};

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const [, venue, ...rest] = url.pathname.split('/');
    if (HOSTS[venue] && rest[0] === 'fapi') {
      const target = `${HOSTS[venue]}/${rest.join('/')}${url.search}`;
      const headers = {};
      const key = request.headers.get('X-MBX-APIKEY');
      if (key) headers['X-MBX-APIKEY'] = key;
      const r = await fetch(target, { method: request.method, headers });
      return new Response(await r.text(), {
        status: r.status,
        headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
      });
    }
    return env.ASSETS.fetch(request);
  },
};
