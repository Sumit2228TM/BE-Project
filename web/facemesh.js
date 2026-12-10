// MediaPipe FaceLandmarker for EyeUnlock on the web.
//
// Dispatches window "FaceMeshGaze" events whose detail is a JSON string:
//   face found: {"f":1,"t":ms,"a":aspect,"p":[x,y,...],"b":[blendshape scores]}
//   no face:    {"f":0,"t":ms}
// "p" holds the landmarks listed in LANDMARKS (same order as
// lib/eye_tracking/gaze_engine.dart), "b" the scores listed in BLENDSHAPES.
// All gaze maths happens in Dart so web and Android behave the same.
//
// The version is pinned so the JS bundle and WASM files always match.
import {
  FaceLandmarker,
  FilesetResolver,
} from 'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14/vision_bundle.mjs';

const WASM_URL = 'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14/wasm';
const MODEL_URL =
  'https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task';

const LANDMARKS = [
  33, 133, 159, 145, 468,
  362, 263, 386, 374, 473,
  1, 10, 152, 234, 454,
  160, 144, 158, 153,
  385, 380, 387, 373,
];
const BLENDSHAPES = [
  'eyeBlinkLeft', 'eyeBlinkRight',
  'eyeLookDownLeft', 'eyeLookDownRight',
  'eyeLookInLeft', 'eyeLookInRight',
  'eyeLookOutLeft', 'eyeLookOutRight',
  'eyeLookUpLeft', 'eyeLookUpRight',
];

let faceLandmarker = null;
let landmarkerPromise = null;
let videoElement = null;
let stream = null;
let rafId = 0;
let running = false;
let lastVideoTime = -1;
let lastNoFaceSent = 0;

async function createLandmarker() {
  const vision = await FilesetResolver.forVisionTasks(WASM_URL);
  const options = (delegate) => ({
    baseOptions: { modelAssetPath: MODEL_URL, delegate },
    runningMode: 'VIDEO',
    numFaces: 1,
    outputFaceBlendshapes: true,
    minFaceDetectionConfidence: 0.5,
    minFacePresenceConfidence: 0.5,
    minTrackingConfidence: 0.5,
  });
  try {
    return await FaceLandmarker.createFromOptions(vision, options('GPU'));
  } catch (e) {
    console.warn('[FaceMesh] GPU delegate failed, falling back to CPU', e);
    return FaceLandmarker.createFromOptions(vision, options('CPU'));
  }
}

async function setupFaceMesh() {
  if (running) return;
  running = true;
  try {
    // Ask for the camera first so the permission prompt appears right away,
    // while the model downloads in parallel.
    if (!landmarkerPromise) landmarkerPromise = createLandmarker();
    stream = await navigator.mediaDevices.getUserMedia({
      video: {
        facingMode: 'user',
        width: { ideal: 1280 },
        height: { ideal: 720 },
        frameRate: { ideal: 30 },
      },
      audio: false,
    });
    faceLandmarker = await landmarkerPromise;
    if (!running) {
      // stopFaceMesh() was called while we were waiting.
      stream.getTracks().forEach((t) => t.stop());
      stream = null;
      return;
    }

    videoElement = document.createElement('video');
    videoElement.setAttribute('autoplay', '');
    videoElement.setAttribute('playsinline', '');
    videoElement.muted = true;
    videoElement.srcObject = stream;
    await videoElement.play();
    lastVideoTime = -1;
    predictWebcam();
  } catch (e) {
    running = false;
    if (stream) {
      stream.getTracks().forEach((t) => t.stop());
      stream = null;
    }
    if (!faceLandmarker) landmarkerPromise = null;
    throw e;
  }
}

function send(obj) {
  window.dispatchEvent(new CustomEvent('FaceMeshGaze', { detail: JSON.stringify(obj) }));
}

function predictWebcam() {
  if (!running || !videoElement || !faceLandmarker) return;
  if (videoElement.readyState >= 2 && videoElement.currentTime !== lastVideoTime) {
    lastVideoTime = videoElement.currentTime;
    const now = performance.now();
    try {
      const results = faceLandmarker.detectForVideo(videoElement, now);
      if (results.faceLandmarks && results.faceLandmarks.length > 0) {
        const lm = results.faceLandmarks[0];
        const p = [];
        for (const i of LANDMARKS) {
          const pt = lm[i];
          p.push(Math.round(pt.x * 1e5) / 1e5, Math.round(pt.y * 1e5) / 1e5);
        }
        let b = null;
        const shapes = results.faceBlendshapes && results.faceBlendshapes[0];
        if (shapes && shapes.categories) {
          const byName = {};
          for (const c of shapes.categories) byName[c.categoryName] = c.score;
          b = BLENDSHAPES.map((n) => Math.round((byName[n] || 0) * 1e4) / 1e4);
        }
        const aspect = videoElement.videoWidth / Math.max(1, videoElement.videoHeight);
        send({ f: 1, t: now, a: aspect, p, b });
      } else if (now - lastNoFaceSent > 250) {
        lastNoFaceSent = now;
        send({ f: 0, t: now });
      }
    } catch (e) {
      console.warn('[FaceMesh] detection error', e);
    }
  }
  rafId = requestAnimationFrame(predictWebcam);
}

function stopFaceMesh() {
  running = false;
  if (rafId) cancelAnimationFrame(rafId);
  rafId = 0;
  if (stream) {
    stream.getTracks().forEach((track) => track.stop());
    stream = null;
  }
  if (videoElement) {
    videoElement.srcObject = null;
    videoElement = null;
  }
}

window.startFaceMesh = setupFaceMesh;
window.stopFaceMesh = stopFaceMesh;
