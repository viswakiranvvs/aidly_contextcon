// services/audio_service.dart

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart';

import 'websocket_service.dart';

class AudioService {
  final List<Uint8List> _buffer = [];
  DateTime _lastSpeechTime = DateTime.now();

  double amplitudeThreshold = 0.5;
  Duration silenceDuration = Duration(seconds: 2);

  void processAudio(Uint8List chunk, double amplitude) {
    final now = DateTime.now();

    // 1. Always add to buffer if we are currently "recording" a phrase
    // or if the noise is loud enough to start one.
    // print("Amplitude: $amplitude");
    if (amplitude > amplitudeThreshold) {
      _buffer.add(chunk);
      _lastSpeechTime = now;
    } else if (_buffer.isNotEmpty) {
      // We are in the "waiting for silence" phase.
      // Keep adding chunks so we don't cut off the end of a word.
      _buffer.add(chunk);
    }
    // debugPrint("Buffer size: ${_buffer.length} Amplitude: $amplitude");
    //
    // debugPrint("Last Speech Time: ${now.difference(_lastSpeechTime)}");

    // 2. Check for the END of speech
    // If the time since we last heard LOUD noise exceeds the limit...
    if (_buffer.isNotEmpty && now.difference(_lastSpeechTime) > silenceDuration) {
      debugPrint("Silence detected. Sending buffer of size: ${_buffer.length}");
      _sendBuffer();
      // Important: The buffer should be cleared inside _sendBuffer()
    }
  }

  void _sendBuffer() {
    debugPrint("Sending Audio Buffer");
    final encodedChunks = _buffer
        .map((chunk) => base64Encode(chunk))
        .toList();
    WebSocketService.instance.send({
      "type": "audio",
      "data": encodedChunks, // later encode/compress
    });

    _buffer.clear();
  }
}