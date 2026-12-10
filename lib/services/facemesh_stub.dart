void startFaceMeshNative(
  void Function(String) onData, {
  void Function(String message)? onError,
}) {
  onError?.call('Eye tracking is not supported on this platform.');
}

void stopFaceMeshNative() {}
