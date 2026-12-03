'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../web/realtime_voice.js'), 'utf8');
const options = {
  baseUrl: 'http://127.0.0.1:8010/', scenario: 'Travel plans', role: 'A friend',
  level: 'A2', missionWords: ['visit', 'train'], opening: 'Where would you like to go?',
};

function deferred() {
  let resolve, reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
}

async function settle() { for (let i = 0; i < 50; i++) await Promise.resolve(); }

function stream() {
  const track = {
    enabled: true, muted: false, readyState: 'live', stops: 0,
    stop() { this.stops++; this.readyState = 'ended'; if (this.onended) this.onended(); },
  };
  return { track, getTracks() { return [track]; }, getAudioTracks() { return [track]; } };
}

function pcm(values) {
  const buffer = Buffer.alloc(values.length * 2);
  values.forEach((value, i) => buffer.writeInt16LE(value, i * 2));
  return buffer.toString('base64');
}

function harness(overrides = {}) {
  const events = [], calls = [], sockets = [], contexts = [], timers = new Map();
  const blobs = new Map(), revoked = [], worklets = [], audios = [];
  const documentListeners = new Map();
  const mic = stream();
  let nextTimer = 0, nextBlob = 0, micRequests = 0, micConstraints;

  class Node {
    constructor() { this.connections = []; this.disconnects = 0; }
    connect(target) { this.connections.push(target); }
    disconnect() { this.disconnects++; this.connections = []; }
  }
  class Context {
    constructor() {
      this.sampleRate = overrides.sampleRate || 48000;
      this.currentTime = 0;
      this.state = 'suspended';
      this.destination = {};
      this.sources = []; this.buffers = []; this.processors = []; this.gains = []; this.inputs = [];
      if (overrides.worklet) this.audioWorklet = { addModule: async (url) => {
        this.moduleUrl = url;
        if (overrides.workletModule) await overrides.workletModule();
        if (overrides.workletError) throw new Error('CSP refused worklet');
      } };
      contexts.push(this);
    }
    resume() {
      this.resumed = true; this.resumeCount = (this.resumeCount || 0) + 1;
      if (!overrides.suspended && !this.resumeBlocked) this.state = 'running';
      return Promise.resolve();
    }
    close() { this.closed = true; this.state = 'closed'; if (this.onstatechange) this.onstatechange(); return Promise.resolve(); }
    createMediaStreamSource(input) { const node = new Node(); node.input = input; this.inputs.push(node); return node; }
    createGain() { const node = new Node(); node.gain = { value: 1 }; this.gains.push(node); return node; }
    createScriptProcessor(size, inputs, outputs) {
      const node = new Node(); Object.assign(node, { size, inputs, outputs });
      node.audio = (samples) => { if (node.onaudioprocess) node.onaudioprocess({ inputBuffer: { getChannelData: () => samples } }); };
      this.processors.push(node); return node;
    }
    createBuffer(channels, length, sampleRate) {
      const data = new Float32Array(length);
      const buffer = { channels, length, sampleRate, duration: length / sampleRate, getChannelData: () => data };
      this.buffers.push(buffer); return buffer;
    }
    createBufferSource() {
      const node = new Node();
      node.stops = 0;
      node.start = (when) => { node.startAt = when; };
      node.stop = () => { node.stops++; if (node.onended) node.onended(); };
      node.end = () => { this.currentTime = Math.max(this.currentTime, node.startAt + node.buffer.duration); if (node.onended) node.onended(); };
      this.sources.push(node); return node;
    }
  }
  class WorkletNode extends Node {
    constructor(context, name, configuration) {
      super(); this.context = context; this.name = name; this.configuration = configuration;
      this.port = {
        sent: [], postMessage(message) { this.sent.push(message); }, close() { this.closed = true; },
      };
      this.audio = (samples) => { if (this.port.onmessage) this.port.onmessage({ data: samples }); };
      worklets.push(this);
    }
  }
  class Socket {
    constructor(url) { this.url = url; this.readyState = 0; this.sent = []; this.bufferedAmount = 0; sockets.push(this); }
    send(raw) { if (overrides.sendError) throw new Error('Raw secret'); this.sent.push(JSON.parse(raw)); }
    close() { this.closed = true; this.readyState = 3; if (this.onclose) this.onclose({ reason: 'Raw secret' }); }
    open() { this.readyState = 1; if (this.onopen) this.onopen(); }
    event(event) { if (this.onmessage) this.onmessage({ data: JSON.stringify(event) }); }
    error() { if (this.onerror) this.onerror({ message: 'Raw secret' }); }
  }
  class BrowserURL extends URL {}
  BrowserURL.createObjectURL = (blob) => { const url = 'blob:test-' + (++nextBlob); blobs.set(url, blob); return url; };
  BrowserURL.revokeObjectURL = (url) => { revoked.push(url); };

  const context = {
    URL: BrowserURL, AbortController, Blob, Float32Array,
    AudioContext: overrides.noAudioContext ? undefined : Context,
    AudioWorkletNode: overrides.worklet ? WorkletNode : undefined,
    WebSocket: overrides.noWebSocket ? undefined : Socket,
    atob: (value) => Buffer.from(value, 'base64').toString('binary'),
    btoa: (value) => Buffer.from(value, 'binary').toString('base64'),
    navigator: { mediaDevices: { getUserMedia(constraints) {
      micRequests++; micConstraints = constraints;
      return overrides.microphone ? overrides.microphone() : Promise.resolve(mic);
    } } },
    document: {
      hidden: false, visibilityState: 'visible',
      addEventListener(type, callback) { documentListeners.set(type, callback); },
      removeEventListener(type, callback) { if (documentListeners.get(type) === callback) documentListeners.delete(type); },
      body: { appendChild() {} },
      createElement() {
        const audio = { setAttribute() {}, pause() { this.paused = true; }, remove() { this.removed = true; } };
        audios.push(audio); return audio;
      },
    },
    setTimeout(callback, delay) { const id = ++nextTimer; timers.set(id, { callback, delay }); return id; },
    clearTimeout(id) { timers.delete(id); },
    async fetch(url, init) {
      calls.push({ url, init });
      if (overrides.fetch) return overrides.fetch(url, init);
      return { ok: true, async json() { return { configured: true, provider: 'gemini', transport: 'websocket' }; } };
    },
  };
  vm.runInNewContext(source, context, { filename: 'realtime_voice.js' });
  return {
    api: context.capyRealtime, events, calls, sockets, contexts, timers, mic, worklets, blobs, revoked, audios, documentListeners,
    get micRequests() { return micRequests; }, get micConstraints() { return micConstraints; },
    start(startOptions = options) { return context.capyRealtime.start(startOptions, (value) => events.push(JSON.parse(value))); },
    timeout(delay) {
      const found = [...timers].find(([, timer]) => timer.delay === delay);
      assert.ok(found, 'Missing timer ' + delay); timers.delete(found[0]); found[1].callback();
    },
    input(samples) { (worklets[0] || contexts[0].processors[0]).audio(samples); },
    visibility(hidden) {
      context.document.hidden = hidden; context.document.visibilityState = hidden ? 'hidden' : 'visible';
      const callback = documentListeners.get('visibilitychange'); if (callback) callback();
    },
    transcripts() { return events.filter((event) => event.type === 'transcript'); },
    statuses() { return events.filter((event) => event.type === 'status').map((event) => event.status); },
    audioFrames() { return sockets[0].sent.filter((event) => event.realtimeInput && event.realtimeInput.audio); },
  };
}

