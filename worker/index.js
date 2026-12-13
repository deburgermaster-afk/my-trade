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

async function rss(u) {
  const r = await fetch(u, { headers: { 'User-Agent': 'Mozilla/5.0 (compatible; my-trade/1.0)', 'Accept': 'application/rss+xml,text/xml,*/*' }, signal: AbortSignal.timeout(7000) });
  if (!r.ok) throw new Error('rss ' + r.status);
  const xml = await r.text();
  return [...xml.matchAll(/<item>([\s\S]*?)<\/item>/g)].slice(0, 15).map(m => {
    const g = t => { const x = m[1].match(new RegExp(`<${t}[^>]*>([\\s\\S]*?)</${t}>`)); return x ? decode(x[1]) : ''; };
    return { title: g('title'), link: g('link'), date: g('pubDate'), source: g('source') || new URL(u).hostname.replace('www.', '') };
  }).filter(x => x.title);
}

async function news(url) {
  const q = (url.searchParams.get('q') || 'gold price').slice(0, 120);
  const yq = { 'gold price': 'GC=F', 'silver price': 'SI=F', 'bitcoin price': 'BTC-USD', 'ethereum price': 'ETH-USD', 'solana price': 'SOL-USD' }[q];
  const feeds = [
    `https://www.bing.com/news/search?q=${encodeURIComponent(q)}&format=rss&qft=interval%3d%227%22`,
    yq && `https://feeds.finance.yahoo.com/rss/2.0/headline?s=${encodeURIComponent(yq)}&region=US&lang=en-US`,
    `https://news.google.com/rss/search?q=${encodeURIComponent(q + ' when:2d')}&hl=en-AU&gl=AU&ceid=AU:en`,
  ].filter(Boolean);
  const errs = [];
  for (const f of feeds) {
    try { const items = await rss(f); if (items.length) return J({ items, from: new URL(f).hostname }); errs.push(new URL(f).hostname + ': empty'); }
    catch (e) { errs.push(new URL(f).hostname + ': ' + e.message); }
  }
  return J({ items: [], errors: errs });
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
      signal: AbortSignal.timeout(120000),
      body: JSON.stringify({ model, messages: body.messages, temperature: 0.2, max_tokens: body.max_tokens || 3000 }),
    });
    const t = await r.text();
    if (r.ok) {
      try {
        const d = JSON.parse(t.trim());
        const msg = d.choices?.[0]?.message || {};
        const text = msg.content || msg.reasoning_content || '';
        if (!d.error && text) return J({ model, text });
        last = { status: 502, t: JSON.stringify(d.error || 'empty').slice(0, 300) }; continue;
      } catch (e) { last = { status: 502, t: t.slice(0, 300) }; continue; }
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
