'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { installClaudeDesktopConfig, validateConnection, SERVER_ID } = require('./claude-mcp-config');

test('installs DTIT connector and preserves existing MCP servers', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'dtit-claude-'));
  const dir = path.join(root, 'Claude');
  fs.mkdirSync(dir, { recursive: true });
  const configPath = path.join(dir, 'claude_desktop_config.json');
  fs.writeFileSync(configPath, JSON.stringify({ mcpServers: { existing: { command: 'node', args: ['existing.js'] } }, theme: 'dark' }));
  const result = installClaudeDesktopConfig({ appDataPath: root, url: 'http://127.0.0.1:54883/api/mcp', token: 'pair-token', now: () => 1234 });
  const saved = JSON.parse(fs.readFileSync(configPath, 'utf8'));
  assert.equal(result.serverId, SERVER_ID);
  assert.equal(saved.theme, 'dark');
  assert.deepEqual(saved.mcpServers.existing, { command: 'node', args: ['existing.js'] });
  assert.deepEqual(saved.mcpServers[SERVER_ID], {
    command: 'npx',
    args: ['-y', 'mcp-remote', 'http://127.0.0.1:54883/api/mcp', '--header', 'Authorization: Bearer pair-token'],
  });
  assert.ok(fs.existsSync(configPath + '.backup-1234'));
  fs.rmSync(root, { recursive: true, force: true });
});

test('refuses malformed existing config without overwriting it', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'dtit-claude-'));
  const dir = path.join(root, 'Claude');
  fs.mkdirSync(dir, { recursive: true });
  const configPath = path.join(dir, 'claude_desktop_config.json');
  fs.writeFileSync(configPath, '{ invalid');
  assert.throws(() => installClaudeDesktopConfig({ appDataPath: root, url: 'http://127.0.0.1:54883/api/mcp', token: 'pair-token' }), /not valid JSON/);
  assert.equal(fs.readFileSync(configPath, 'utf8'), '{ invalid');
  fs.rmSync(root, { recursive: true, force: true });
});

test('only accepts local DTIT MCP endpoint and a non-empty token', () => {
  assert.throws(() => validateConnection('https://example.com/api/mcp', 'token'), /loopback/);
  assert.throws(() => validateConnection('http://127.0.0.1:54883/api/mcp?read_only=1', 'token'), /without query/);
  assert.throws(() => validateConnection('http://127.0.0.1:54883/api/mcp', ''), /required/);
});