async function connected(h) {
  const start = h.start(); await settle(); h.sockets[0].open();
  h.sockets[0].event({ setupComplete: {} }); await start; return h.sockets[0];
}

test('Gemini works without RTCPeerConnection and uses only the backend websocket', async () => {
  const h = harness();
  assert.equal(h.api.supported, true);
  const start = h.start();
  assert.equal(h.contexts[0].resumed, true, 'audio unlocked during the original click');
  await settle();
  assert.equal(h.calls.length, 1);
  assert.equal(h.micConstraints.audio.channelCount, 1);
  assert.equal(h.micConstraints.audio.echoCancellation, true);
  const socket = h.sockets[0];
  assert.equal(socket.url, 'ws://127.0.0.1:8010/api/v1/realtime/gemini');
  h.input(new Float32Array(960).fill(1));
  assert.equal(socket.sent.length, 0, 'never send audio before setupComplete');
  socket.open();
  assert.deepEqual(socket.sent, [{
    scenario: options.scenario, role: options.role, level: options.level,
    mission_words: options.missionWords, opening: options.opening,
  }]);
  socket.event({ setupComplete: {} }); await start;
  socket.event({ setupComplete: {} });
  assert.deepEqual(h.statuses(), ['connecting', 'listening']);
  assert.equal(socket.sent.length, 1, 'backend initiates the opening exactly once');
  assert.equal(h.contexts[0].gains[0].gain.value, 0, 'do not monitor microphone through speakers');
  h.api.stop();
});

