import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('window.startFaceMesh')
external JSPromise<JSAny?> _startFaceMesh();

@JS('window.stopFaceMesh')
external void _stopFaceMesh();

@JS('window.addEventListener')
external void _addEventListener(JSString type, JSFunction listener);

@JS('window.removeEventListener')
external void _removeEventListener(JSString type, JSFunction listener);

JSFunction? _listener;

/// Bumped on every start/stop so a late error from an old attempt is ignored.
int _generation = 0;

/// Starts MediaPipe FaceMesh in the browser (see web/facemesh.js) and streams
/// JSON strings `{"x":..,"y":..,"blink":"none|single|double|triple"}` to [onData].
void startFaceMeshNative(
  void Function(String) onData, {
  void Function(String message)? onError,
}) {
  // Replace any previous listener so blinks are not delivered twice.
  if (_listener != null) {
    _removeEventListener('FaceMeshGaze'.toJS, _listener!);
  }
  _listener = ((JSObject event) {
    final detail = event.getProperty('detail'.toJS);
    if (detail.isA<JSString>()) {
      onData((detail as JSString).toDart);
    }
  }).toJS;
  _addEventListener('FaceMeshGaze'.toJS, _listener!);
  _start(onError, DateTime.now(), ++_generation);
}

void _start(
  void Function(String message)? onError,
  DateTime since,
  int generation,
) {
  if (generation != _generation) return;
  if (!globalContext.has('startFaceMesh')) {
    // facemesh.js may still be loading: keep checking for a few seconds.
    if (DateTime.now().difference(since) < const Duration(seconds: 8)) {
      Future<void>.delayed(
        const Duration(milliseconds: 200),
        () => _start(onError, since, generation),
      );
    } else {
      onError?.call(
        'The eye tracking script did not load. Reload the page and try again.',
      );
    }
    return;
  }
  _startFaceMesh().toDart.catchError((Object e) {
    if (generation == _generation) {
      onError?.call(cameraErrorMessage(e.toString()));
    }
    return null;
  });
}

/// Turns the error codes from web/facemesh.js into instructions.
String cameraErrorMessage(String msg) {
  if (msg.contains('InsecureContext')) {
    return 'The browser only allows the camera on https:// links or on localhost. '
        'Open NeuroLink with the https link (start_neurolink.ps1 -Public), '
        'or on this laptop at http://localhost:8765.';
  }
  if (msg.contains('CameraBlocked')) {
    return 'The camera is blocked for this site, so the browser will not ask again. '
        'Click the camera icon (or the lock) at the left of the address bar, '
        'choose Allow, then press Allow camera below.';
  }
  if (msg.contains('CameraDismissed') ||
      msg.contains('NotAllowed') ||
      msg.contains('Permission')) {
    return 'Camera permission was not given. Press Allow camera below and '
        'choose Allow when the browser asks.';
  }
  if (msg.contains('NoCamera') || msg.contains('NotFound')) {
    return 'No camera was found. Connect a webcam, then press Allow camera below.';
  }
  if (msg.contains('CameraBusy')) {
    return 'The camera is being used by another app (Zoom, Teams, Camera…). '
        'Close it, then press Allow camera below.';
  }
  if (msg.contains('ModelLoadFailed')) {
    return 'The eye tracking model could not be downloaded. '
        'Check the internet connection, then press Allow camera below.';
  }
  return 'Eye tracking could not start: $msg';
}

void stopFaceMeshNative() {
  _generation++;
  if (_listener != null) {
    _removeEventListener('FaceMeshGaze'.toJS, _listener!);
    _listener = null;
  }
  if (globalContext.has('stopFaceMesh')) _stopFaceMesh();
}
