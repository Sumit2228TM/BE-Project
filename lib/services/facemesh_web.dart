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

/// Starts MediaPipe FaceMesh in the browser (see web/facemesh.js) and streams
/// JSON strings `{"x":..,"y":..,"blink":"none|single|double|triple"}` to [onData].
void startFaceMeshNative(
  void Function(String) onData, {
  void Function(String message)? onError,
}) {
  final hasApi = globalContext.has('startFaceMesh');
  if (!hasApi) {
    onError?.call(
      'Eye tracking script failed to load. Check your internet connection.',
    );
    return;
  }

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

  _startFaceMesh().toDart.catchError((Object e) {
    final msg = e.toString();
    if (msg.contains('NotAllowed') || msg.contains('Permission')) {
      onError?.call(
        'Camera access was blocked. Allow the camera in your browser and reopen EyeUnlock.',
      );
    } else if (msg.contains('NotFound')) {
      onError?.call('No camera was found.');
    } else {
      onError?.call('Eye tracking could not start: $msg');
    }
    return null;
  });
}

void stopFaceMeshNative() {
  if (_listener != null) {
    _removeEventListener('FaceMeshGaze'.toJS, _listener!);
    _listener = null;
  }
  if (globalContext.has('stopFaceMesh')) _stopFaceMesh();
}