test('HTTPS backend uses WSS with no credentials in the URL', async () => {
  const h = harness();
  const start = h.start({ ...options, baseUrl: 'https://example.test/backend' });
  await settle();
  assert.equal(h.sockets[0].url, 'wss://example.test/backend/api/v1/realtime/gemini');
  h.api.stop(); await assert.rejects(start, { name: 'AbortError' });
});

test('48kHz capture is resampled into genuine 16kHz signed little-endian PCM packets', async () => {
  const h = harness(); await connected(h);
  const input = new Float32Array(960); input.fill(1, 0, 480); input.fill(-1, 480);
  h.input(input);
  const frames = h.audioFrames(); assert.equal(frames.length, 1);
  assert.equal(frames[0].realtimeInput.audio.mimeType, 'audio/pcm;rate=16000');
  const bytes = Buffer.from(frames[0].realtimeInput.audio.data, 'base64');
  assert.equal(bytes.length, 640);
  for (let i = 0; i < 320; i++) assert.equal(bytes.readInt16LE(i * 2), i < 160 ? 32767 : -32768);
  h.api.stop();
});

test('44.1kHz fractional resampling preserves packet boundaries across callbacks', async () => {
  const h = harness({ sampleRate: 44100 }); await connected(h);
  h.input(new Float32Array(441).fill(0.5)); assert.equal(h.audioFrames().length, 0);
  h.input(new Float32Array(441).fill(0.5)); assert.equal(h.audioFrames().length, 1);
  const bytes = Buffer.from(h.audioFrames()[0].realtimeInput.audio.data, 'base64');
  assert.equal(bytes.length, 640);
  for (let i = 0; i < 320; i++) assert.ok(Math.abs(bytes.readInt16LE(i * 2) - 16384) <= 1);
  h.api.stop();
});

test('mute sends audioStreamEnd once and discards buffered microphone samples', async () => {
  const h = harness(); const socket = await connected(h);
  h.input(new Float32Array(900).fill(1));
  h.api.setMuted(true); h.api.setMuted(true);
  assert.equal(h.mic.track.enabled, false);
  h.input(new Float32Array(960).fill(1));
  assert.equal(h.audioFrames().length, 0);
  assert.equal(socket.sent.filter((event) => event.realtimeInput && event.realtimeInput.audioStreamEnd).length, 1);
  h.api.setMuted(false); assert.equal(h.mic.track.enabled, true);
  h.input(new Float32Array(900).fill(-1)); assert.equal(h.audioFrames().length, 0);
  h.input(new Float32Array(60).fill(-1)); assert.equal(h.audioFrames().length, 1);
  assert.equal(Buffer.from(h.audioFrames()[0].realtimeInput.audio.data, 'base64').readInt16LE(0), -32768);
  h.api.stop();
});

