const test = require('node:test');
const assert = require('node:assert/strict');
const { encodeName, makeQuery, parseResponse } = require('./central-discovery');

function txtRecord(fields) {
  const items = Object.entries(fields).map(([key, value]) => {
    const bytes = Buffer.from(`${key}=${value}`, 'utf8');
    return Buffer.concat([Buffer.from([bytes.length]), bytes]);
  });
  const data = Buffer.concat(items);
  const owner = encodeName('dtit._dtit-central._tcp.local');
  const fixed = Buffer.alloc(10);
  fixed.writeUInt16BE(16, 0); // TXT
  fixed.writeUInt16BE(1, 2); // IN
  fixed.writeUInt32BE(120, 4);
  fixed.writeUInt16BE(data.length, 8);
  const header = Buffer.alloc(12);
  header.writeUInt16BE(0x8400, 2); // response, authoritative
  header.writeUInt16BE(1, 6); // answer count
  return Buffer.concat([header, owner, fixed, data]);
}

test('mDNS query uses zero ID and asks PTR for the DTIT service', () => {
  const query = makeQuery();
  assert.equal(query.readUInt16BE(0), 0);
  assert.equal(query.readUInt16BE(4), 1);
  assert.equal(query.readUInt16BE(query.length - 4), 12);
  assert.equal(query.readUInt16BE(query.length - 2), 1);
});

test('DNS names encode labels and reject empty or oversized labels', () => {
  assert.deepEqual([...encodeName('a.local')], [1, 97, 5, 108, 111, 99, 97, 108, 0]);
  assert.throws(() => encodeName('a..local'), /Invalid DNS label/);
  assert.throws(() => encodeName('x'.repeat(64) + '.local'), /Invalid DNS label/);
});

test('accepts only DTIT Central HTTPS TXT metadata on port 8787', () => {
  assert.deepEqual(parseResponse(txtRecord({ host: 'MAX', proto: 'https', port: '8787' })), {
    host: 'MAX', proto: 'https', port: '8787'
  });
  assert.equal(parseResponse(txtRecord({ host: 'MAX', proto: 'http', port: '8787' })), null);
  assert.equal(parseResponse(txtRecord({ host: 'MAX', proto: 'https', port: '8788' })), null);
});

test('ignores non-response and truncated DNS packets', () => {
  assert.equal(parseResponse(Buffer.alloc(8)), null);
  const query = makeQuery();
  assert.equal(parseResponse(query), null);
});
