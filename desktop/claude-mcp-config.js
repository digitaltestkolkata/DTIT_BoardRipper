'use strict';

const fs = require('fs');
const path = require('path');

const SERVER_ID = 'dtit-repair-ai';

function validateConnection(urlText, token) {
  if (typeof urlText !== 'string' || typeof token !== 'string' || !token.trim()) {
    throw new Error('A DTIT MCP URL and browser pairing token are required.');
  }
  let url;
  try { url = new URL(urlText); } catch { throw new Error('The DTIT MCP URL is invalid.'); }
  const loopback = ['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname);
  if (url.protocol !== 'http:' || !loopback) {
    throw new Error('Claude Desktop local setup only accepts an HTTP loopback DTIT MCP URL.');
  }
  if (url.pathname !== '/api/mcp' || url.search || url.hash || url.username || url.password) {
    throw new Error('The DTIT MCP URL must be the local /api/mcp endpoint without query parameters.');
  }
  if (token.length > 4096 || /[\r\n]/.test(token)) {
    throw new Error('The DTIT browser pairing token is invalid.');
  }
  return url.toString();
}

/**
 * Safely merges the DTIT server into Claude Desktop's config.
 * Existing MCP servers are preserved. A malformed existing file is never overwritten.
 */
function installClaudeDesktopConfig({ appDataPath, url, token, fsImpl = fs, now = Date.now }) {
  if (typeof appDataPath !== 'string' || !appDataPath.trim()) throw new Error('Claude Desktop AppData path is unavailable.');
  const endpoint = validateConnection(url, token);
  const configDir = path.join(appDataPath, 'Claude');
  const configPath = path.join(configDir, 'claude_desktop_config.json');
  fsImpl.mkdirSync(configDir, { recursive: true });

  let config = {};
  if (fsImpl.existsSync(configPath)) {
    let raw;
    try { raw = fsImpl.readFileSync(configPath, 'utf8'); }
    catch { throw new Error('Could not read the existing Claude Desktop configuration.'); }
    try { config = JSON.parse(raw); }
    catch { throw new Error('The existing Claude Desktop config is not valid JSON. It was left unchanged.'); }
    if (!config || typeof config !== 'object' || Array.isArray(config)) {
      throw new Error('The existing Claude Desktop config must be a JSON object. It was left unchanged.');
    }
  }

  const servers = config.mcpServers && typeof config.mcpServers === 'object' && !Array.isArray(config.mcpServers)
    ? { ...config.mcpServers } : {};
  servers[SERVER_ID] = {
    command: 'npx',
    args: ['-y', 'mcp-remote', endpoint, '--header', `Authorization: Bearer ${token}`],
  };
  const next = { ...config, mcpServers: servers };
  const serialized = JSON.stringify(next, null, 2) + '\n';
  const tempPath = configPath + '.tmp-' + String(now());

  if (fsImpl.existsSync(configPath)) {
    const backupPath = configPath + '.backup-' + String(now());
    try { fsImpl.copyFileSync(configPath, backupPath, fsImpl.constants?.COPYFILE_EXCL); }
    catch { throw new Error('Could not create a backup of the existing Claude Desktop config. No changes were made.'); }
  }
  try {
    fsImpl.writeFileSync(tempPath, serialized, { encoding: 'utf8', flag: 'wx', mode: 0o600 });
    fsImpl.renameSync(tempPath, configPath);
  } catch (error) {
    try { if (fsImpl.existsSync(tempPath)) fsImpl.unlinkSync(tempPath); } catch {}
    throw new Error('Could not safely write Claude Desktop config: ' + (error?.message || 'unknown error'));
  }
  return { ok: true, configPath, serverId: SERVER_ID, restartRequired: true };
}

module.exports = { installClaudeDesktopConfig, validateConnection, SERVER_ID };
