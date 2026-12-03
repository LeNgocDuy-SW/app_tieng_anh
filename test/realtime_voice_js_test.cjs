'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../web/realtime_voice.js'), 'utf8');
const options = {
  baseUrl: 'http://127.0.0.1:8010/',
  scenario: 'Restaurant reservation',
  role: 'Restaurant host',
  level: 'B1',
  missionWords: ['book a table', 'tonight'],
  opening: 'Hello! Would you like to make a reservation?',
};

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
}

function stream() {
  const track = { enabled: true, stops: 0, stop() { this.stops++; } };
  return { track, getTracks() { return [track]; }, getAudioTracks() { return [track]; } };
}

function response(value, status = 200) {
  return {
    ok: status >= 200 && status < 300,
    status,
    async json() { return value; },
    async text() { return value; },
  };
}

async function settle() {
  // Drain promise continuations without waiting for real network or timers.
  for (let i = 0; i < 30; i++) await Promise.resolve();
}

function harness(overrides = {}) {
  const calls = [];
  const events = [];
  const pcs = [];
  const audios = [];
  const contexts = [];
  const timers = new Map();
  const mic = stream();
  let timerId = 0;
  let micRequests = 0;
  let micConstraints;

  class DataChannel {
    constructor() { this.sent = []; this.closed = false; }
    send(value) { this.sent.push(JSON.parse(value)); }
    close() { this.closed = true; if (this.onclose) this.onclose(); }
    open() { if (this.onopen) this.onopen(); }
    event(event) { if (this.onmessage) this.onmessage({ data: JSON.stringify(event) }); }
  }

  class PeerConnection {
    constructor() {
      this.tracks = [];
      this.connectionState = 'new';
      this.iceConnectionState = 'new';
      this.remoteDescriptions = [];
      pcs.push(this);
    }
    addTrack(track, input) { this.tracks.push({ track, input }); }
    createDataChannel(label) { this.channelLabel = label; return this.channel = new DataChannel(); }
    async createOffer() { return { type: 'offer', sdp: 'v=0\r\nmock-offer' }; }
    async setLocalDescription(value) { this.localDescription = value; }
    async setRemoteDescription(value) { this.remoteDescriptions.push(value); }
    close() { this.closed = true; this.connectionState = 'closed'; if (this.onconnectionstatechange) this.onconnectionstatechange(); }
    state(value) { this.connectionState = value; if (this.onconnectionstatechange) this.onconnectionstatechange(); }
  }

  class AudioContext {
    constructor() { this.state = 'suspended'; this.destination = {}; contexts.push(this); }
    resume() { this.state = 'running'; this.resumed = true; return Promise.resolve(); }
    close() { this.state = 'closed'; this.closed = true; return Promise.resolve(); }
    createMediaStreamSource(input) {
      this.source = { input, connected: false, connect() { this.connected = true; }, disconnect() { this.connected = false; } };
      return this.source;
    }
  }

  const context = {
    URL,
    AbortController,
    RTCPeerConnection: PeerConnection,
    AudioContext: overrides.noAudioContext ? undefined : AudioContext,
    MediaStream: function (tracks) {
      return { getTracks() { return tracks; } };
    },
    navigator: {
      mediaDevices: {
        getUserMedia(constraints) {
          micRequests++;
          micConstraints = constraints;
          return overrides.microphone ? overrides.microphone() : Promise.resolve(mic);
        },
      },
    },
    document: {
      body: { appendChild(audio) { audio.appended = true; } },
      createElement(tag) {
        assert.equal(tag, 'audio');
        const audio = {
          setAttribute() {},
          play() { this.played = true; return overrides.playError ? Promise.reject(overrides.playError) : Promise.resolve(); },
          pause() { this.paused = true; },
          remove() { this.removed = true; },
        };
        audios.push(audio);
        return audio;
      },
    },
    setTimeout(callback, delay) { const id = ++timerId; timers.set(id, { callback, delay }); return id; },
    clearTimeout(id) { timers.delete(id); },
    async fetch(url, init) {
      calls.push({ url, init });
      if (overrides.fetch) return overrides.fetch(url, init);
      if (url.endsWith('/status')) return response({ configured: true });
      return response('v=0\r\nmock-answer');
    },
  };
  if (overrides.unsupported) context.RTCPeerConnection = undefined;
  if (overrides.noAbortController) context.AbortController = undefined;
  vm.runInNewContext(source, context, { filename: 'realtime_voice.js' });
  return {
    api: context.capyRealtime,
    calls, events, pcs, audios, contexts, timers, mic,
    get micRequests() { return micRequests; },
    get micConstraints() { return micConstraints; },
    start() {
      return context.capyRealtime.start(options, (serialized) => {
        assert.equal(typeof serialized, 'string');
        events.push(JSON.parse(serialized));
      });
    },
    timeout(delay) {
      const entry = [...timers].find(([, value]) => value.delay === delay);
      assert.ok(entry, `Expected a ${delay}ms timer`);
      timers.delete(entry[0]);
      entry[1].callback();
    },
  };
}

