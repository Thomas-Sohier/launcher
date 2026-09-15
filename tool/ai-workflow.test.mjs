import assert from 'node:assert/strict';
import { test } from 'node:test';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import workflow from '../.pi/extensions/ai-workflow/index.ts';

function harness(entries = []) {
  const commands = {}, events = {}, messages = [], notices = [];
  let tools = ['read', 'bash', 'edit', 'write'];
  let model, thinking, idle = true, approved = true, auth = true;
  const pi = {
    on: (name, fn) => { events[name] = fn; },
    registerCommand: (name, command) => { commands[name] = command.handler; },
    getActiveTools: () => tools,
    getAllTools: () => ['read', 'grep', 'find', 'ls', 'bash', 'edit', 'write'].map(name => ({ name })),
    setActiveTools: value => { tools = value; },
    setModel: async value => { if (auth) model = value; return auth; },
    setThinkingLevel: value => { thinking = value; },
    getThinkingLevel: () => thinking,
    appendEntry: (customType, data) => entries.push({ id: String(entries.length), type: 'custom', customType, data }),
    sendUserMessage: text => messages.push(text),
  };
  const ctx = {
    hasUI: true, cwd: process.cwd(), isIdle: () => idle,
    hasPendingMessages: () => false, isProjectTrusted: () => true,
    modelRegistry: { find: (provider, id) => ({ provider, id }) },
    sessionManager: { getBranch: () => entries, getLeafId: () => entries.at(-1)?.id ?? null },
    ui: { notify: text => notices.push(text), setStatus: () => {},
      editor: async (_title, text) => text, confirm: async () => approved },
  };
  workflow(pi);
  events.session_start({}, ctx);
  return { commands, events, ctx, entries, messages, notices,
    get tools() { return tools; }, get model() { return model; },
    set idle(value) { idle = value; }, set approved(value) { approved = value; },
    set auth(value) { auth = value; },
    final(stopReason = 'stop') {
      entries.push({ id: String(entries.length), type: 'message', message: {
        role: 'assistant', stopReason, content: [{ type: 'text', text: '# Plan validable' }],
      } });
    },
  };
}

test('plan selects Astra, injects role and blocks writing tools', async () => {
  const h = harness();
  await h.commands.plan('Navigation dock', h.ctx);
  assert.equal(h.model.id, 'gpt-6-astra');
  assert.deepEqual(h.tools, ['read', 'grep', 'find', 'ls']);
  assert.deepEqual(h.messages, ['Navigation dock']);
  assert.equal(h.events.tool_call({ toolName: 'bash' }).block, true);
  assert.equal(h.events.tool_call({ toolName: 'custom_writer' }).block, true);
  assert.equal(h.events.tool_call({ toolName: 'read' }), undefined);
  assert.match(h.events.before_agent_start({ systemPrompt: 'Base' }).systemPrompt, /Agent planificateur/);
});

test('dev requires a complete plan and confirmation before enabling Luna', async () => {
  const h = harness();
  await h.commands.dev('', h.ctx);
  assert.equal(h.model, undefined);
  await h.commands.plan('', h.ctx);
  h.final('aborted');
  await h.commands.dev('', h.ctx);
  assert.equal(h.model.id, 'gpt-6-astra');
  h.final();
  h.approved = false;
  await h.commands.dev('', h.ctx);
  assert.equal(h.model.id, 'gpt-6-astra');
  assert.equal(h.messages.length, 0);
  h.approved = true;
  await h.commands.dev('', h.ctx);
  assert.equal(h.model.id, 'gpt-5.6-luna');
  assert.ok(h.tools.includes('write'));
  assert.match(h.messages[0], /# Plan validable/);
  assert.equal(h.events.tool_call({ toolName: 'bash' }), undefined);
});

test('busy or missing authentication does not launch a prompt', async () => {
  const h = harness();
  h.idle = false;
  await h.commands.plan('Test', h.ctx);
  assert.equal(h.model, undefined);
  h.idle = true;
  h.auth = false;
  await h.commands.plan('Test', h.ctx);
  assert.equal(h.messages.length, 0);
  assert.deepEqual(h.tools, ['read', 'bash', 'edit', 'write']);
});

test('reload restores read-only state; tree navigation clears it', async () => {
  const h = harness();
  await h.commands.plan('', h.ctx);
  const resumed = harness(h.entries);
  assert.deepEqual(resumed.tools, ['read', 'grep', 'find', 'ls']);
  resumed.entries.length = 0;
  resumed.events.session_tree({}, resumed.ctx);
  assert.deepEqual(resumed.tools, ['read', 'bash', 'edit', 'write']);
  assert.equal(resumed.events.before_agent_start({ systemPrompt: 'Base' }), undefined);
});

test('plan-save exports without overwriting; dev can import the file', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'pi-workflow-'));
  try {
    const h = harness();
    await h.commands.plan('', h.ctx);
    h.final();
    const file = join(dir, 'plan with spaces.md');
    await h.commands['plan-save'](file, h.ctx);
    assert.equal(readFileSync(file, 'utf8'), '# Plan validable\n');
    await h.commands['plan-save'](file, h.ctx);
    assert.match(h.notices.at(-1), /EEXIST/);
    const dev = harness();
    await dev.commands.dev(file, dev.ctx);
    assert.equal(dev.model.id, 'gpt-5.6-luna');
  } finally { rmSync(dir, { recursive: true, force: true }); }
});
