#!/usr/bin/env node
/**
 * Minimal DevEco CodeGenie MCP client used by this repository.
 *
 * The DevEco MCP server (codegenie-mcp-server.exe) speaks MCP over stdio.
 * DSH does not currently expose those tools directly, so this script spawns the
 * server, performs the MCP handshake and forwards tools/call requests.
 *
 * Usage:
 *   node tools/deveco-mcp.mjs list
 *   node tools/deveco-mcp.mjs sync   [--project <dir>]
 *   node tools/deveco-mcp.mjs check  <file...>
 *   node tools/deveco-mcp.mjs build  [--module entry@default|entry@ohosTest] [--clean] [--log <path>]
 *   node tools/deveco-mcp.mjs call   <toolName> [jsonArgs]
 */
import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const DEVECO_PATH = process.env.DEVECO_PATH || 'C:\\Program Files\\Huawei\\DevEco Studio';
const SERVER_BINARY =
  process.env.DEVECO_MCP_BIN ||
  'C:\\Users\\马群\\.codex\\mcp\\deveco\\node_modules\\@deveco-codegenie\\mcp-win32-x64\\bin\\codegenie-mcp-server.exe';

const toolGroupEnv = process.env.ADDITIONAL_TOOL_GROUPS;

function argValue(flag, fallback) {
  const index = process.argv.indexOf(flag);
  return index >= 0 ? process.argv[index + 1] : fallback;
}

export function buildProjectArgs(argv) {
  const option = (flag, fallback) => {
    const index = argv.indexOf(flag);
    if (index < 0) return fallback;
    if (!argv[index + 1] || argv[index + 1].startsWith('--')) throw new Error(`Missing value: ${flag}`);
    return argv[index + 1];
  };
  const module = option('--module', 'entry@default');
  if (!/^[A-Za-z0-9_-]+(?:@[A-Za-z0-9_-]+)?$/.test(module)) throw new Error('Invalid --module');
  const logPath = option('--log');
  return { module, build_mode: option('--mode', 'debug'), clean: argv.includes('--clean'),
    ...(logPath ? { log_path: logPath } : {}) };
}

const projectRoot = path.resolve(argValue('--project', process.env.PROJECT_PATH || process.cwd()));

function stripVerboseArgs(argv) {
  const result = [];
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--project') {
      i += 1;
      continue;
    }
    result.push(argv[i]);
  }
  return result;
}

class DevEcoMcpClient {
  constructor() {
    this.child = null;
    this.pending = new Map();
    this.sequence = 0;
    this.stderr = '';
    this.exited = false;
  }

  start() {
    if (!existsSync(SERVER_BINARY)) {
      throw new Error(`DevEco MCP server not found: ${SERVER_BINARY}`);
    }
    this.child = spawn(SERVER_BINARY, [], {
      cwd: projectRoot,
      env: {
        ...process.env,
        DEVECO_PATH,
        PROJECT_PATH: projectRoot,
        ...(toolGroupEnv ? { ADDITIONAL_TOOL_GROUPS: toolGroupEnv } : {}),
      },
      windowsHide: true,
      stdio: ['pipe', 'pipe', 'pipe'],
    });

    this.child.stderr.on('data', (chunk) => {
      this.stderr = (this.stderr + chunk.toString()).slice(-20000);
    });
    this.child.on('error', (error) => {
      for (const entry of this.pending.values()) entry.reject(error);
      this.pending.clear();
    });
    this.child.on('exit', (code) => {
      this.exited = true;
      for (const entry of this.pending.values()) {
        entry.reject(new Error(`DevEco MCP server exited (${code})\n${this.stderr}`));
      }
      this.pending.clear();
    });

    createInterface({ input: this.child.stdout }).on('line', (line) => this.onLine(line));
  }

  onLine(line) {
    let message;
    try {
      message = JSON.parse(line);
    } catch {
      process.stderr.write(line + '\n');
      return;
    }
    if (message.method && message.id !== undefined) {
      if (message.method === 'roots/list') {
        this.send({
          id: message.id,
          result: {
            roots: [{ uri: pathToFileURL(projectRoot).href, name: path.basename(projectRoot) }],
          },
        });
      } else if (message.method === 'ping') {
        this.send({ id: message.id, result: {} });
      } else {
        this.send({ id: message.id, error: { code: -32601, message: `Unsupported: ${message.method}` } });
      }
      return;
    }
    const entry = this.pending.get(message.id);
    if (!entry) return;
    this.pending.delete(message.id);
    clearTimeout(entry.timer);
    if (message.error) entry.reject(new Error(JSON.stringify(message.error)));
    else entry.resolve(message.result);
  }