async function connected(h) {
  const start = h.start();
  await settle();
  h.pcs[0].channel.open();
  await start;
}

test('checks configuration before requesting the microphone and reports a friendly error', async () => {
  const h = harness({ fetch: async () => response({ configured: false }) });
  await assert.rejects(h.start(), /Luyện nói trực tiếp chưa được bật/);
  assert.equal(h.micRequests, 0);
  assert.equal(h.calls.length, 1);
  assert.deepEqual(h.events.map((event) => event.type), ['status', 'error']);
  assert.equal(h.calls[0].init.signal.aborted, true);
  assert.equal(h.contexts[0].closed, true);
  assert.equal(h.timers.size, 0);
});

test('negotiates SDP, sends one greeting and mutes only local audio tracks', async () => {
  const h = harness();
  const start = h.start();
  assert.equal(h.contexts[0].resumed, true, 'audio unlock happens before the first await');
  await settle();
  assert.equal(h.micRequests, 1);
  assert.equal(h.micConstraints.audio.echoCancellation, true);
  assert.equal(h.micConstraints.video, false);
  assert.equal(h.pcs[0].channelLabel, 'oai-events');
  const sent = JSON.parse(h.calls[1].init.body);
  assert.deepEqual(sent, {
    sdp: 'v=0\r\nmock-offer', scenario: options.scenario, role: options.role,
    level: 'B1', mission_words: options.missionWords, opening: options.opening,
  });
  assert.equal(h.calls[1].url, 'http://127.0.0.1:8010/api/v1/realtime/call');
  assert.equal(h.calls[1].init.headers.Authorization, undefined);
  assert.equal(h.pcs[0].remoteDescriptions[0].sdp, 'v=0\r\nmock-answer');
  h.pcs[0].channel.open();
  h.pcs[0].channel.open();
  await start;
  assert.deepEqual(h.pcs[0].channel.sent, [{ type: 'response.create' }]);
  h.api.setMuted(true);
  assert.equal(h.mic.track.enabled, false);
  h.api.setMuted(false);
  assert.equal(h.mic.track.enabled, true);
  h.api.stop();
});