test('all audio and transcript parts in a mixed event are processed and playback drains before listening', async () => {
  const h = harness(); const socket = await connected(h);
  socket.event({ serverContent: {
    inputTranscription: { text: 'I want to visit Hue.' },
    outputTranscription: { text: 'How will you get there?' },
    modelTurn: { parts: [
      { thought: true, text: 'Hidden reasoning' },
      { text: 'Fallback transcript must not be duplicated.' },
      { inlineData: { mimeType: 'audio/pcm;rate=24000', data: pcm([-32768, 0, 32767]) } },
      { inlineData: { mimeType: 'audio/pcm;rate=24000', data: pcm([16384, -16384]) } },
    ] },
    generationComplete: true, turnComplete: true, interactionStatus: 'IDLE',
  } });
  const context = h.contexts[0];
  assert.equal(context.buffers.length, 2);
  assert.equal(context.buffers[0].sampleRate, 24000);
  assert.deepEqual(Array.from(context.buffers[0].getChannelData(0)), [-1, 0, 32767 / 32768]);
  assert.ok(context.sources[1].startAt >= context.sources[0].startAt + context.buffers[0].duration);
  assert.equal(h.statuses().at(-1), 'speaking');
  assert.deepEqual(h.transcripts().map(({ isUser, text }) => ({ isUser, text })), [
    { isUser: true, text: 'I want to visit Hue.' }, { isUser: false, text: 'How will you get there?' },
  ]);
  context.sources[0].end(); assert.equal(h.statuses().at(-1), 'speaking');
  context.sources[1].end(); assert.equal(h.statuses().at(-1), 'listening');
  h.api.stop();
});

test('interruption stops every queued source immediately and never sends a competing cancel', async () => {
  const h = harness(); const socket = await connected(h);
  socket.event({ serverContent: { outputTranscription: { text: 'Let us plan' }, modelTurn: { parts: [
    { inlineData: { data: pcm([100, 200]) } }, { inlineData: { data: pcm([300, 400]) } },
  ] } } });
  const sources = h.contexts[0].sources;
  socket.event({ serverContent: { interrupted: true } });
  assert.equal(sources.every((node) => node.stops === 1 && node.disconnects === 1), true);
  assert.equal(h.statuses().at(-1), 'listening');
  assert.equal(socket.sent.length, 1);
  socket.event({ serverContent: { turnComplete: true } });
  assert.equal(h.transcripts().length, 1);
  assert.equal(h.transcripts()[0].text, 'Let us plan');
  h.api.stop();
});

test('transcript fragments finish once per turn while identical sentences in later turns remain visible', async () => {
  const h = harness(); const socket = await connected(h);
  for (let turn = 0; turn < 2; turn++) {
    socket.event({ serverContent: { inputTranscription: { text: 'By ' } } });
    socket.event({ serverContent: { inputTranscription: { text: 'train.' } } });
    socket.event({ serverContent: { outputTranscription: { text: 'Great ' } } });
    socket.event({ serverContent: { outputTranscription: { text: 'idea!' }, turnComplete: true } });
    socket.event({ serverContent: { turnComplete: true } });
  }
  assert.deepEqual(h.transcripts().map((event) => event.text), ['By train.', 'Great idea!', 'By train.', 'Great idea!']);
  assert.equal(new Set(h.transcripts().map((event) => event.id)).size, 4);
  h.api.stop();
});

test('an interrupted event includes its last transcript chunk without playing stale audio', async () => {
  const h = harness(); const socket = await connected(h);
  socket.event({ serverContent: { outputTranscription: { text: 'Take the ' }, modelTurn: { parts: [{ inlineData: { data: pcm([1, 2]) } }] } } });
  socket.event({ serverContent: { interrupted: true, outputTranscription: { text: 'train.' }, modelTurn: { parts: [{ inlineData: { data: pcm([3, 4]) } }] } } });
  socket.event({ serverContent: { turnComplete: true } });
  assert.equal(h.contexts[0].sources.length, 1);
  assert.equal(h.contexts[0].sources[0].stops, 1);
  assert.deepEqual(h.transcripts().map((event) => event.text), ['Take the train.']);
  h.api.stop();
});

