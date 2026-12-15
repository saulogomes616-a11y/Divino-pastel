// Service worker mínimo: NÃO guarda pedidos nem dados e NÃO faz cache do sistema.
// Serve para o Chrome permitir instalar o app e para mostrar uma mensagem clara quando não há internet.
const OFFLINE = `<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Sem internet</title><body style="font-family:system-ui,sans-serif;background:#f6f5f2;color:#26262b;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0;padding:20px;text-align:center"><div style="max-width:420px"><h1 style="margin:0 0 10px">Sem conexão com a internet</h1><p>O Divino Pastel precisa de internet para enviar e receber pedidos. Novos pedidos não podem ser registrados agora.</p><p><b>Volte temporariamente ao registro em papel</b> até a conexão voltar.</p><button onclick="location.reload()" style="font-size:18px;padding:14px 22px;border-radius:12px;border:0;background:#b8403a;color:#fff;font-weight:700">Tentar de novo</button></div></body></html>`;
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(k => Promise.all(k.map(x => caches.delete(x)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const r = e.request;
  if (r.method !== 'GET' || new URL(r.url).origin !== location.origin) return;
  e.respondWith(fetch(r).catch(() => r.mode === 'navigate'
    ? new Response(OFFLINE, {status: 503, headers: {'Content-Type': 'text/html; charset=utf-8'}})
    : Response.error()));
});
