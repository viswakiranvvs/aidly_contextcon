import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';

class WebSocketService {
  static final WebSocketService instance = WebSocketService._internal();
  factory WebSocketService() => instance;

  WebSocketService._internal();

  WebSocketChannel? _channel;
  bool _isConnected = false;

  void connect() {
    if (_isConnected) return;
    try {
      _channel = WebSocketChannel.connect(
        Uri.parse('ws://192.168.209.86:8004/ws'),
      );
      _isConnected = true;
    } catch (e) {
      _isConnected = false;
    }
  }

  void send(Map<String, dynamic> data) {
    if (_isConnected && _channel != null) {
      try {
        _channel?.sink.add(jsonEncode(data));
      } catch (e) {
        _isConnected = false;
      }
    }
  }

  Stream<dynamic> get stream {
    if (_channel == null) return const Stream.empty();

    return _channel!.stream.map((event) {
      try {
        return jsonDecode(event as String);
      } catch (e) {
        return {"type": "error", "message": "Decode failed"};
      }
    }).handleError((error) {
      _isConnected = false;
    });
  }

  void disconnect() {
    _isConnected = false;
    _channel?.sink.close();
    _channel = null;
  }
}