test('late input transcription is shown even when it arrives after turnComplete', async () => {
  const h = harness(); const socket = await connected(h);
  socket.event({ serverContent: { turnComplete: true } });
  socket.event({ serverContent: { inputTranscription: { text: 'I prefer the train.' } } });
  h.timeout(900);
  assert.equal(h.transcripts()[0].text, 'I prefer the train.');
  assert.equal(h.statuses().at(-1), 'listening');
  h.api.stop();
});

test('late transcription does not erase a newer authoritative IN_PROGRESS state', async () => {
  const h = harness(); const socket = await connected(h);
  socket.event({ serverContent: { turnComplete: true, interactionStatus: 'IDLE' } });
  socket.event({ serverContent: { turnComplete: true, interactionStatus: 'IN_PROGRESS' } });
  socket.event({ serverContent: { inputTranscription: { text: 'Can I travel tomorrow?' } } });
  h.timeout(900);
  assert.equal(h.transcripts()[0].text, 'Can I travel tomorrow?');
  assert.equal(h.statuses().at(-1), 'thinking');
  h.api.stop();
});

test('ending a call retains the last transcript and tolerates a reentrant end callback', async () => {
  const h = harness();
  const start = h.api.start(options, (raw) => {
    const event = JSON.parse(raw); h.events.push(event);
    if (event.type === 'status' && event.status === 'ended') h.api.stop();
  });
  await settle(); h.sockets[0].open(); h.sockets[0].event({ setupComplete: {} }); await start;
  h.sockets[0].event({ serverContent: { inputTranscription: { text: 'Thank you.' } } });
  h.api.stop();
  assert.equal(h.transcripts()[0].text, 'Thank you.');
  assert.equal(h.mic.track.stops, 1);
  assert.equal(h.timers.size, 0);
});

test('IN_PROGRESS turn completion stays thinking after its queued audio finishes', async () => {
  const h = harness(); const socket = await connected(h);
  socket.event({ serverContent: { modelTurn: { parts: [{ inlineData: { data: pcm([1, 2]) } }] }, turnComplete: true, interactionStatus: 'IN_PROGRESS' } });
  h.contexts[0].sources[0].end(); assert.equal(h.statuses().at(-1), 'thinking');
  socket.event({ serverContent: { turnComplete: true, interactionStatus: 'IDLE' } });
  assert.equal(h.statuses().at(-1), 'listening');
  h.api.stop();
});

test('AudioWorklet capture is preferred, transfers PCM and releases its blob URL and port', async () => {
  const h = harness({ worklet: true }); await connected(h);
  assert.equal(h.worklets.length, 1); assert.equal(h.contexts[0].processors.length, 0);
  assert.deepEqual(h.revoked, ['blob:test-1']);
  h.input(new Float32Array(960).fill(0.5)); assert.equal(h.audioFrames().length, 1);
  h.api.setMuted(true); assert.equal(h.worklets[0].port.sent[0].type, 'reset');
  h.api.stop();
  assert.equal(h.worklets[0].port.closed, true); assert.equal(h.worklets[0].disconnects, 1);
});

test('generated worklet batches real input frames and clears partial input on mute', async () => {
  const h = harness({ worklet: true }); await connected(h);
  const code = await h.blobs.get('blob:test-1').text();
  let Processor;
  class Base {
    constructor() { this.port = { sent: [], postMessage(value) { this.sent.push(value); } }; }
  }
  vm.runInNewContext(code, { AudioWorkletProcessor: Base, Float32Array, registerProcessor(name, constructor) { assert.equal(name, 'capy-pcm-capture'); Processor = constructor; } });
  const processor = new Processor();
  processor.process([[new Float32Array(1024).fill(1)]]);
  processor.port.onmessage({ data: { type: 'reset' } });
  processor.process([[new Float32Array(2048).fill(-0.5)]]);
  assert.equal(processor.port.sent.length, 1);
  assert.equal(processor.port.sent[0].length, 2048);
  assert.equal(processor.port.sent[0].every((sample) => sample === -0.5), true);
  h.api.stop();
});

