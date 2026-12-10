import 'dart:async';

import 'package:flutter/services.dart';

const MethodChannel _methodChannel = MethodChannel('neuro_link/facemesh');
const EventChannel _eventChannel = EventChannel('neuro_link/gaze_stream');

StreamSubscription<dynamic>? _subscription;

/// Starts the native (Android CameraX + MediaPipe) face mesh and streams JSON
/// strings `{"x":..,"y":..,"blink":"none|single|double|triple"}` to [onData].
void startFaceMeshNative(
  void Function(String) onData, {
  void Function(String message)? onError,
}) {
  // Only ever keep one subscription, otherwise every visit to the screen
  // would add another listener and fire each blink several times.
  _subscription?.cancel();
  _subscription = _eventChannel.receiveBroadcastStream().listen(
    (data) => onData(data.toString()),
    onError: (Object e) => onError?.call('Camera stream error: $e'),
  );
  _methodChannel
      .invokeMethod<bool>('start')
      .then((started) {
        if (started != true) {
          onError?.call('Camera permission is needed for eye tracking.');
        }
      })
      .catchError((Object e) {
        onError?.call('Eye tracking is not available on this device.');
      });
}

void stopFaceMeshNative() {
  _subscription?.cancel();
  _subscription = null;
  _methodChannel.invokeMethod<bool>('stop').catchError((Object _) => false);
}