test('emits final transcripts only, deduplicates events, and tracks VAD and output playback', async () => {
  const h = harness();
  await connected(h);
  const channel = h.pcs[0].channel;
  channel.onmessage({ data: 'invalid JSON' });
  channel.event(null);
  channel.event({ type: 'conversation.item.input_audio_transcription.delta', item_id: 'u1', delta: 'book' });
  channel.event({ type: 'response.output_audio_transcript.delta', item_id: 'a1', delta: 'Of course' });
  channel.event({ type: 'input_audio_buffer.speech_started' });
  channel.event({ type: 'input_audio_buffer.speech_stopped' });
  const user = { type: 'conversation.item.input_audio_transcription.completed', item_id: 'u1', transcript: ' A table tonight. ' };
  channel.event(user);
  channel.event(user);
  channel.event({ type: 'output_audio_buffer.started' });
  const assistant = { type: 'response.output_audio_transcript.done', item_id: 'a1', content_index: 0, transcript: 'Of course!' };
  channel.event(assistant);
  channel.event(assistant);
  channel.event({ type: 'response.output_audio_transcript.done', item_id: 'empty', transcript: '' });
  channel.event({ type: 'output_audio_buffer.stopped' });
  channel.event({ type: 'output_audio_buffer.stopped' });
  assert.deepEqual(h.events.filter((event) => event.type === 'transcript'), [
    { type: 'transcript', id: 'u1', isUser: true, text: 'A table tonight.' },
    { type: 'transcript', id: 'a1', isUser: false, text: 'Of course!' },
  ]);
  assert.deepEqual(h.events.filter((event) => event.type === 'status').map((event) => event.status), [
    'connecting', 'listening', 'thinking', 'speaking', 'listening',
  ]);
  channel.event({ type: 'output_audio_buffer.started' });
  channel.event({ type: 'input_audio_buffer.speech_started' });
  channel.event({ type: 'output_audio_buffer.cleared' });
  assert.equal(h.events.at(-1).status, 'listening');
  assert.equal(channel.sent.length, 1, 'VAD interruption must not send racing cancel events');
  h.api.stop();
});

test('stop synchronously closes every resource and ignores already queued browser events', async () => {
  const h = harness();
  await connected(h);
  const pc = h.pcs[0];
  const remote = stream();
  pc.ontrack({ streams: [remote] });
  await settle();
  assert.equal(h.audios[0].played, true);
  const lateMessage = pc.channel.onmessage;
  const lateTrack = pc.ontrack;
  const remoteLate = stream();
  h.api.stop();
  h.api.stop();
  const before = h.events.length;
  lateMessage({ data: JSON.stringify({ type: 'error' }) });
  lateTrack({ streams: [remoteLate] });
  assert.equal(h.events.length, before);
  assert.equal(h.events.at(-1).status, 'ended');
  assert.equal(h.mic.track.stops, 1);
  assert.equal(remote.track.stops, 1);
  assert.equal(remoteLate.track.stops, 1);
  assert.equal(pc.closed, true);
  assert.equal(pc.channel.closed, true);
  assert.equal(h.audios[0].paused, true);
  assert.equal(h.audios[0].srcObject, null);
  assert.equal(h.audios[0].removed, true);
  assert.equal(h.contexts[0].closed, true);
  assert.equal(h.calls.every((call) => call.init.signal.aborted), true);
  assert.equal(h.timers.size, 0);
});

test('cancels while microphone permission is pending and stops a late granted stream', async () => {
  const permission = deferred();
  const h = harness({ microphone: () => permission.promise });
  const start = h.start();
  await settle();
  assert.equal(h.micRequests, 1);
  h.api.stop();
  await assert.rejects(start, { name: 'AbortError' });
  const count = h.events.length;
  const late = stream();
  permission.resolve(late);
  await settle();
  assert.equal(late.track.stops, 1);
  assert.equal(h.pcs.length, 0);
  assert.equal(h.events.length, count);
});

test('a replacement call rejects the pending old call and isolates its late permission result', async () => {
  const permission = deferred();
  const fresh = stream();
  let attempt = 0;
  const h = harness({ microphone: () => ++attempt === 1 ? permission.promise : Promise.resolve(fresh) });
  const old = h.start();
  await settle();
  const replacement = h.start();
  await assert.rejects(old, { name: 'AbortError' });
  await settle();
  h.pcs[0].channel.open();
  await replacement;
  permission.resolve(h.mic);
  await settle();
  assert.equal(h.mic.track.stops, 1);
  assert.equal(fresh.track.stops, 0);
  h.api.stop();
  assert.equal(fresh.track.stops, 1);
});

test('permission denial reports actionable feedback and leaves no connection', async () => {
  const denied = Object.assign(new Error('Permission denied'), { name: 'NotAllowedError' });
  const h = harness({ microphone: () => Promise.reject(denied) });
  await assert.rejects(h.start(), /cho phép micro/);
  assert.equal(h.pcs.length, 0);
  assert.equal(h.timers.size, 0);
});