test('worklet load failure safely falls back to ScriptProcessor', async () => {
  const h = harness({ worklet: true, workletError: true }); await connected(h);
  assert.equal(h.worklets.length, 0); assert.equal(h.contexts[0].processors.length, 1);
  assert.deepEqual(h.revoked, ['blob:test-1']);
  h.input(new Float32Array(960)); assert.equal(h.audioFrames().length, 1);
  h.api.stop();
});

test('stop closes sockets, playback, capture graph and all media with no late callbacks', async () => {
  const h = harness(); const socket = await connected(h);
  socket.event({ serverContent: { modelTurn: { parts: [{ inlineData: { data: pcm([1, 2]) } }] } } });
  const late = socket.onmessage, context = h.contexts[0];
  h.api.stop(); h.api.stop();
  const count = h.events.length;
  late({ data: JSON.stringify({ serverContent: { outputTranscription: { text: 'Late answer' }, turnComplete: true } }) });
  assert.equal(h.events.length, count); assert.equal(h.events.at(-1).status, 'ended');
  assert.equal(socket.closed, true); assert.equal(h.mic.track.stops, 1);
  assert.equal(context.processors[0].onaudioprocess, null);
  assert.equal(context.inputs[0].disconnects, 1); assert.equal(context.gains[0].disconnects, 1);
  assert.equal(context.sources[0].stops, 1); assert.equal(context.closed, true);
  assert.equal(h.timers.size, 0); assert.equal(h.calls[0].init.signal.aborted, true);
});

test('stop during microphone permission releases a late-granted stream', async () => {
  const permission = deferred(); const h = harness({ microphone: () => permission.promise });
  const start = h.start(); await settle(); h.api.stop();
  await assert.rejects(start, { name: 'AbortError' });
  permission.resolve(h.mic); await settle();
  assert.equal(h.mic.track.stops, 1); assert.equal(h.sockets.length, 0);
});

test('stop while worklet loads revokes the URL and never creates a socket or capture graph', async () => {
  const module = deferred(); const h = harness({ worklet: true, workletModule: () => module.promise });
  const start = h.start(); await settle(); h.api.stop();
  await assert.rejects(start, { name: 'AbortError' }); module.resolve(); await settle();
  assert.deepEqual(h.revoked, ['blob:test-1']); assert.equal(h.sockets.length, 0);
  assert.equal(h.worklets.length, 0); assert.equal(h.contexts[0].inputs.length, 0);
});

test('timeout before setup closes pending socket and ignores a late acknowledgement', async () => {
  const h = harness(); const start = h.start(); await settle();
  const socket = h.sockets[0], late = socket.onmessage;
  socket.open(); h.timeout(30000); await assert.rejects(start, /quá lâu/);
  const count = h.events.length; late({ data: '{"setupComplete":{}}' });
  assert.equal(h.events.length, count); assert.equal(h.mic.track.stops, 1); assert.equal(socket.closed, true);
});

test('a replacement session isolates old socket callbacks and releases old audio', async () => {
  const firstMic = stream(), nextMic = stream(); let requests = 0;
  const h = harness({ microphone: () => Promise.resolve(++requests === 1 ? firstMic : nextMic) });
  const old = h.start(); await settle(); const oldSocket = h.sockets[0], late = oldSocket.onmessage;
  const fresh = h.start(); await assert.rejects(old, { name: 'AbortError' }); await settle();
  const socket = h.sockets[1]; socket.open(); socket.event({ setupComplete: {} }); await fresh;
  const count = h.events.length; late({ data: '{"type":"error","message":"late"}' });
  assert.equal(h.events.length, count); assert.equal(oldSocket.closed, true); assert.equal(h.contexts[0].closed, true);
  assert.equal(firstMic.track.stops, 1); assert.equal(nextMic.track.stops, 0);
  h.api.stop(); assert.equal(nextMic.track.stops, 1);
});

