// services/frame_service.dart

import 'dart:typed_data';
import 'dart:math';
import 'websocket_service.dart';
import 'dart:convert';

class FrameService {
  Uint8List? _prevFrame;

  double threshold = 0.15; // 15% change

  bool shouldSend(Uint8List currentFrame) {
    if (_prevFrame == null) {
      _prevFrame = currentFrame;
      return true;
    }

    int diffCount = 0;
    int length = min(_prevFrame!.length, currentFrame.length);

    for (int i = 0; i < length; i += 10) { // sample every 10th byte (fast)
      if ((_prevFrame![i] - currentFrame[i]).abs() > 20) {
        diffCount++;
      }
    }

    double diffRatio = diffCount / (length / 10);

    _prevFrame = currentFrame;

    return diffRatio > threshold;
  }

  void processFrame(Uint8List frameBytes) {
    if (shouldSend(frameBytes)) {
      final base64Frame = base64Encode(frameBytes);
      WebSocketService.instance.send({
        "type": "frame",
        "data": base64Frame, // ideally base64 encode later
      });
    }
  }
}