test('connection timeout aborts pending network and ignores its late result', async () => {
  const request = deferred();
  const h = harness({ fetch: () => request.promise });
  const start = h.start();
  h.timeout(30000);
  await assert.rejects(start, /quá lâu/);
  assert.equal(h.calls[0].init.signal.aborted, true);
  request.resolve(response({ configured: true }));
  await settle();
  assert.equal(h.micRequests, 0);
  assert.equal(h.timers.size, 0);
});

test('cancels pending SDP exchange without applying a late answer', async () => {
  const answer = deferred();
  const h = harness({ fetch: (url) => url.endsWith('/status') ? response({ configured: true }) : answer.promise });
  const start = h.start();
  await settle();
  assert.equal(h.calls.length, 2);
  h.api.stop();
  await assert.rejects(start, { name: 'AbortError' });
  answer.resolve(response('v=0\r\nlate-answer'));
  await settle();
  assert.equal(h.pcs[0].remoteDescriptions.length, 0);
  assert.equal(h.mic.track.stops, 1);
});

test('SDP server failure closes the microphone without exposing server error content', async () => {
  const h = harness({ fetch: (url) => url.endsWith('/status') ? response({ configured: true }) : response('private server detail', 502) });
  await assert.rejects(h.start(), /Chưa kết nối được/);
  assert.equal(h.mic.track.stops, 1);
  assert.equal(h.pcs[0].closed, true);
  assert.equal(h.events.some((event) => event.message && event.message.includes('private')), false);
});

test('data-channel failure after connection releases the microphone and reports an error', async () => {
  const h = harness();
  await connected(h);
  h.pcs[0].channel.onerror({});
  assert.equal(h.events.at(-1).type, 'error');
  assert.equal(h.mic.track.stops, 1);
  assert.equal(h.pcs[0].closed, true);
  assert.equal(h.timers.size, 0);
});

test('transient WebRTC disconnection recovers, but persistent disconnection closes the call', async () => {
  const h = harness();
  await connected(h);
  h.pcs[0].state('disconnected');
  assert.equal(h.events.at(-1).status, 'connecting');
  h.pcs[0].state('connected');
  assert.equal(h.events.at(-1).status, 'listening');
  assert.equal(h.timers.size, 0);
  h.pcs[0].state('disconnected');
  h.timeout(8000);
  assert.equal(h.events.at(-1).type, 'error');
  assert.equal(h.mic.track.stops, 1);
});

test('uses the audio context unlocked by the click if delayed autoplay is blocked', async () => {
  const h = harness({ playError: new Error('Autoplay blocked') });
  await connected(h);
  const remote = stream();
  h.pcs[0].ontrack({ streams: [remote] });
  await settle();
  assert.equal(h.contexts[0].source.input, remote);
  assert.equal(h.contexts[0].source.connected, true);
  assert.equal(h.audios[0].muted, true);
  h.api.stop();
  assert.equal(h.contexts[0].source.connected, false);
});

test('blocked audio without a usable playback route ends the call with retry feedback', async () => {
  const h = harness({ noAudioContext: true, playError: new Error('Autoplay blocked') });
  await connected(h);
  h.pcs[0].ontrack({ streams: [stream()] });
  await settle();
  assert.match(h.events.at(-1).message, /cho phép âm thanh/);
  assert.equal(h.mic.track.stops, 1);
});

test('unsupported browsers fail before requesting any media or network', async () => {
  const h = harness({ unsupported: true });
  assert.equal(h.api.supported, false);
  await assert.rejects(h.start(), /chưa hỗ trợ/);
  assert.equal(h.micRequests, 0);
  assert.equal(h.calls.length, 0);
});

test('a missing AbortController still reports unsupported browser feedback', async () => {
  const h = harness({ noAbortController: true });
  assert.equal(h.api.supported, false);
  await assert.rejects(h.start(), /chưa hỗ trợ/);
  assert.equal(h.events.at(-1).type, 'error');
  assert.equal(h.calls.length, 0);
});
