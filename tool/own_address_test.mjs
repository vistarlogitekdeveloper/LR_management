// node --test tool/own_address_test.mjs
import assert from 'node:assert/strict';
import http from 'node:http';
import { after, before, test } from 'node:test';
import { forward } from '../functions/api/[[path]].js';

let seen;
let server;
let base;
const big = Buffer.alloc(3_000_000, 7);

before(async () => {
  server = http.createServer((req, res) => {
    const parts = [];
    req.on('data', (d) => parts.push(d));
    req.on('end', () => {
      seen = { method: req.method, url: req.url, headers: req.headers, body: Buffer.concat(parts) };
      if (req.url.startsWith('/api/moved')) {
        res.writeHead(302, { location: 'https://files.example.com/a.pdf' }).end();
      } else if (req.url.startsWith('/api/big')) {
        res.writeHead(200, { 'content-type': 'application/pdf' }).end(big);
      } else {
        // Not 401 for a POST: Node's fetch (not Cloudflare's) gives an error then.
        res.writeHead(req.method === 'POST' ? 422 : 401, { 'content-type': 'application/json', 'x-kept': 'yes' }).end('{"success":false}');
      }
    });
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(() => server.close());

const ask = (path, init) => new Request(`https://x.lr-management.pages.dev${path}`, init);

test('method, path, query, token and body arrive; status and headers come back', async () => {
  const res = await forward(
    ask('/api/v1/lr-management/lrs?page=2&q=a%20b', {
      method: 'POST',
      headers: { authorization: 'Bearer t', 'content-type': 'application/json' },
      body: '{"a":1}',
    }),
    { server: base },
  );
  assert.equal(seen.method, 'POST');
  assert.equal(seen.url, '/api/v1/lr-management/lrs?page=2&q=a%20b');
  assert.equal(seen.headers.authorization, 'Bearer t');
  assert.equal(seen.body.toString(), '{"a":1}');
  assert.equal(res.status, 422);
  assert.equal(res.headers.get('x-kept'), 'yes');
  assert.equal(await res.text(), '{"success":false}');
});

test('a refusal stays a refusal', async () => {
  assert.equal((await forward(ask('/api/x'), { server: base })).status, 401);
});

test('an upload arrives byte for byte, and so does a download', async () => {
  await forward(ask('/api/upload', { method: 'PUT', body: big }), { server: base });
  assert.ok(seen.body.equals(big));
  const res = await forward(ask('/api/big'), { server: base });
  assert.ok(Buffer.from(await res.arrayBuffer()).equals(big));
});

test('a redirect is handed to the browser, not followed here', async () => {
  const res = await forward(ask('/api/moved'), { server: base });
  assert.equal(res.status, 302);
  assert.equal(res.headers.get('location'), 'https://files.example.com/a.pdf');
});

test('the visitor is named only together with the key', async () => {
  const headers = { 'cf-connecting-ip': '203.0.113.7' };
  await forward(ask('/api/x', { headers }), { server: base, key: 'k1' });
  assert.equal(seen.headers['x-edge-visitor'], '203.0.113.7');
  assert.equal(seen.headers['x-edge-key'], 'k1');
  await forward(ask('/api/x', { headers }), { server: base });
  assert.equal(seen.headers['x-edge-visitor'], undefined);
});

test('a visitor cannot pretend to be somebody else', async () => {
  const headers = { 'cf-connecting-ip': '203.0.113.7', 'x-edge-visitor': '1.2.3.4', 'x-edge-key': 'guess' };
  await forward(ask('/api/x', { headers }), { server: base, key: 'k1' });
  assert.equal(seen.headers['x-edge-visitor'], '203.0.113.7');
  assert.equal(seen.headers['x-edge-key'], 'k1');
  await forward(ask('/api/x', { headers }), { server: base });
  assert.equal(seen.headers['x-edge-visitor'], undefined);
  assert.equal(seen.headers['x-edge-key'], undefined);
});

test('no path leads to another server', async () => {
  for (const p of ['/api//evil.example.com/x', '/api/@evil.example.com/x', '/api/%2e%2e/%2e%2e/x', '/api/\\evil.example.com']) {
    seen = undefined;
    await forward(ask(p), { server: base });
    assert.ok(seen, `${p} reached our server`);
  }
});

test('a server that does not answer gives a 502 the app understands', async () => {
  const res = await forward(ask('/api/x'), { server: 'http://127.0.0.1:1' });
  assert.equal(res.status, 502);
  assert.equal((await res.json()).success, false);
});

test('answers are never kept at Cloudflare', async () => {
  let given;
  await forward(ask('/api/v1/file.pdf'), { server: base, fetcher: (r, init) => ((given = init), fetch(r, { redirect: 'manual' })) });
  assert.deepEqual(given.cf, { cacheTtlByStatus: { '100-599': -1 } });
});
