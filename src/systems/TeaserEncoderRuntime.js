// Deterministic teaser encoding.
//
// The teaser renders frame by frame and needs the output timeline to come from
// the manifest, not from the clock. A MediaRecorder fed with manual frame
// requests stamps frames by wall-clock arrival, which stretched an 18 second
// manifest into 36 seconds of video and lost the tail whenever the encoder's
// queue was still deep at stop(). This path encodes each frame with an explicit
// timestamp (frameIndex / fps) and muxes it, so the file's duration is the
// manifest's duration and no frame is dropped for being late.
//
// Falls back to the MediaRecorder path when WebCodecs or the muxer is missing.

import { Muxer, ArrayBufferTarget } from 'webm-muxer';

let encoder = null;
let muxer = null;
let target = null;
let frames = 0;
let sampleCanvas = null;
let sampleCtx = null;

function sampleCanvasContent(canvas) {
  try {
    if (!sampleCanvas) {
      sampleCanvas = document.createElement('canvas');
      sampleCanvas.width = 64;
      sampleCanvas.height = 64;
      sampleCtx = sampleCanvas.getContext('2d', { willReadFrequently: true });
    }
    sampleCtx.drawImage(canvas, 0, 0, 64, 64);
    const data = sampleCtx.getImageData(0, 0, 64, 64).data;
    let sum = 0;
    for (let i = 0; i < data.length; i += 4) sum += data[i] + data[i + 1] + data[i + 2];
    return { sum, w: canvas.width, h: canvas.height };
  } catch (e) {
    return { error: String(e) };
  }
}

export function stashShots(summary) {
  try {
    window.__TEASER_SHOTS__ = summary;
  } catch (e) {}
}

export function diagFrame(frameIndex, shotIndex, sceneId) {
  if (frameIndex % 60 !== 0) return;
  diag({
    f: frameIndex,
    shot: shotIndex,
    scene: sceneId,
    at: Date.now(),
    q: encoder ? encoder.encodeQueueSize : -1,
  });
}

function diag(entry) {
  try {
    if (!window.__TEASER_DIAG__) window.__TEASER_DIAG__ = [];
    window.__TEASER_DIAG__.push(entry);
  } catch (e) {}
}

export function deterministicEncodeAvailable() {
  // WebCodecs is the default sink: it stamps each frame from the manifest, so
  // the file's duration is the manifest's instead of the wall clock's. The
  // MediaRecorder path stays reachable as a kill switch for a browser that
  // reports WebCodecs but cannot encode, via localStorage.vtbTeaserEncoder =
  // 'legacy'.
  let mode = 'webcodecs';
  try {
    mode = window.localStorage.getItem('vtbTeaserEncoder') || 'webcodecs';
  } catch (e) {}
  if (mode === 'legacy') {
    console.log('[TeaserEncoder] available mode=legacy');
    return false;
  }
  const supported = typeof VideoEncoder !== 'undefined' && typeof VideoFrame !== 'undefined';
  console.log('[TeaserEncoder] available mode=' + mode + ' supported=' + supported);
  return supported;
}

export function startDeterministicEncode({ fps, width, height, bitrate }) {
  if (!deterministicEncodeAvailable()) return false;
  try {
    console.log('[TeaserEncoder] start fps=' + fps + ' ' + width + 'x' + height + ' bitrate=' + bitrate);
    target = new ArrayBufferTarget();
    muxer = new Muxer({
      target,
      video: { codec: 'V_VP9', width, height, frameRate: fps },
      firstTimestampBehavior: 'offset',
    });
    encoder = new VideoEncoder({
      output: (chunk, meta) => muxer.addVideoChunk(chunk, meta),
      error: (err) => console.error('[TeaserEncoder] encode error ' + String(err)),
    });
    console.log('[TeaserEncoder] configuring vp09');
    encoder.configure({
      codec: 'vp09.00.10.08',
      width,
      height,
      bitrate: bitrate || 10000000,
      framerate: fps,
      latencyMode: 'quality',
    });
    frames = 0;
    console.log('[TeaserEncoder] configured, state=' + encoder.state);
    return true;
  } catch (err) {
    console.error('[TeaserEncoder] start failed', err);
    encoder = null;
    muxer = null;
    target = null;
    return false;
  }
}

export function encodeDeterministicFrame(canvas, frameIndex, fps) {
  if (!encoder) return false;
  try {
    const timestamp = Math.round((frameIndex * 1e6) / fps);
    const duration = Math.round(1e6 / fps);
    const frame = new VideoFrame(canvas, { timestamp, duration });
    if (frames === 60 || frames === 300 || frames === 900) {
      const s = sampleCanvasContent(canvas);
      diag({ frames, ts: timestamp, sample: s, via: 'canvas', frameW: frame.codedWidth, frameH: frame.codedHeight });
    }
    // A keyframe every second keeps the file seekable without inflating it.
    encoder.encode(frame, { keyFrame: frameIndex % Math.max(1, Math.round(fps)) === 0 });
    frame.close();
    frames += 1;
    if (frames % 300 === 0) console.log('[TeaserEncoder] encoded frames=' + frames + ' state=' + encoder.state);
    return true;
  } catch (err) {
    console.error('[TeaserEncoder] frame failed', err);
    return false;
  }
}

// Backpressure: the render loop can produce frames far faster than the encoder
// drains them, and an unbounded queue of 1080p frames crashes the tab. Wait
// until the encoder is keeping up before handing it another frame.
export function waitForEncoderQueue(max) {
  return new Promise((resolve) => {
    const tick = () => {
      if (!encoder || encoder.state === 'closed' || encoder.encodeQueueSize <= max) resolve();
      else setTimeout(tick, 4);
    };
    tick();
  });
}

export async function finishDeterministicEncode() {
  if (!encoder || !muxer || !target) {
    return { blob: null, frames: 0, error: 'no encoder running' };
  }
  try {
    console.log('[TeaserEncoder] flush start frames=' + frames + ' state=' + encoder.state);
    await Promise.race([
      encoder.flush(),
      new Promise((_, reject) => setTimeout(() => reject(new Error('flush timeout after 20s')), 20000)),
    ]);
    console.log('[TeaserEncoder] flush done frames=' + frames);
    encoder.close();
    muxer.finalize();
    const blob = new Blob([target.buffer], { type: 'video/webm' });
    diag({ done: true, frames, bytes: blob.size });
    console.log('[TeaserEncoder] muxed bytes=' + blob.size + ' frames=' + frames);
    encoder = null;
    muxer = null;
    target = null;
    if (blob.size === 0) {
      return { blob: null, frames, error: 'encoder produced no video data' };
    }
    return { blob, frames, error: null };
  } catch (err) {
    console.error('[TeaserEncoder] finish failed', err);
    encoder = null;
    muxer = null;
    target = null;
    return { blob: null, frames, error: String((err && err.message) || err) };
  }
}
