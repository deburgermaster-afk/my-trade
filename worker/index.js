// Static Flutter app + small API helpers.
//   /live/fapi/...     -> https://fapi.binance.com/fapi/...   (orders signed in the app)
//   /testnet/fapi/...  -> https://testnet.binancefuture.com/fapi/...
//   /research          -> research desk page (web/research.html)
//   /api/news?q=...    -> Google News RSS as JSON (headlines for the research desk)
//   /api/ai            -> xKiro chat completions (OpenAI-compatible).
//                         Key: Worker secret XKIRO_KEY, or the X-Xkiro-Key header
//                         the research page sends from the viewer's own browser.
const HOSTS = {
  live: 'https://fapi.binance.com',
  testnet: 'https://testnet.binancefuture.com',
};
const J = (o, s = 200) => new Response(JSON.stringify(o), {
  status: s, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
});
const FREE_MODELS = ['qwen/qwen3.8-max:free', 'deepseek/deepseek-v4.1-flash-free', 'qwen/qwen3.7-max:free'];

function decode(s) {
  return s.replace(/<!\[CDATA\[|\]\]>/g, '').replace(/&amp;/g, '&').replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").trim();
}

async function news(url) {
  const q = (url.searchParams.get('q') || 'gold price').slice(0, 120);
  const rss = `https://news.google.com/rss/search?q=${encodeURIComponent(q + ' when:2d')}&hl=en-AU&gl=AU&ceid=AU:en`;
  const r = await fetch(rss, { headers: { 'User-Agent': 'Mozilla/5.0 my-trade' } });
  const xml = await r.text();
  const items = [...xml.matchAll(/<item>([\s\S]*?)<\/item>/g)].slice(0, 15).map(m => {
    const g = t => { const x = m[1].match(new RegExp(`<${t}[^>]*>([\\s\\S]*?)</${t}>`)); return x ? decode(x[1]) : ''; };
    return { title: g('title'), link: g('link'), date: g('pubDate'), source: g('source') };
  });
  return J({ items });
}

async function ai(request, env) {
  const key = env.XKIRO_KEY || request.headers.get('X-Xkiro-Key');
  if (!key) return J({ error: 'no_key' }, 401);
  const body = await request.json();
  const models = body.model ? [body.model, ...FREE_MODELS] : FREE_MODELS;
  let last = null;
  for (const model of models) {
    const r = await fetch('https://api.xkiro.com/v1/chat/completions', {
      method: 'POST',
      headers: { 'Authorization': `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ model, messages: body.messages, temperature: 0.2, max_tokens: body.max_tokens || 900 }),
    });
    const t = await r.text();
    if (r.ok) {
      try { const d = JSON.parse(t); return J({ model, text: d.choices?.[0]?.message?.content || '' }); }
      catch (e) { last = { status: 502, t }; continue; }
    }
    last = { status: r.status, t: t.slice(0, 300) };
    if (r.status === 401 || r.status === 403) break;
  }
  return J({ error: 'ai_failed', detail: last }, last?.status || 502);
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === '/research' || url.pathname === '/research/') {
      return env.ASSETS.fetch(new Request(new URL('/research.html', url), request));
    }
    if (url.pathname === '/api/news') return news(url).catch(e => J({ items: [], error: String(e) }));
    if (url.pathname === '/api/ai' && request.method === 'POST') return ai(request, env).catch(e => J({ error: String(e) }, 500));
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