  send(payload) {
    if (this.exited) return;
    this.child.stdin.write(JSON.stringify({ jsonrpc: '2.0', ...payload }) + '\n');
  }

  request(method, params = {}, timeoutMs = 600000) {
    const id = ++this.sequence;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`Timeout after ${timeoutMs} ms: ${method}`));
      }, timeoutMs);
      this.pending.set(id, { resolve, reject, timer });
      this.send({ id, method, params });
    });
  }

  async connect() {
    this.start();
    const initialization = await this.request('initialize', {
      protocolVersion: '2024-11-05',
      capabilities: { roots: { listChanged: false } },
      clientInfo: { name: 'space-studio-deveco-client', version: '1.0.0' },
    });
    this.send({ method: 'notifications/initialized' });
    return initialization;
  }

  async callTool(name, args = {}) {
    return this.request('tools/call', { name, arguments: args });
  }

  close() {
    try {
      this.child?.stdin.end();
      this.child?.kill();
    } catch {
      /* best effort */
    }
  }
}

function contentToText(result) {
  const parts = (result?.content || [])
    .filter((part) => part.type === 'text')
    .map((part) => part.text);
  return parts.join('\n');
}

function printResult(result) {
  if (result?.isError) {
    console.error(contentToText(result) || JSON.stringify(result, null, 2));
    process.exitCode = 1;
    return;
  }
  const text = contentToText(result);
  console.log(text || JSON.stringify(result, null, 2));
}

async function main() {
  const argv = stripVerboseArgs(process.argv.slice(2));
  const command = argv[0];
  const client = new DevEcoMcpClient();
  try {
    const init = await client.connect();
    console.error(
      `[deveco-mcp] ${init.serverInfo?.name} ${init.serverInfo?.version} · project=${projectRoot}`,
    );

    if (command === 'list') {
      const catalog = await client.request('tools/list', {});
      console.log(catalog.tools.map((tool) => tool.name).join('\n'));
      console.log(`\n${catalog.tools.length} tools`);
      return;
    }

    if (command === 'sync') {
      const logPath = argValue('--log');
      const result = await client.callTool('project_sync', {
        product: 'default',
        skip_ohpm_install: argv.includes('--skip-ohpm'),
        ...(logPath ? { log_path: logPath } : {}),
      });
      printResult(result);
      return;
    }

    if (command === 'check') {
      const files = argv.slice(1).map((file) => path.resolve(file));
      if (files.length === 0) throw new Error('check requires at least one .ets file');
      // The ArkTS language service lives in the same server process and needs a
      // project sync before it can answer diagnostics.
      await client.callTool('project_sync', { product: 'default', skip_ohpm_install: true }, 600000);
      let result;
      for (let attempt = 0; attempt < 20; attempt += 1) {
        result = await client.callTool('check_ets_files', { files }, 600000);
        const text = contentToText(result);
        if (!result.isError && !text.includes('LSP 正在初始化')) {
          break;
        }
        if (!text.includes('LSP 正在初始化') && !text.includes('LSP未初始化')) {
          break;
        }
        await new Promise((resolve) => setTimeout(resolve, 3000));
      }
      printResult(result);
      return;
    }

    if (command === 'build') {
      const result = await client.callTool(
        'build_project',
        buildProjectArgs(argv),
        900000,
      );
      printResult(result);
      return;
    }

    if (command === 'call') {
      const tool = argv[1];
      if (!tool) throw new Error('call requires a tool name');
      const raw = argv[2] ? JSON.parse(argv[2]) : {};
      const result = await client.callTool(tool, raw);
      printResult(result);
      return;
    }

    throw new Error(`Unknown command: ${command ?? '(none)'}`);
  } catch (error) {
    console.error(error.message);
    if (error.cause) console.error(error.cause);
    process.exitCode = 1;
  } finally {
    client.close();
  }
}

if (process.argv[1] && pathToFileURL(path.resolve(process.argv[1])).href === import.meta.url) main();