test('proxy configuration errors are actionable and raw upstream errors are hidden', async () => {
  const h = harness(); const start = h.start(); await settle(); h.sockets[0].open();
  h.sockets[0].event({ type: 'error', message: 'Gemini đã hết hạn mức. Hãy thử lại sau.' });
  await assert.rejects(start, /hết hạn mức/); assert.equal(h.mic.track.stops, 1);
  const other = harness(); const socket = await connected(other);
  socket.event({ error: { message: 'Raw secret api key' } });
  assert.equal(other.events.at(-1).type, 'error'); assert.doesNotMatch(other.events.at(-1).message, /secret/);
  assert.equal(other.contexts[0].closed, true);
});

test('socket failure and outbound backpressure release resources without leaking raw details', async () => {
  const h = harness(); const socket = await connected(h); socket.error();
  assert.equal(h.events.at(-1).type, 'error'); assert.doesNotMatch(h.events.at(-1).message, /secret/);
  assert.equal(h.mic.track.stops, 1);
  const slow = harness(); const slowSocket = await connected(slow); slowSocket.bufferedAmount = 262145;
  slow.input(new Float32Array(960)); assert.match(slow.events.at(-1).message, /quá chậm/);
  assert.equal(slowSocket.closed, true);
});

test('suspended audio cannot silently connect and microphone denial is recoverable', async () => {
  const h = harness({ suspended: true }); await assert.rejects(h.start(), /cho phép âm thanh/);
  assert.equal(h.mic.track.stops, 1); assert.equal(h.sockets.length, 0);
  const denied = harness({ microphone: () => Promise.reject(Object.assign(new Error('private'), { name: 'NotAllowedError' })) });
  await assert.rejects(denied.start(), /cho phép micro/); assert.equal(denied.contexts[0].closed, true);
});

test('Gemini requires Web Audio but does not request the mic when unavailable', async () => {
  const h = harness({ noAudioContext: true });
  assert.equal(h.api.supported, false);
  await assert.rejects(h.start(), /chưa hỗ trợ/); assert.equal(h.micRequests, 0);
});

test('a disconnected physical microphone ends the call with recovery feedback and removes listeners', async () => {
  const h = harness(); const socket = await connected(h);
  const ended = h.mic.track.onended, contextChanged = h.contexts[0].onstatechange;
  h.mic.track.readyState = 'ended'; ended();
  assert.equal(h.events.at(-1).type, 'error'); assert.match(h.events.at(-1).message, /Micro đã bị ngắt/);
  assert.equal(socket.closed, true); assert.equal(h.contexts[0].closed, true);
  assert.equal(h.mic.track.onended, null); assert.equal(h.mic.track.onmute, null); assert.equal(h.mic.track.onunmute, null);
  assert.equal(h.contexts[0].onstatechange, null); assert.equal(h.documentListeners.size, 0);
  assert.equal(h.mic.track.stops, 1); assert.equal(h.timers.size, 0);
  const before = h.events.length; ended(); contextChanged(); assert.equal(h.events.length, before);
});

test('a temporary source mute recovers during its grace period without disconnecting AI', async () => {
  const h = harness(); const socket = await connected(h);
  h.mic.track.muted = true; h.mic.track.onmute();
  assert.equal(h.statuses().at(-1), 'connecting'); assert.equal(h.timers.size, 1);
  h.mic.track.muted = false; h.mic.track.onunmute();
  assert.equal(h.statuses().at(-1), 'listening'); assert.equal(h.timers.size, 0);
  assert.equal(socket.closed, undefined);
  h.input(new Float32Array(960).fill(0.5)); assert.equal(h.audioFrames().length, 1);
  h.api.stop();
});

test('a source that stays muted fails clearly rather than waiting silently forever', async () => {
  const h = harness(); const socket = await connected(h);
  h.mic.track.muted = true; h.mic.track.onmute(); h.timeout(4000);
  assert.equal(h.events.at(-1).type, 'error'); assert.match(h.events.at(-1).message, /tạm ngưng/);
  assert.equal(socket.closed, true); assert.equal(h.mic.track.stops, 1); assert.equal(h.timers.size, 0);
});

