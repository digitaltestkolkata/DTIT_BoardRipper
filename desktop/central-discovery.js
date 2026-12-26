const dgram = require('dgram');

const SERVICE = '_dtit-central._tcp.local';
const GROUP = '224.0.0.251';
const PORT = 5353;

function encodeName(name) {
  const parts = name.replace(/\.$/, '').split('.');
  const chunks = [];
  for (const part of parts) {
    const bytes = Buffer.from(part, 'utf8');
    if (!bytes.length || bytes.length > 63) throw new Error('Invalid DNS label');
    chunks.push(Buffer.from([bytes.length]), bytes);
  }
  chunks.push(Buffer.from([0]));
  return Buffer.concat(chunks);
}

function makeQuery() {
  const header = Buffer.alloc(12);
  header.writeUInt16BE(0, 0); // mDNS multicast queries use the reserved zero ID
  header.writeUInt16BE(1, 4);
  const question = Buffer.concat([
    encodeName(SERVICE),
    Buffer.from([0, 12, 0, 1]), // PTR, IN
  ]);
  return Buffer.concat([header, question]);
}

function readName(buf, start) {
  let offset = start;
  let next = -1;
  let hops = 0;
  const labels = [];
  while (offset < buf.length && hops++ < 32) {
    const len = buf[offset++];
    if (len === 0) break;
    if ((len & 0xc0) === 0xc0) {
      if (offset >= buf.length) throw new Error('Truncated DNS pointer');
      const pointer = ((len & 0x3f) << 8) | buf[offset++];
      if (next < 0) next = offset;
      offset = pointer;
      continue;
    }
    if (len & 0xc0 || offset + len > buf.length) throw new Error('Invalid DNS label');
    labels.push(buf.toString('utf8', offset, offset + len));
    offset += len;
  }
  if (hops >= 32) throw new Error('DNS compression loop');
  return { name: labels.join('.').toLowerCase(), next: next < 0 ? offset : next };
}

function parseTxt(data) {
  const fields = {};
  let offset = 0;
  while (offset < data.length) {
    const length = data[offset++];
    if (offset + length > data.length) break;
    const item = data.toString('utf8', offset, offset + length);
    offset += length;
    const split = item.indexOf('=');
    if (split > 0) fields[item.slice(0, split)] = item.slice(split + 1);
  }
  return fields;
}

function parseResponse(buf) {
  if (buf.length < 12 || !(buf.readUInt16BE(2) & 0x8000)) return null;
  const counts = [buf.readUInt16BE(4), buf.readUInt16BE(6), buf.readUInt16BE(8), buf.readUInt16BE(10)];
  let offset = 12;
  for (let i = 0; i < counts[0]; i++) {
    const name = readName(buf, offset); offset = name.next + 4;
    if (offset > buf.length) return null;
  }
  const total = counts[1] + counts[2] + counts[3];
  let found = null;
  for (let i = 0; i < total; i++) {
    const owner = readName(buf, offset); offset = owner.next;
    if (offset + 10 > buf.length) return null;
    const type = buf.readUInt16BE(offset);
    const klass = buf.readUInt16BE(offset + 2) & 0x7fff;
    const length = buf.readUInt16BE(offset + 8);
    offset += 10;
    if (offset + length > buf.length) return null;
    if (type === 16 && klass === 1) {
      const txt = parseTxt(buf.subarray(offset, offset + length));
      if (txt.host && txt.proto === 'https' && txt.port === '8787') found = txt;
    }
    offset += length;
  }
  return found;
}

function discoverCentralServers(timeoutMs = 2800) {
  return new Promise((resolve) => {
    const socket = dgram.createSocket({ type: 'udp4', reuseAddr: true });
    const results = new Map();
    let finished = false;
    const finish = () => {
      if (finished) return;
      finished = true;
      try { socket.close(); } catch {}
      resolve([...results.values()]);
    };
    socket.on('error', finish);
    socket.on('message', (message) => {
      try {
        const txt = parseResponse(message);
        if (!txt) return;
        // TXT data is untrusted discovery metadata. Only accept a simple
        // Windows hostname; never accept an IP, URL, credentials or path.
        if (!/^[a-z0-9][a-z0-9-]{0,62}$/i.test(txt.host)) return;
        const port = Number(txt.port);
        if (port !== 8787) return;
        const key = txt.host.toLowerCase();
        results.set(key, { host: txt.host, url: `https://${txt.host}:${port}` });
      } catch { /* Ignore malformed multicast packets. */ }
    });
    socket.bind(0, '0.0.0.0', () => {
      try {
        socket.setMulticastTTL(1);
        socket.send(makeQuery(), PORT, GROUP, (err) => { if (err) finish(); });
      } catch { finish(); }
    });
    setTimeout(finish, Math.max(500, Math.min(timeoutMs, 6000)));
  });
}

module.exports = { discoverCentralServers, encodeName, makeQuery, parseResponse };
