// Speech recognition for Vocal Mode on the web (Chrome / Edge).
//
// Talks to the browser's Web Speech API directly instead of going through the
// speech_to_text plugin, because the plugin's web code never reports final
// results, never sets a language, and can leave the app showing "listening"
// while the recogniser has actually stopped.
//
// Dart calls:   nlSpeechSupported()  nlSpeechStart(lang)  nlSpeechStop()
// Dart listens: window "NlSpeech" events, detail = JSON string:
//   {"type":"start"}                       recogniser is running
//   {"type":"sound"}                       sound / speech detected
//   {"type":"result","text":"...","final":true|false,"utt":n}
//   {"type":"error","error":"not-allowed|audio-capture|network|...","message":""}
//   {"type":"end"}
(function () {
  const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
  let rec = null;
  let wanted = false;
  let running = false;
  let starting = false;
  let startingAt = 0;
  let lang = 'en-IN';
  let utt = 0; // utterance id: new id for every session and every final result
  let failures = 0;
  let restartTimer = 0;
  let permissionOk = false;

  function emit(obj) {
    window.dispatchEvent(new CustomEvent('NlSpeech', { detail: JSON.stringify(obj) }));
  }

  function build() {
    const r = new SR();
    r.continuous = true;
    r.interimResults = true;
    r.maxAlternatives = 1;
    r.onstart = () => {
      running = true;
      starting = false;
      utt++;
      emit({ type: 'start' });
    };
    r.onsoundstart = () => emit({ type: 'sound' });
    r.onspeechstart = () => emit({ type: 'sound' });
    r.onresult = (e) => {
      failures = 0;
      let interim = '';
      for (let i = e.resultIndex; i < e.results.length; i++) {
        const res = e.results[i];
        const text = res && res[0] ? res[0].transcript : '';
        if (res.isFinal) {
          const t = text.trim();
          if (t) emit({ type: 'result', text: t, final: true, utt: utt });
          utt++;
        } else {
          interim += text;
        }
      }
      interim = interim.trim();
      if (interim) emit({ type: 'result', text: interim, final: false, utt: utt });
    };
    r.onerror = (e) => {
      const err = (e && e.error) || 'unknown';
      if (err === 'not-allowed' || err === 'service-not-allowed') {
        wanted = false; // blocked: retrying would loop forever
        permissionOk = false;
      } else if (err !== 'no-speech' && err !== 'aborted') {
        failures++;
      }
      emit({ type: 'error', error: err, message: (e && e.message) || '' });
    };
    r.onend = () => {
      running = false;
      starting = false;
      emit({ type: 'end' });
      // Chrome ends sessions on its own (silence, time limit): keep going.
      if (wanted) scheduleRestart(failures ? Math.min(250 * 2 ** failures, 5000) : 250);
    };
    return r;
  }

  function scheduleRestart(ms) {
    clearTimeout(restartTimer);
    restartTimer = setTimeout(startNow, ms);
  }

  function startNow() {
    // A start that never reported back (no onstart/onend) is stale after 4 s.
    if (starting && Date.now() - startingAt > 4000) starting = false;
    if (!wanted || running || starting) return;
    if (!rec) rec = build();
    rec.lang = lang;
    try {
      starting = true;
      startingAt = Date.now();
      rec.start();
    } catch (e) {
      starting = false;
      // "already started": the previous session has not ended yet; onend
      // restarts it. Anything else: try again shortly.
      if (!(e && e.name === 'InvalidStateError')) {
        failures++;
        scheduleRestart(Math.min(250 * 2 ** failures, 5000));
      }
    }
  }

  async function ensurePermission() {
    if (permissionOk) return true;
    if (!window.isSecureContext || !navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
      emit({ type: 'error', error: 'insecure-context', message: location.origin });
      return false;
    }
    try {
      // Ask for the microphone once, clearly, then release it again.
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      stream.getTracks().forEach((t) => t.stop());
      permissionOk = true;
      return true;
    } catch (e) {
      const name = (e && e.name) || '';
      emit({
        type: 'error',
        error: name === 'NotFoundError' || name === 'NotReadableError' ? 'audio-capture' : 'not-allowed',
        message: String(e),
      });
      return false;
    }
  }

  window.nlSpeechSupported = () => !!SR;

  window.nlSpeechStart = async (language) => {
    if (!SR) {
      emit({ type: 'error', error: 'unsupported', message: '' });
      return;
    }
    if (language) lang = language;
    else {
      const saved = localStorage.getItem('nl_speech_lang');
      if (saved) lang = saved;
    }
    wanted = true;
    clearTimeout(restartTimer);
    if (!(await ensurePermission())) {
      wanted = false;
      return;
    }
    if (!wanted) return; // stopped while the permission prompt was open
    if (rec) rec.lang = lang;
    startNow();
  };

  window.nlSpeechStop = () => {
    wanted = false;
    clearTimeout(restartTimer);
    if (rec && (running || starting)) {
      try {
        rec.abort();
      } catch (_) {}
    }
  };
})();