test('a visible interrupted audio context resumes and continues real PCM input and output', async () => {
  const h = harness(); const socket = await connected(h); const context = h.contexts[0];
  context.state = 'interrupted'; context.onstatechange(); await settle();
  assert.equal(context.resumeCount, 2); assert.equal(context.state, 'running');
  assert.equal(h.statuses().at(-1), 'listening'); assert.equal(h.timers.size, 0);
  h.input(new Float32Array(960).fill(0.5)); assert.equal(h.audioFrames().length, 1);
  socket.event({ serverContent: { modelTurn: { parts: [{ inlineData: { data: pcm([10, 20]) } }] }, turnComplete: true } });
  assert.equal(h.statuses().at(-1), 'speaking'); context.sources[0].end();
  assert.equal(h.statuses().at(-1), 'listening'); h.api.stop();
});

test('unrecoverable suspended audio never claims to be speaking and fails within a bounded wait', async () => {
  const h = harness(); const socket = await connected(h); const context = h.contexts[0];
  context.resumeBlocked = true; context.state = 'suspended'; context.onstatechange();
  socket.event({ serverContent: { modelTurn: { parts: [{ inlineData: { data: pcm([10, 20]) } }] } } });
  assert.equal(h.statuses().at(-1), 'connecting'); assert.equal(context.resumeCount, 2, 'one resume while pending');
  await settle(); h.timeout(4000);
  assert.equal(h.events.at(-1).type, 'error'); assert.match(h.events.at(-1).message, /tạm dừng/);
  assert.equal(socket.closed, true); assert.equal(context.sources[0].stops, 1); assert.equal(h.timers.size, 0);
});

test('hidden suspended audio waits for visibility before resuming and clears its deadline', async () => {
  const h = harness(); await connected(h); const context = h.contexts[0];
  h.visibility(true); context.state = 'suspended'; context.onstatechange();
  assert.equal(context.resumeCount, 1); assert.equal(h.statuses().at(-1), 'connecting');
  h.visibility(false); await settle();
  assert.equal(context.resumeCount, 2); assert.equal(context.state, 'running');
  assert.equal(h.statuses().at(-1), 'listening'); assert.equal(h.timers.size, 0);
  h.api.stop(); assert.equal(h.documentListeners.size, 0);
});

test('a worklet processor failure releases media and reports a safe reconnect action', async () => {
  const h = harness({ worklet: true }); const socket = await connected(h);
  const failed = h.worklets[0].onprocessorerror;
  failed({ message: 'Private worklet exception' });
  assert.equal(h.events.at(-1).type, 'error'); assert.match(h.events.at(-1).message, /Bộ thu âm bị gián đoạn/);
  assert.doesNotMatch(h.events.at(-1).message, /Private/);
  assert.equal(socket.closed, true); assert.equal(h.mic.track.stops, 1);
  assert.equal(h.worklets[0].onprocessorerror, null); assert.equal(h.worklets[0].port.closed, true);
  const count = h.events.length; failed({}); assert.equal(h.events.length, count);
});

test('stopping during a pending audio resume cancels recovery and ignores its late result', async () => {
  const h = harness(); await connected(h); const context = h.contexts[0]; const resumed = deferred();
  context.resume = () => resumed.promise;
  context.state = 'suspended'; context.onstatechange();
  assert.equal(h.timers.size, 1); h.api.stop(); const count = h.events.length;
  resumed.resolve(); await settle();
  assert.equal(h.events.length, count); assert.equal(h.timers.size, 0);
  assert.equal(context.onstatechange, null); assert.equal(h.documentListeners.size, 0);
});

test('context recovery does not hide a simultaneously unavailable microphone', async () => {
  const h = harness(); await connected(h); const context = h.contexts[0];
  h.mic.track.muted = true; h.mic.track.onmute();
  context.state = 'suspended'; context.onstatechange(); await settle();
  assert.equal(context.state, 'running'); assert.equal(h.statuses().at(-1), 'connecting');
  h.mic.track.muted = false; h.mic.track.onunmute();
  assert.equal(h.statuses().at(-1), 'listening'); assert.equal(h.timers.size, 0); h.api.stop();
});
