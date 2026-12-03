(function (global) {
  'use strict';

  let active = null;
  const CONNECT_TIMEOUT_MS = 30000;
  const RECONNECT_TIMEOUT_MS = 8000;
  const MEDIA_RECOVERY_TIMEOUT_MS = 4000;
  const NOT_CONFIGURED =
    'Luyện nói trực tiếp chưa được bật. Bạn vẫn có thể luyện từng câu.';

  function supported() {
    return Boolean(
      (global.RTCPeerConnection || (global.WebSocket && (global.AudioContext || global.webkitAudioContext))) &&
        global.navigator &&
        global.navigator.mediaDevices &&
        global.navigator.mediaDevices.getUserMedia &&
        global.document &&
        global.fetch &&
        global.AbortController,
    );
  }

  function current(session) {
    return active === session && !session.closed;
  }

  function emit(session, event) {
    if (!current(session)) return;
    try {
      session.callback(JSON.stringify(event));
    } catch (_) {
      // A Flutter callback may have been detached while a browser event queued.
    }
  }

  function status(session, value) {
    if (!current(session) || session.status === value) return;
    session.status = value;
    emit(session, { type: 'status', status: value });
  }

  function stopTracks(stream) {
    if (!stream) return;
    for (const track of stream.getTracks()) {
      try {
        track.stop();
      } catch (_) {}
    }
  }

  function clearTimer(session, timer) {
    if (timer === null || timer === undefined) return;
    global.clearTimeout(timer);
    session.timers.delete(timer);
  }

  function timer(session, delay, callback) {
    const id = global.setTimeout(function () {
      session.timers.delete(id);
      if (current(session)) callback();
    }, delay);
    session.timers.add(id);
    return id;
  }

  function abortError() {
    const error = new Error('Voice session cancelled');
    error.name = 'AbortError';
    return error;
  }

  // Cleanup is synchronous even if getUserMedia is still showing a permission
  // prompt. Its eventual stream is stopped separately in connect().
  function close(session, error, announceEnded) {
    if (!current(session) || session.closing) return;
    session.closing = true;
    if (announceEnded && session.provider === 'gemini') {
      finishGeminiTranscript(session, true);
      finishGeminiTranscript(session, false);
    }
    if (announceEnded) status(session, 'ended');
    session.closed = true;
    active = null;
    for (const id of session.timers) global.clearTimeout(id);
    session.timers.clear();
    if (session.abort) session.abort.abort();
    if (session.channel) {
      session.channel.onopen = null;
      session.channel.onmessage = null;
      session.channel.onclose = null;
      session.channel.onerror = null;
      try {
        session.channel.close();
      } catch (_) {}
    }
    if (session.pc) {
      session.pc.ontrack = null;
      session.pc.onconnectionstatechange = null;
      session.pc.oniceconnectionstatechange = null;
      try {
        session.pc.close();
      } catch (_) {}
    }
    if (session.socket) {
      session.socket.onopen = null;
      session.socket.onmessage = null;
      session.socket.onclose = null;
      session.socket.onerror = null;
      try { session.socket.close(); } catch (_) {}
    }
    if (session.captureNode) {
      session.captureNode.onaudioprocess = null;
      session.captureNode.onprocessorerror = null;
      if (session.captureNode.port) {
        session.captureNode.port.onmessage = null;
        try { session.captureNode.port.close(); } catch (_) {}
      }
    }
    for (const track of session.mediaTracks || []) {
      track.onended = null;
      track.onmute = null;
      track.onunmute = null;
    }
    if (session.audioContext && session.provider === 'gemini') {
      session.audioContext.onstatechange = null;
    }
    if (session.visibilityHandler && global.document.removeEventListener) {
      global.document.removeEventListener('visibilitychange', session.visibilityHandler);
    }
    for (const node of [session.captureNode, session.captureSource, session.captureSink]) {
      if (node) { try { node.disconnect(); } catch (_) {} }
    }
    flushGeminiPlayback(session);
    if (session.workletUrl) {
      try { global.URL.revokeObjectURL(session.workletUrl); } catch (_) {}
      session.workletUrl = null;
    }
    stopTracks(session.stream);
    for (const stream of session.remoteStreams) stopTracks(stream);
    if (session.audio) {
      try {
        session.audio.pause();
        session.audio.srcObject = null;
        session.audio.remove();
      } catch (_) {}
    }
    if (session.audioSource) {
      try {
        session.audioSource.disconnect();
      } catch (_) {}
    }
    if (session.audioContext) {
      try {
        Promise.resolve(session.audioContext.close()).catch(function () {});
      } catch (_) {}
    }
    session.callback = null;
    session.seen.clear();
    if (!session.ready) session.reject(error || abortError());
  }

  function fail(session, message) {
    if (!current(session)) return;
    const error = new Error(message);
    emit(session, { type: 'error', message: message });
    close(session, error, false);
  }

  function transcript(session, event, isUser) {
    const text = typeof event.transcript === 'string' ? event.transcript.trim() : '';
    const id = event.item_id;
    if (!text || typeof id !== 'string' || !id) return;
    const key = (isUser ? 'user:' : 'assistant:') + id + ':' + (event.content_index || 0);
    if (session.seen.has(key)) return;
    session.seen.add(key);
    emit(session, { type: 'transcript', id: id, isUser: isUser, text: text });
  }

  function onEvent(session, message) {
    if (!current(session)) return;
    let event;
    try {
      event = JSON.parse(message.data);
    } catch (_) {
      return;
    }
    if (!event || typeof event !== 'object') return;
    switch (event.type) {
      case 'conversation.item.input_audio_transcription.completed':
        transcript(session, event, true);
        break;
      case 'response.output_audio_transcript.done':
        transcript(session, event, false);
        break;
      case 'input_audio_buffer.speech_started':
        session.userSpeaking = true;
        // WebRTC and the server's VAD interrupt and clear queued audio. Sending
        // response.cancel here would race the server's automatic interruption.
        status(session, 'listening');
        break;
      case 'input_audio_buffer.speech_stopped':
        session.userSpeaking = false;
        status(session, 'thinking');
        break;
      case 'response.created':
        if (!session.outputSpeaking && !session.userSpeaking) status(session, 'thinking');
        break;
      case 'output_audio_buffer.started':
        session.outputSpeaking = true;
        status(session, 'speaking');
        break;
      case 'output_audio_buffer.stopped':
      case 'output_audio_buffer.cleared':
        session.outputSpeaking = false;
        status(session, 'listening');
        break;
      case 'response.done':
        if (event.response && event.response.status === 'failed') {
          fail(session, 'AI chưa trả lời được. Hãy kết nối lại hoặc luyện từng câu.');
        }
        break;
      case 'conversation.item.input_audio_transcription.failed':
        fail(session, 'Chưa nhận được giọng nói của bạn. Hãy thử kết nối lại.');
        break;
      case 'error':
        fail(session, 'Cuộc trò chuyện bị gián đoạn. Hãy kết nối lại để tiếp tục.');
        break;
    }
  }

  function remoteAudio(session, event) {
    if (!current(session)) {
      for (const stream of event.streams || []) stopTracks(stream);
      if ((!event.streams || event.streams.length === 0) && event.track) {
        try { event.track.stop(); } catch (_) {}
      }
      return;
    }
    const stream = event.streams && event.streams[0]
      ? event.streams[0]
      : new global.MediaStream([event.track]);
    session.remoteStreams.add(stream);
    session.audio.srcObject = stream;
    let playing;
    try {
      playing = session.audio.play();
    } catch (error) {
      playing = Promise.reject(error);
    }
    Promise.resolve(playing).catch(function () {
      if (!current(session)) return;
      // Resume the context during the original click, before any fetch awaits.
      // It provides a route on browsers that block a delayed audio.play().
      const context = session.audioContext;
      if (context && context.state === 'running') {
        try {
          if (session.audioSource) session.audioSource.disconnect();
          session.audioSource = context.createMediaStreamSource(stream);
          session.audioSource.connect(context.destination);
          session.audio.muted = true;
          return;
        } catch (_) {}
      }
      fail(session, 'Trình duyệt chưa phát được âm thanh. Hãy chạm kết nối lại và cho phép âm thanh.');
    });
  }

  function connectionChanged(session) {
    if (!current(session)) return;
    const state = session.pc.connectionState;
    const ice = session.pc.iceConnectionState;
    if (state === 'failed' || state === 'closed' || ice === 'failed') {
      fail(session, 'Mất kết nối cuộc trò chuyện. Hãy kết nối lại để tiếp tục.');
    } else if (state === 'disconnected' || ice === 'disconnected') {
      if (session.reconnectTimer !== null) return;
      status(session, 'connecting');
      session.reconnectTimer = timer(session, RECONNECT_TIMEOUT_MS, function () {
        fail(session, 'Mất kết nối cuộc trò chuyện. Hãy kết nối lại để tiếp tục.');
      });
    } else if (state === 'connected' || ice === 'connected' || ice === 'completed') {
      clearTimer(session, session.reconnectTimer);
      session.reconnectTimer = null;
      if (session.ready && session.status === 'connecting') status(session, 'listening');
    }
  }

  function httpError(response) {
    if (response.status === 401 || response.status === 403 || response.status === 503) {
      return NOT_CONFIGURED;
    }
    if (response.status === 402 || response.status === 429) {
      return 'Dịch vụ AI đang bận hoặc hết hạn mức. Hãy thử lại sau hoặc luyện từng câu.';
    }
    return 'Chưa kết nối được với AI. Hãy thử lại hoặc luyện từng câu.';
  }

  function geminiSend(session, message) {
    if (!current(session) || !session.socket || session.socket.readyState !== 1) return false;
    // Never accumulate seconds of stale microphone audio on a slow connection.
    if (session.socket.bufferedAmount > 262144) {
      fail(session, 'Đường truyền âm thanh quá chậm. Hãy kiểm tra mạng rồi kết nối lại.');
      return false;
    }
    try {
      session.socket.send(JSON.stringify(message));
      return true;
    } catch (_) {
      fail(session, 'Chưa gửi được âm thanh. Hãy kết nối lại để tiếp tục.');
      return false;
    }
  }

  function flushGeminiPlayback(session) {
    if (!session.outputSources) return;
    for (const source of session.outputSources) {
      source.onended = null;
      try { source.stop(); } catch (_) {}
      try { source.disconnect(); } catch (_) {}
    }
    session.outputSources.clear();
    session.playbackTime = 0;
  }

  function geminiPlaybackStatus(session) {
    if (!current(session) || !session.ready) return;
    if (session.audioContext.state !== 'running') {
      recoverGeminiContext(session);
      return;
    }
    if (session.micRecoveryTimer !== null && session.micRecoveryTimer !== undefined) return;
    status(session, session.outputSources.size ? 'speaking'
      : (session.generationPending ? 'thinking' : 'listening'));
  }

  function recoverGeminiContext(session) {
    if (!current(session)) return;
    const context = session.audioContext;
    if (context.state === 'running') {
      clearTimer(session, session.audioRecoveryTimer);
      session.audioRecoveryTimer = null;
      geminiPlaybackStatus(session);
      return;
    }
    if (context.state === 'closed') {
      fail(session, 'Âm thanh đã bị ngắt. Hãy kết nối lại để tiếp tục luyện nói.');
      return;
    }
    status(session, 'connecting');
    if (session.audioRecoveryTimer === null || session.audioRecoveryTimer === undefined) {
      session.audioRecoveryTimer = timer(session, MEDIA_RECOVERY_TIMEOUT_MS, function () {
        fail(session, 'Âm thanh đang bị tạm dừng. Hãy mở lại tab và kết nối lại để tiếp tục.');
      });
    }
    if (global.document.hidden || global.document.visibilityState === 'hidden' || session.resumePending) return;
    session.resumePending = true;
    try {
      Promise.resolve(context.resume()).then(function () {
        session.resumePending = false;
        if (current(session) && context.state === 'running') recoverGeminiContext(session);
      }, function () {
        if (current(session)) fail(session, 'Trình duyệt chưa khôi phục được âm thanh. Hãy chạm kết nối lại.');
      });
    } catch (_) {
      fail(session, 'Trình duyệt chưa khôi phục được âm thanh. Hãy chạm kết nối lại.');
    }
  }

  function watchGeminiMedia(session) {
    session.mediaTracks = session.stream.getAudioTracks();
    session.checkMicrophone = function () {
      if (!current(session)) return;
      if (session.mediaTracks.some(function (track) { return track.readyState === 'ended'; })) {
        fail(session, 'Micro đã bị ngắt. Hãy kiểm tra thiết bị và quyền micro rồi kết nối lại.');
        return;
      }
      const unavailable = session.mediaTracks.some(function (track) { return track.muted === true; });
      if (!unavailable) {
        clearTimer(session, session.micRecoveryTimer);
        session.micRecoveryTimer = null;
        geminiPlaybackStatus(session);
      } else {
        status(session, 'connecting');
        if (session.micRecoveryTimer === null || session.micRecoveryTimer === undefined) {
          session.micRecoveryTimer = timer(session, MEDIA_RECOVERY_TIMEOUT_MS, function () {
            fail(session, 'Micro đang bị thiết bị hoặc ứng dụng khác tạm ngưng. Hãy kiểm tra micro rồi kết nối lại.');
          });
        }
      }
    };
    for (const track of session.mediaTracks) {
      track.onended = function () {
        fail(session, 'Micro đã bị ngắt. Hãy kiểm tra thiết bị và quyền micro rồi kết nối lại.');
      };
      track.onmute = session.checkMicrophone;
      track.onunmute = session.checkMicrophone;
    }
    session.audioContext.onstatechange = function () { recoverGeminiContext(session); };
    session.visibilityHandler = function () {
      if (!global.document.hidden && global.document.visibilityState !== 'hidden') recoverGeminiContext(session);
    };
    if (global.document.addEventListener) {
      global.document.addEventListener('visibilitychange', session.visibilityHandler);
    }
    session.checkMicrophone();
  }

  function playGeminiAudio(session, inline) {
    if (!inline || typeof inline.data !== 'string' || !inline.data) return;
    if (inline.mimeType && !/^audio\/pcm(?:;|$)/i.test(inline.mimeType)) return;
    const context = session.audioContext;
    try {
      const bytes = global.atob(inline.data);
      if (bytes.length % 2 !== 0 || !bytes.length) throw new Error('Invalid PCM');
      const rate = /(?:^|;)\s*rate=(\d+)/i.exec(inline.mimeType || '');
      const sampleRate = rate ? Number(rate[1]) : 24000;
      if (sampleRate < 8000 || sampleRate > 96000) throw new Error('Invalid rate');
      const buffer = context.createBuffer(1, bytes.length / 2, sampleRate);
      const samples = buffer.getChannelData(0);
      for (let i = 0; i < samples.length; i++) {
        const value = bytes.charCodeAt(i * 2) | (bytes.charCodeAt(i * 2 + 1) << 8);
        samples[i] = (value >= 32768 ? value - 65536 : value) / 32768;
      }
      const startAt = Math.max(context.currentTime + 0.015, session.playbackTime || 0);
      if (startAt - context.currentTime > 60) throw new Error('Playback queue too long');
      const source = context.createBufferSource();
      source.buffer = buffer;
      source.connect(context.destination);
      session.outputSources.add(source);
      source.onended = function () {
        if (!session.outputSources.delete(source)) return;
        try { source.disconnect(); } catch (_) {}
        geminiPlaybackStatus(session);
      };
      session.playbackTime = startAt + buffer.duration;
      source.start(startAt);
      geminiPlaybackStatus(session);
    } catch (_) {
      fail(session, 'Chưa phát được âm thanh từ AI. Hãy kết nối lại để tiếp tục.');
    }
  }

  function resetGeminiInput(session) {
    session.resampler = null;
    session.pcmSamples = [];
    if (session.captureNode && session.captureNode.port) {
      try { session.captureNode.port.postMessage({ type: 'reset' }); } catch (_) {}
    }
  }

  function captureGeminiAudio(session, input) {
    if (!current(session) || !session.ready || session.muted ||
        session.audioContext.state !== 'running' || !input || !input.length) return;
    const ratio = session.audioContext.sampleRate / 16000;
    if (!Number.isFinite(ratio) || ratio <= 0) {
      fail(session, 'Chưa đọc được âm thanh từ micro. Hãy thử kết nối lại.');
      return;
    }
    // Weighted box filtering carries fractional sample boundaries across audio
    // callbacks. A 44.1/48kHz AudioContext must not be labelled as 16kHz PCM.
    const resampler = session.resampler || (session.resampler = { sum: 0, remaining: ratio });
    const pending = session.pcmSamples;
    for (let i = 0; i < input.length; i++) {
      const sample = Number.isFinite(input[i]) ? Math.max(-1, Math.min(1, input[i])) : 0;
      let available = 1;
      while (available > 0.00000001) {
        const consumed = Math.min(available, resampler.remaining);
        resampler.sum += sample * consumed;
        resampler.remaining -= consumed;
        available -= consumed;
        if (resampler.remaining < 0.00000001) {
          const value = Math.max(-1, Math.min(1, resampler.sum / ratio));
          pending.push(Math.round(value * (value < 0 ? 32768 : 32767)));
          resampler.sum = 0;
          resampler.remaining = ratio;
        }
      }
    }
    while (pending.length >= 320 && current(session)) {
      let binary = '';
      for (const value of pending.splice(0, 320)) {
        binary += String.fromCharCode(value & 255, (value >> 8) & 255);
      }
      if (!geminiSend(session, { realtimeInput: { audio: {
        data: global.btoa(binary), mimeType: 'audio/pcm;rate=16000',
      } } })) return;
    }
  }

  async function createGeminiCapture(session) {
    const context = session.audioContext;
    let node;
    if (context.audioWorklet && global.AudioWorkletNode && global.Blob && global.URL.createObjectURL) {
      const source = `class CapyPcmCapture extends AudioWorkletProcessor {
        constructor() {
          super(); this.samples = new Float32Array(2048); this.offset = 0;
          this.port.onmessage = (event) => { if (event.data.type === 'reset') this.offset = 0; };
        }
        process(inputs) {
          const input = inputs[0] && inputs[0][0];
          if (input) for (let i = 0; i < input.length; i++) {
            this.samples[this.offset++] = input[i];
            if (this.offset === this.samples.length) {
              this.port.postMessage(this.samples, [this.samples.buffer]);
              this.samples = new Float32Array(2048); this.offset = 0;
            }
          }
          return true;
        }
      } registerProcessor('capy-pcm-capture', CapyPcmCapture);`;
      const url = global.URL.createObjectURL(new global.Blob([source], { type: 'application/javascript' }));
      session.workletUrl = url;
      try {
        await context.audioWorklet.addModule(url);
        if (!current(session)) return;
        node = new global.AudioWorkletNode(context, 'capy-pcm-capture', {
          numberOfInputs: 1, numberOfOutputs: 1, outputChannelCount: [1],
        });
        node.port.onmessage = function (event) { captureGeminiAudio(session, event.data); };
      } catch (_) {
        // Older browsers and strict CSPs can use the same PCM pipeline through
        // ScriptProcessor; no microphone monitoring is connected to speakers.
      } finally {
        if (session.workletUrl === url) {
          global.URL.revokeObjectURL(url);
          session.workletUrl = null;
        }
      }
    }
    if (!current(session)) return;
    if (!node) {
      node = context.createScriptProcessor(2048, 1, 1);
      node.onaudioprocess = function (event) {
        captureGeminiAudio(session, event.inputBuffer.getChannelData(0));
      };
    }
    session.captureNode = node;
    node.onprocessorerror = function () {
      fail(session, 'Bộ thu âm bị gián đoạn. Hãy kết nối lại để bật micro và tiếp tục luyện nói.');
    };
    session.captureSource = context.createMediaStreamSource(session.stream);
    session.captureSink = context.createGain();
    session.captureSink.gain.value = 0;
    session.captureSource.connect(node);
    node.connect(session.captureSink);
    session.captureSink.connect(context.destination);
  }

  function finishGeminiTranscript(session, isUser) {
    if (isUser) {
      clearTimer(session, session.inputTranscriptTimer);
      session.inputTranscriptTimer = null;
    }
    const field = isUser ? 'inputText' : 'outputText';
    const value = isUser ? session.inputText : (session.outputText || session.modelText);
    session[field] = '';
    if (!isUser) session.modelText = '';
    const text = value.trim();
    if (!text) return;
    const id = 'gemini-' + (isUser ? 'user-' : 'ai-') + (++session.transcriptSerial);
    emit(session, { type: 'transcript', id: id, isUser: isUser, text: text });
  }

  function geminiEvent(session, message) {
    if (!current(session)) return;
    let event;
    try { event = JSON.parse(message.data); } catch (_) {
      fail(session, 'Kết nối AI trả về dữ liệu chưa hợp lệ. Hãy thử kết nối lại.');
      return;
    }
    if (!event || typeof event !== 'object') return;
    if (event.type === 'error' || event.error) {
      // Only the proxy's deliberate safe error envelope is user-visible.
      fail(session, event.type === 'error' && typeof event.message === 'string'
        ? event.message : 'Cuộc trò chuyện bị gián đoạn. Hãy kết nối lại để tiếp tục.');
      return;
    }
    if (event.goAway) {
      fail(session, 'Phiên luyện nói sắp kết thúc. Hãy kết nối lại để tiếp tục.');
      return;
    }
    if (Object.prototype.hasOwnProperty.call(event, 'setupComplete') && !session.ready) {
      clearTimer(session, session.connectTimer);
      session.ready = true;
      geminiPlaybackStatus(session);
      session.resolve();
    }
    const content = event.serverContent;
    if (!content || !session.ready || !current(session)) return;
    if (content.inputTranscription && typeof content.inputTranscription.text === 'string') {
      session.inputText += content.inputTranscription.text;
      // Input transcription can arrive after turnComplete, independently of
      // model audio. Keep that final sentence visible even with no next turn.
      clearTimer(session, session.inputTranscriptTimer);
      session.inputTranscriptTimer = timer(session, 900, function () {
        finishGeminiTranscript(session, true);
        // A late transcript is not evidence of a new model generation. Honour
        // the last authoritative idle boundary if no newer output replaced it.
        if (session.serverIdle) {
          session.generationPending = false;
          geminiPlaybackStatus(session);
        }
      });
      session.generationPending = true;
      if (!session.outputSources.size) geminiPlaybackStatus(session);
    }
    if (content.outputTranscription && typeof content.outputTranscription.text === 'string') {
      session.outputText += content.outputTranscription.text;
    }
    if (content.modelTurn && Array.isArray(content.modelTurn.parts)) {
      session.serverIdle = false;
      session.generationPending = true;
      if (!content.interrupted) finishGeminiTranscript(session, true);
      for (const part of content.modelTurn.parts) {
        if (!part || part.thought) continue;
        if (typeof part.text === 'string') session.modelText += part.text;
        if (part.inlineData && !content.interrupted) playGeminiAudio(session, part.inlineData);
        if (!current(session)) return;
      }
    }
    if (content.interrupted) {
      flushGeminiPlayback(session);
      finishGeminiTranscript(session, false);
      session.generationPending = false;
      session.serverIdle = true;
      geminiPlaybackStatus(session);
    }
    if (content.generationComplete) {
      finishGeminiTranscript(session, true);
      finishGeminiTranscript(session, false);
    }
    if (content.turnComplete) {
      finishGeminiTranscript(session, true);
      finishGeminiTranscript(session, false);
      session.generationPending = content.interactionStatus === 'IN_PROGRESS';
      session.serverIdle = !session.generationPending;
      geminiPlaybackStatus(session);
    }
  }

  async function connectGemini(session, options, base) {
    if (!global.WebSocket || !session.audioContext) {
      fail(session, 'Trình duyệt này chưa hỗ trợ giọng nói AI. Hãy dùng Chrome hoặc luyện từng câu.');
      return;
    }
    session.provider = 'gemini';
    session.outputSources = new Set();
    session.pcmSamples = [];
    session.inputText = '';
    session.outputText = '';
    session.modelText = '';
    session.transcriptSerial = 0;
    session.generationPending = false;
    session.serverIdle = false;
    const microphone = global.navigator.mediaDevices.getUserMedia({
      audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true, autoGainControl: true },
      video: false,
    });
    microphone.then(function (stream) {
      if (!current(session)) stopTracks(stream);
    }, function () {});
    const stream = await microphone;
    if (!current(session)) return;
    session.stream = stream;
    for (const track of stream.getAudioTracks()) track.enabled = !session.muted;
    await session.audioResume;
    if (!current(session)) return;
    if (session.audioContext.state !== 'running') {
      fail(session, 'Trình duyệt chưa cho phép âm thanh. Hãy chạm kết nối lại.');
      return;
    }
    watchGeminiMedia(session);
    if (!current(session)) return;
    await createGeminiCapture(session);
    if (!current(session)) return;
    const url = new global.URL(base + '/api/v1/realtime/gemini');
    url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:';
    const socket = new global.WebSocket(url.toString());
    session.socket = socket;
    socket.onopen = function () {
      if (!current(session) || session.configurationSent) return;
      session.configurationSent = true;
      geminiSend(session, {
        scenario: options.scenario,
        role: options.role,
        level: options.level,
        mission_words: options.missionWords || [],
        opening: options.opening,
      });
    };
    socket.onmessage = function (event) { geminiEvent(session, event); };
    socket.onclose = function () {
      fail(session, 'Cuộc trò chuyện đã ngắt kết nối. Hãy kết nối lại để tiếp tục.');
    };
    socket.onerror = function () {
      fail(session, 'Chưa kết nối được với AI. Hãy kiểm tra mạng rồi thử lại.');
    };
  }

  async function connect(session, options) {
    const base = String(options.baseUrl || '').trim().replace(/\/+$/, '');
    const url = new global.URL(base);
    if (url.protocol !== 'http:' && url.protocol !== 'https:') {
      throw new Error('Invalid backend URL');
    }
    const available = await global.fetch(base + '/api/v1/realtime/status', {
      signal: session.abort.signal,
    });
    if (!current(session)) return;
    if (!available.ok) {
      fail(session, httpError(available));
      return;
    }
    const configuration = await available.json();
    if (!current(session)) return;
    if (!configuration || configuration.configured !== true) {
      fail(session, NOT_CONFIGURED);
      return;
    }
    if (configuration.provider === 'gemini' && configuration.transport === 'websocket') {
      await connectGemini(session, options, base);
      return;
    }
    if (!global.RTCPeerConnection) {
      fail(session, 'Trình duyệt này chưa hỗ trợ cuộc gọi AI. Hãy dùng Chrome hoặc luyện từng câu.');
      return;
    }

    const microphone = global.navigator.mediaDevices.getUserMedia({
      audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
      video: false,
    });
    // Permission prompts cannot be aborted. A late grant must never leave a
    // microphone running after stop(), a timeout, or a replacement call.
    microphone.then(function (stream) {
      if (!current(session)) stopTracks(stream);
    }, function () {});
    const stream = await microphone;
    if (!current(session)) return;
    session.stream = stream;
    const pc = new global.RTCPeerConnection();
    session.pc = pc;
    pc.ontrack = function (event) { remoteAudio(session, event); };
    pc.onconnectionstatechange = function () { connectionChanged(session); };
    pc.oniceconnectionstatechange = function () { connectionChanged(session); };
    for (const track of stream.getAudioTracks()) {
      track.enabled = !session.muted;
      pc.addTrack(track, stream);
    }
    const channel = pc.createDataChannel('oai-events');
    session.channel = channel;
    channel.onmessage = function (event) { onEvent(session, event); };
    channel.onclose = function () {
      fail(session, 'Cuộc trò chuyện đã ngắt kết nối. Hãy kết nối lại để tiếp tục.');
    };
    channel.onerror = function () {
      fail(session, 'Kết nối giọng nói gặp lỗi. Hãy kết nối lại để tiếp tục.');
    };
    channel.onopen = function () {
      if (!current(session) || session.ready) return;
      try {
        // The backend supplies the English tutor's role, level and opening.
        channel.send(JSON.stringify({ type: 'response.create' }));
      } catch (_) {
        fail(session, 'Chưa bắt đầu được cuộc trò chuyện. Hãy thử kết nối lại.');
        return;
      }
      clearTimer(session, session.connectTimer);
      session.ready = true;
      status(session, 'listening');
      session.resolve();
    };
    const offer = await pc.createOffer();
    if (!current(session)) return;
    await pc.setLocalDescription(offer);
    if (!current(session)) return;
    const answer = await global.fetch(base + '/api/v1/realtime/call', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      signal: session.abort.signal,
      body: JSON.stringify({
        sdp: pc.localDescription ? pc.localDescription.sdp : offer.sdp,
        scenario: options.scenario,
        role: options.role,
        level: options.level,
        mission_words: options.missionWords || [],
        opening: options.opening,
      }),
    });
    if (!current(session)) return;
    if (!answer.ok) {
      fail(session, httpError(answer));
      return;
    }
    const sdp = await answer.text();
    if (!current(session)) return;
    await pc.setRemoteDescription({ type: 'answer', sdp: sdp });
  }

  global.capyRealtime = {
    get supported() { return supported(); },
    start: async function (options, callback) {
      if (active) close(active, abortError(), true);
      let resolve;
      let reject;
      const ready = new Promise(function (onReady, onError) {
        resolve = onReady;
        reject = onError;
      });
      const session = {
        closed: false,
        ready: false,
        muted: false,
        status: null,
        callback: typeof callback === 'function' ? callback : function () {},
        resolve: resolve,
        reject: reject,
        abort: global.AbortController ? new global.AbortController() : null,
        timers: new Set(),
        remoteStreams: new Set(),
        seen: new Set(),
        reconnectTimer: null,
      };
      active = session;
      status(session, 'connecting');
      if (!current(session)) return ready;
      if (!supported()) {
        fail(session, 'Trình duyệt này chưa hỗ trợ luyện nói trực tiếp. Hãy dùng Chrome hoặc luyện từng câu.');
        return ready;
      }
      session.connectTimer = timer(session, CONNECT_TIMEOUT_MS, function () {
        fail(session, 'Kết nối giọng nói quá lâu. Hãy kiểm tra mạng, quyền micro rồi thử lại.');
      });
      try {
        session.audio = global.document.createElement('audio');
        session.audio.autoplay = true;
        session.audio.hidden = true;
        session.audio.setAttribute('playsinline', '');
        session.audio.setAttribute('aria-hidden', 'true');
        if (global.document.body) global.document.body.appendChild(session.audio);
        const AudioContext = global.AudioContext || global.webkitAudioContext;
        if (AudioContext) {
          try {
            session.audioContext = new AudioContext();
            session.audioResume = Promise.resolve(session.audioContext.resume()).catch(function () {});
          } catch (_) {
            // Standard media playback can still work without Web Audio.
          }
        }
        connect(session, options || {}).catch(function (error) {
          if (!current(session)) return;
          if (error && (error.name === 'NotAllowedError' || error.name === 'SecurityError')) {
            fail(session, 'Hãy cho phép micro trong trình duyệt rồi chạm kết nối lại.');
          } else if (error && (error.name === 'NotFoundError' || error.name === 'NotReadableError')) {
            fail(session, 'Chưa dùng được micro. Hãy kiểm tra thiết bị hoặc ứng dụng đang sử dụng micro.');
          } else {
            fail(session, 'Chưa kết nối được cuộc trò chuyện. Hãy kiểm tra mạng rồi thử lại.');
          }
        });
      } catch (_) {
        fail(session, 'Chưa khởi động được âm thanh. Hãy thử kết nối lại.');
      }
      return ready;
    },
    setMuted: function (muted) {
      if (!active || active.closed) return;
      const changed = active.muted !== Boolean(muted);
      active.muted = Boolean(muted);
      if (active.stream) {
        for (const track of active.stream.getAudioTracks()) track.enabled = !active.muted;
      }
      if (changed && active.provider === 'gemini') {
        resetGeminiInput(active);
        if (active.muted && active.ready) geminiSend(active, { realtimeInput: { audioStreamEnd: true } });
      }
    },
    stop: function () {
      if (active) close(active, abortError(), true);
    },
  };
})(globalThis);
