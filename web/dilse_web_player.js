/**
 * DilSe Web Audio Player Engine (Dual-Deck HTML5 Audio + Web Audio GainNode Crossfade)
 * Adapted cleanly from music_app for dilse_Flutter:
 *  - Deck A & Deck B dual <audio> elements with standby pre-warming (0ms handoff)
 *  - Equal-power overlapping crossfades (via Web Audio GainNode when CORS allows, .volume fallback)
 *  - iOS Safari / PWA background keep-alive (audioSession + silent loop WAV + pagehide guard)
 *  - Full browser MediaSession lockscreen metadata, play/pause desync recovery, and resume reconnect
 *  - visibilitychange UI clock snap so unlocking never leaves frozen scrubber/state
 */
(function () {
  if (typeof window === 'undefined') return;

  if ('audioSession' in navigator) {
    try {
      navigator.audioSession.type = 'playback';
    } catch (_) {}
  }

  let deckA = null;
  let deckB = null;
  let activeDeckId = 'A';
  let activeSongId = '';
  let currentTitle = '';
  let currentArtist = '';
  let currentAlbum = '';
  let currentArtwork = '';
  let lastReportedPos = 0;
  let lastReportedDur = 0;

  let isUserPaused = false;
  let isInterrupted = false;
  let wasPlayingBeforeInterruption = false;
  let streamNeedsReconnect = false;
  let switchingDecks = false;

  let playSessionId = 0;
  let fadeSessionId = 0;
  let crossfadeInterval = null;
  let standbyStreamUrl = '';
  let standbySongId = '';
  let standbyInitialSec = 0;

  // Web Audio API GainNodes (enables volume ramp even where HTMLAudioElement.volume is locked)
  let audioCtx = null;
  const deckGains = { A: null, B: null };
  const deckCorsOk = { A: false, B: false };

  function getAudioContext() {
    if (!audioCtx) {
      const Ctx = window.AudioContext || window.webkitAudioContext;
      if (Ctx) {
        try {
          audioCtx = new Ctx();
        } catch (_) {}
      }
    }
    return audioCtx;
  }

  function unlockAudioContext() {
    if (audioCtx && audioCtx.state === 'suspended') {
      audioCtx.resume().catch(() => {});
    }
  }

  window.addEventListener('click', unlockAudioContext, { passive: true, capture: true });
  window.addEventListener('touchstart', unlockAudioContext, { passive: true, capture: true });
  window.addEventListener('pointerdown', unlockAudioContext, { passive: true, capture: true });

  function getDeckId(el) {
    return el === deckA ? 'A' : 'B';
  }

  function getActiveDeck() {
    return activeDeckId === 'A' ? deckA : deckB;
  }

  function getInactiveDeck() {
    return activeDeckId === 'A' ? deckB : deckA;
  }

  function connectDeckGain(deck) {
    if (!deck || deck._dilseGainConnected) return;
    const ctx = getAudioContext();
    if (!ctx) return;
    try {
      const id = getDeckId(deck);
      const source = ctx.createMediaElementSource(deck);
      const gain = ctx.createGain();
      gain.gain.value = 1.0;
      source.connect(gain);
      gain.connect(ctx.destination);
      deckGains[id] = gain;
      deckCorsOk[id] = true;
      deck._dilseGainConnected = true;
    } catch (_) {
      deck._dilseGainConnected = true; // Tried once; fallback cleanly to deck.volume
    }
  }

  function setDeckGain(deck, level) {
    if (!deck) return;
    const safe = Math.max(0, Math.min(1, level));
    const id = getDeckId(deck);
    const gain = deckGains[id];
    if (gain && deckCorsOk[id] && audioCtx) {
      try {
        gain.gain.cancelScheduledValues(audioCtx.currentTime);
        gain.gain.setValueAtTime(safe, audioCtx.currentTime);
        return;
      } catch (_) {}
    }
    try {
      deck.volume = safe;
    } catch (_) {}
  }

  function cancelCrossfade() {
    fadeSessionId++;
    if (crossfadeInterval) {
      clearInterval(crossfadeInterval);
      crossfadeInterval = null;
    }
  }

  // Silent 1-second stereo WAV loop strictly for iOS Safari / PWA background audio session lock
  let bgAudio = null;
  const isIOS =
    typeof navigator !== 'undefined' &&
    (/iPad|iPhone|iPod/.test(navigator.userAgent || '') ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1));

  function startBgAudio() {
    if (!isIOS) return;
    try {
      if (!bgAudio) {
        bgAudio = document.createElement('audio');
        bgAudio.setAttribute('playsinline', 'true');
        bgAudio.setAttribute('webkit-playsinline', 'true');
        bgAudio.loop = true;
        bgAudio.src =
          'data:audio/wav;base64,UklGRiQAAABXQVZFZm10IBAAAAABAAEARKwAAIhYAQACABAAZGF0YQAAAAA=';
        document.body.appendChild(bgAudio);
      }
      bgAudio.play().catch(() => {});
    } catch (_) {}
  }

  function stopBgAudio() {
    if (bgAudio) {
      try {
        bgAudio.pause();
      } catch (_) {}
    }
  }

  function broadcastState(stateName) {
    window.dispatchEvent(
      new CustomEvent('dilse_state_change', {
        detail: { state: stateName },
      })
    );
  }

  function broadcastTime(posSec, durSec) {
    window.dispatchEvent(
      new CustomEvent('dilse_time_update', {
        detail: { position: posSec, duration: durSec },
      })
    );
  }

  function updateMediaSessionPosition(posSec, durSec) {
    if (
      'mediaSession' in navigator &&
      durSec > 0 &&
      typeof navigator.mediaSession.setPositionState === 'function'
    ) {
      try {
        navigator.mediaSession.setPositionState({
          duration: durSec,
          playbackRate: 1,
          position: Math.max(0, Math.min(posSec, durSec)),
        });
      } catch (_) {}
    }
  }

  function applyStartPosition(el, startSec) {
    if (!el || !(startSec > 0)) return;
    if (el.readyState >= 1) {
      try {
        el.currentTime = startSec;
      } catch (_) {}
    } else {
      el.addEventListener(
        'loadedmetadata',
        () => {
          try {
            el.currentTime = startSec;
          } catch (_) {}
        },
        { once: true }
      );
    }
  }

  function createDeckElement(domId) {
    const el = document.createElement('audio');
    el.id = domId;
    el.setAttribute('playsinline', 'true');
    el.setAttribute('webkit-playsinline', 'true');
    el.preload = 'auto';
    el.volume = 1.0;
    el.muted = false;
    el.crossOrigin = 'anonymous';
    el.style.cssText =
      'position:fixed;top:-9999px;left:-9999px;width:1px;height:1px;opacity:0.001;pointer-events:none;';
    document.body.appendChild(el);

    el.addEventListener('playing', () => {
      if (el !== getActiveDeck()) return;
      unlockAudioContext();
      isInterrupted = false;
      wasPlayingBeforeInterruption = true;
      broadcastState('playing');
      if ('mediaSession' in navigator) {
        navigator.mediaSession.playbackState = 'playing';
      }
    });

    el.addEventListener('pause', () => {
      if (switchingDecks || el !== getActiveDeck()) return;
      if (!isUserPaused && wasPlayingBeforeInterruption && !el.ended && el.currentTime > 0) {
        isInterrupted = true;
      }
      broadcastState('paused');
      // Never flicker lockscreen to 'paused' unless user paused or OS interrupted
      if ('mediaSession' in navigator && (isUserPaused || isInterrupted)) {
        navigator.mediaSession.playbackState = 'paused';
      }
    });

    el.addEventListener('waiting', () => {
      if (el === getActiveDeck()) {
        broadcastState('buffering');
      }
    });

    el.addEventListener('loadedmetadata', () => {
      if (el !== getActiveDeck()) return;
      const dur = Number.isFinite(el.duration) ? el.duration : 0;
      const pos = el.currentTime || 0;
      if (dur > 0) {
        lastReportedDur = dur;
        broadcastTime(pos, dur);
        updateMediaSessionPosition(pos, dur);
      }
    });

    el.addEventListener('timeupdate', () => {
      if (el !== getActiveDeck()) return;
      const pos = el.currentTime || 0;
      const dur = Number.isFinite(el.duration) ? el.duration : 0;
      lastReportedPos = pos;
      if (dur > 0) lastReportedDur = dur;
      broadcastTime(pos, dur);
      updateMediaSessionPosition(pos, dur);
      if (!isUserPaused && !el.paused && 'mediaSession' in navigator) {
        if (navigator.mediaSession.playbackState !== 'playing') {
          navigator.mediaSession.playbackState = 'playing';
        }
      }
    });

    el.addEventListener('ended', () => {
      if (switchingDecks || el !== getActiveDeck()) return;
      const pos = el.currentTime || 0;
      const dur = Number.isFinite(el.duration) ? el.duration : 0;
      if (dur > 1 && pos >= dur - 2.5) {
        broadcastState('completed');
        window.dispatchEvent(new CustomEvent('dilse_ended'));
      }
    });

    el.addEventListener('error', () => {
      if (switchingDecks || el !== getActiveDeck()) return;
      if (el.paused || isUserPaused || isInterrupted || document.visibilityState === 'hidden') {
        streamNeedsReconnect = true;
        return;
      }
      broadcastState('error');
    });

    return el;
  }

  function ensureDecks() {
    if (!deckA) deckA = createDeckElement('dilse-deck-a');
    if (!deckB) deckB = createDeckElement('dilse-deck-b');
  }

  function clearStandby() {
    standbySongId = '';
    standbyStreamUrl = '';
    standbyInitialSec = 0;
  }

  function attemptAutoResumeAfterInterruption() {
    if (isInterrupted && !isUserPaused && document.visibilityState === 'visible') {
      const active = getActiveDeck();
      if (active && active.src && active.readyState >= 2) {
        window.dilseResume();
      }
    }
  }

  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') {
      attemptAutoResumeAfterInterruption();
      const active = getActiveDeck();
      if (active && active.src) {
        const pos = active.currentTime || lastReportedPos || 0;
        const dur = (Number.isFinite(active.duration) ? active.duration : 0) || lastReportedDur || 0;
        lastReportedPos = pos;
        if (dur > 0) lastReportedDur = dur;
        broadcastTime(pos, dur);
        updateMediaSessionPosition(pos, dur);
        broadcastState(active.paused ? 'paused' : 'playing');
      }
    }
  });

  window.addEventListener('focus', attemptAutoResumeAfterInterruption);
  window.addEventListener('pageshow', attemptAutoResumeAfterInterruption);

  window.addEventListener('beforeunload', () => {
    stopBgAudio();
    cancelCrossfade();
    if (deckA) try { deckA.pause(); } catch (_) {}
    if (deckB) try { deckB.pause(); } catch (_) {}
  });

  window.dilseSetMetadata = function (title, artist, artworkUrl, album) {
    if (!('mediaSession' in navigator)) return;
    try {
      currentTitle = title || currentTitle || 'DilSe Song';
      currentArtist = artist || currentArtist || 'DilSe Music';
      currentAlbum = (album && album.trim()) ? album.trim() : currentArtist;
      currentArtwork = artworkUrl || '';

      navigator.mediaSession.metadata = new MediaMetadata({
        title: currentTitle,
        artist: currentArtist,
        album: currentAlbum,
        artwork: currentArtwork
          ? [
              { src: currentArtwork, sizes: '96x96' },
              { src: currentArtwork, sizes: '192x192' },
              { src: currentArtwork, sizes: '512x512' },
            ]
          : [],
      });

      if (!isUserPaused) {
        navigator.mediaSession.playbackState = 'playing';
      }

      navigator.mediaSession.setActionHandler('play', () => {
        const active = getActiveDeck();
        if (active && !active.paused && active.currentTime > 0) {
          window.dilsePause();
          window.dispatchEvent(new CustomEvent('dilse_remote_pause'));
        } else {
          window.dilseResume();
          window.dispatchEvent(new CustomEvent('dilse_remote_play'));
        }
      });

      navigator.mediaSession.setActionHandler('pause', () => {
        const active = getActiveDeck();
        if (active && active.paused) {
          window.dilseResume();
          window.dispatchEvent(new CustomEvent('dilse_remote_play'));
        } else {
          window.dilsePause();
          window.dispatchEvent(new CustomEvent('dilse_remote_pause'));
        }
      });

      navigator.mediaSession.setActionHandler('stop', () => {
        window.dilsePause();
        window.dispatchEvent(new CustomEvent('dilse_remote_pause'));
      });
      navigator.mediaSession.setActionHandler('nexttrack', () => {
        window.dispatchEvent(new CustomEvent('dilse_remote_next'));
      });
      navigator.mediaSession.setActionHandler('previoustrack', () => {
        window.dispatchEvent(new CustomEvent('dilse_remote_prev'));
      });
      navigator.mediaSession.setActionHandler('seekto', (details) => {
        if (details && typeof details.seekTime === 'number') {
          window.dilseSeek(details.seekTime);
          window.dispatchEvent(
            new CustomEvent('dilse_remote_seek', { detail: { position: details.seekTime } })
          );
        }
      });
      navigator.mediaSession.setActionHandler('seekforward', () => {
        const target = (lastReportedPos || 0) + 10;
        window.dilseSeek(target);
        window.dispatchEvent(
          new CustomEvent('dilse_remote_seek', { detail: { position: target } })
        );
      });
      navigator.mediaSession.setActionHandler('seekbackward', () => {
        const target = Math.max(0, (lastReportedPos || 0) - 10);
        window.dilseSeek(target);
        window.dispatchEvent(
          new CustomEvent('dilse_remote_seek', { detail: { position: target } })
        );
      });
    } catch (_) {}
  };

  window.dilsePrewarm = function (songId, streamUrl, startSeconds) {
    if (!streamUrl || typeof streamUrl !== 'string' || !streamUrl.trim()) return;
    ensureDecks();
    const inactive = getInactiveDeck();
    if (!inactive) return;
    const cleanUrl = streamUrl.trim();
    const startSec = Number(startSeconds) || 0;
    if (standbySongId === songId && standbyStreamUrl === cleanUrl && standbyInitialSec === startSec) {
      return;
    }

    standbySongId = songId || '';
    standbyStreamUrl = cleanUrl;
    standbyInitialSec = startSec;

    try {
      inactive.pause();
      inactive.src = cleanUrl;
      inactive.load();
      applyStartPosition(inactive, startSec);
    } catch (_) {}
  };

  window.dilsePlay = function (songId, startSeconds, title, artist, album, artworkUrl, streamUrl) {
    unlockAudioContext();
    startBgAudio();
    ensureDecks();
    cancelCrossfade();

    const session = ++playSessionId;
    const startSec = Number(startSeconds) || 0;
    const cleanUrl = (streamUrl || '').trim();
    if (!cleanUrl) {
      broadcastState('error');
      return;
    }

    activeSongId = songId || '';
    isUserPaused = false;
    isInterrupted = false;
    wasPlayingBeforeInterruption = true;
    streamNeedsReconnect = false;
    lastReportedPos = startSec;
    lastReportedDur = 0;

    window.dilseSetMetadata(title, artist, artworkUrl, album);
    if ('mediaSession' in navigator) {
      navigator.mediaSession.playbackState = 'playing';
    }

    // Fast 0ms standby swap if pre-warmed for this exact song
    if (standbySongId && standbySongId === songId && standbyStreamUrl === cleanUrl) {
      const outgoing = getActiveDeck();
      const incoming = getInactiveDeck();
      const wasPreSeeked = standbyInitialSec > 0;
      clearStandby();

      switchingDecks = true;
      try {
        if (outgoing) {
          outgoing.pause();
          setDeckGain(outgoing, 1.0);
        }
        activeDeckId = activeDeckId === 'A' ? 'B' : 'A';
        if (startSec > 0 || wasPreSeeked) {
          applyStartPosition(incoming, startSec);
        }
        connectDeckGain(incoming);
        setDeckGain(incoming, 1.0);
        incoming.muted = false;
      } finally {
        switchingDecks = false;
      }

      broadcastState('playing');
      incoming.play().catch(() => {
        if (session === playSessionId) broadcastState('paused');
      });
      return;
    }

    clearStandby();
    const active = getActiveDeck();
    const inactive = getInactiveDeck();
    if (inactive) {
      try {
        inactive.pause();
        inactive.removeAttribute('src');
        inactive.load();
        setDeckGain(inactive, 1.0);
      } catch (_) {}
    }

    broadcastState('buffering');
    connectDeckGain(active);
    setDeckGain(active, 1.0);
    active.muted = false;
    active.src = cleanUrl;
    active.load();
    applyStartPosition(active, startSec);

    active.play().catch(() => {
      if (session === playSessionId) broadcastState('paused');
    });
  };

  window.dilseCrossfade = function (
    songId,
    startSeconds,
    durationSec,
    title,
    artist,
    album,
    artworkUrl,
    streamUrl
  ) {
    unlockAudioContext();
    startBgAudio();
    ensureDecks();

    const cleanUrl = (streamUrl || '').trim();
    const startSec = Number(startSeconds) || 0;
    const fadeSec = Math.max(1, Math.min(12, Number(durationSec) || 4));
    const outgoing = getActiveDeck();
    const incoming = getInactiveDeck();

    if (!cleanUrl || !outgoing || outgoing.paused || outgoing.ended || !incoming) {
      window.dilsePlay(songId, startSec, title, artist, album, artworkUrl, cleanUrl);
      return;
    }

    cancelCrossfade();
    const fadeSession = ++fadeSessionId;
    const alreadyPrimed = standbySongId === songId && standbyStreamUrl === cleanUrl;
    const primedSec = standbyInitialSec;
    clearStandby();

    activeSongId = songId || '';
    isUserPaused = false;
    isInterrupted = false;
    wasPlayingBeforeInterruption = true;
    streamNeedsReconnect = false;
    lastReportedPos = startSec;

    window.dilseSetMetadata(title, artist, artworkUrl, album);
    if ('mediaSession' in navigator) {
      navigator.mediaSession.playbackState = 'playing';
    }

    switchingDecks = true;
    try {
      activeDeckId = activeDeckId === 'A' ? 'B' : 'A';
      if (!alreadyPrimed) {
        incoming.pause();
        incoming.src = cleanUrl;
        incoming.load();
        applyStartPosition(incoming, startSec);
      } else if (primedSec !== startSec) {
        applyStartPosition(incoming, startSec);
      }
      connectDeckGain(outgoing);
      connectDeckGain(incoming);
      incoming.muted = false;
      setDeckGain(incoming, 0.02);
    } finally {
      switchingDecks = false;
    }

    incoming
      .play()
      .then(() => {
        if (fadeSession !== fadeSessionId) return;
        broadcastState('playing');
        const totalMs = fadeSec * 1000;
        const startTime = performance.now();

        crossfadeInterval = setInterval(() => {
          if (fadeSession !== fadeSessionId) {
            cancelCrossfade();
            return;
          }
          const ratio = Math.min(1.0, (performance.now() - startTime) / totalMs);
          const outVol = Math.cos(ratio * 0.5 * Math.PI);
          const inVol = Math.sin(ratio * 0.5 * Math.PI);

          setDeckGain(outgoing, outVol);
          setDeckGain(incoming, inVol);

          if (ratio >= 1.0) {
            cancelCrossfade();
            setDeckGain(incoming, 1.0);
            try {
              setDeckGain(outgoing, 1.0);
              outgoing.pause();
              outgoing.removeAttribute('src');
              outgoing.load();
            } catch (_) {}
          }
        }, 40);
      })
      .catch(() => {
        if (fadeSession === fadeSessionId) {
          cancelCrossfade();
          window.dilsePlay(songId, startSec, title, artist, album, artworkUrl, cleanUrl);
        }
      });
  };

  window.dilsePause = function () {
    isUserPaused = true;
    isInterrupted = false;
    wasPlayingBeforeInterruption = false;
    cancelCrossfade();
    stopBgAudio();

    if (deckA) try { deckA.pause(); } catch (_) {}
    if (deckB) try { deckB.pause(); } catch (_) {}

    if (audioCtx && audioCtx.state === 'running') {
      audioCtx.suspend().catch(() => {});
    }
    broadcastState('paused');
    if ('mediaSession' in navigator) {
      navigator.mediaSession.playbackState = 'paused';
    }
  };

  window.dilseResume = function () {
    unlockAudioContext();
    startBgAudio();
    isUserPaused = false;
    isInterrupted = false;
    wasPlayingBeforeInterruption = true;

    const active = getActiveDeck();
    if (!active) return;

    connectDeckGain(active);
    setDeckGain(active, 1.0);
    active.muted = false;
    const posToResume = active.currentTime > 0 ? active.currentTime : (lastReportedPos || 0);

    if (streamNeedsReconnect || active.readyState < 2 || active.networkState === 3 || active.error) {
      streamNeedsReconnect = false;
      const savedSrc = active.src;
      if (savedSrc) {
        active.src = savedSrc;
        active.load();
        applyStartPosition(active, posToResume);
      }
    }

    active
      .play()
      .then(() => {
        unlockAudioContext();
        broadcastState('playing');
        if ('mediaSession' in navigator) {
          navigator.mediaSession.playbackState = 'playing';
        }
      })
      .catch(() => {
        const savedSrc = active.src;
        if (!savedSrc) {
          broadcastState('paused');
          return;
        }
        active.src = savedSrc;
        active.load();
        applyStartPosition(active, posToResume);
        active
          .play()
          .then(() => {
            broadcastState('playing');
          })
          .catch(() => broadcastState('paused'));
      });
  };

  window.dilseStop = function () {
    isUserPaused = true;
    isInterrupted = false;
    wasPlayingBeforeInterruption = false;
    cancelCrossfade();
    clearStandby();
    stopBgAudio();

    for (const d of [deckA, deckB]) {
      if (!d) continue;
      try {
        d.pause();
        d.removeAttribute('src');
        d.load();
        setDeckGain(d, 1.0);
      } catch (_) {}
    }
    lastReportedPos = 0;
    lastReportedDur = 0;
    broadcastState('idle');
  };

  window.dilseSeek = function (seconds) {
    const target = Math.max(0, Number(seconds) || 0);
    lastReportedPos = target;
    const active = getActiveDeck();
    if (active) {
      applyStartPosition(active, target);
      updateMediaSessionPosition(target, lastReportedDur || 0);
    }
  };
})();
