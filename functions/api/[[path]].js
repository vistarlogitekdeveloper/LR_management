// Cloudflare runs this for every call to this website under /api/ and passes it
// on to the server. To the browser the server is then part of the website, so
// it asks no permission first (the extra OPTIONS trip). Files of the app itself
// never come through here.
//
// TRIAL: always UAT, whatever the branch. Never merge it like this.
const SERVER = 'https://uat-api.vistarlogitek.com';

export const onRequest = ({ request, env }) => forward(request, { server: SERVER, key: env.EDGE_KEY });

export async function forward(request, { server, key, fetcher = fetch }) {
  const { pathname, search } = new URL(request.url);
  const call = new Request(server + pathname + search, request);

  // The server sees Cloudflare's address, not the visitor's. We name the
  // visitor, and the key proves that it was us (only we may say so).
  call.headers.delete('X-Edge-Visitor');
  call.headers.delete('X-Edge-Key');
  const visitor = request.headers.get('CF-Connecting-IP');
  if (key && visitor) {
    call.headers.set('X-Edge-Visitor', visitor);
    call.headers.set('X-Edge-Key', key);
  }

  try {
    return await fetcher(call, {
      // A redirect to a file is the browser's to follow.
      redirect: 'manual',
      // Cloudflare keeps .pdf, .jpg and the like by itself: never, they are private.
      cf: { cacheTtlByStatus: { '100-599': -1 } },
    });
  } catch {
    return Response.json({ success: false, message: 'The server cannot be reached.' }, { status: 502 });
  }
}
