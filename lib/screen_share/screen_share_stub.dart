import 'package:flutter/material.dart';

Widget createScreenShareWidget({
  required Function(bool active) onStatusChanged,
  required VoidCallback onStop,
}) {
  return const SizedBox.shrink();
}

Future<void> startScreenShare(Function(bool active) onStatusChanged, VoidCallback onStop) async {
  // No-op on native platforms
}

void stopScreenShare(VoidCallback onStop) {
  // No-op on native platforms
}
