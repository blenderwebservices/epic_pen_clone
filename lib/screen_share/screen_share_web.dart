import 'dart:html' as html;
import 'dart:js_util' as js_util;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

html.VideoElement? _globalVideoElement;
html.MediaStream? _globalStream;

Widget createScreenShareWidget({
  required Function(bool active) onStatusChanged,
  required VoidCallback onStop,
}) {
  return WebScreenShareView(
    onStatusChanged: onStatusChanged,
    onStop: onStop,
  );
}

class WebScreenShareView extends StatefulWidget {
  final Function(bool active) onStatusChanged;
  final VoidCallback onStop;

  const WebScreenShareView({
    super.key,
    required this.onStatusChanged,
    required this.onStop,
  });

  @override
  State<WebScreenShareView> createState() => _WebScreenShareViewState();
}

class _WebScreenShareViewState extends State<WebScreenShareView> {
  late final String _viewId;

  @override
  void initState() {
    super.initState();
    _viewId = 'screen-share-video-${DateTime.now().millisecondsSinceEpoch}';
    
    // Register the video element factory
    ui_web.platformViewRegistry.registerViewFactory(_viewId, (int viewId) {
      final video = html.VideoElement()
        ..autoplay = true
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'cover';
        
      _globalVideoElement = video;
      if (_globalStream != null) {
        video.srcObject = _globalStream;
      }
      return video;
    });
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewId);
  }
}

Future<void> startScreenShare(Function(bool active) onStatusChanged, VoidCallback onStop) async {
  try {
    final mediaDevices = html.window.navigator.mediaDevices;
    if (mediaDevices == null) return;
    
    final promise = js_util.callMethod(mediaDevices, 'getDisplayMedia', [
      js_util.jsify({'video': true, 'audio': false})
    ]);
    final stream = await js_util.promiseToFuture<html.MediaStream>(promise);
    _globalStream = stream;
    
    if (_globalVideoElement != null) {
      _globalVideoElement!.srcObject = stream;
    }
    
    // Listen for the stream ending (e.g. user clicks "Stop Sharing" in the browser overlay)
    stream.getVideoTracks().forEach((track) {
      track.addEventListener('ended', (event) {
        stopScreenShare(onStop);
      });
    });
    
    onStatusChanged(true);
  } catch (e) {
    debugPrint("Failed to start screen share: $e");
    onStatusChanged(false);
  }
}

void stopScreenShare(VoidCallback onStop) {
  _globalStream?.getTracks().forEach((track) => track.stop());
  _globalStream = null;
  if (_globalVideoElement != null) {
    _globalVideoElement!.srcObject = null;
  }
  onStop();
}
