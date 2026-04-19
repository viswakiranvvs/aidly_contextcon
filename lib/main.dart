import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:camera/camera.dart';
import 'package:record/record.dart';
import 'services/websocket_service.dart';
import 'services/frame_service.dart';
import 'services/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:audioplayers/audioplayers.dart';
// import 'package:web/web.dart' as web;
// import 'dart:js_interop';
import 'package:audio_session/audio_session.dart' as session_lib;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Request permissions at startup
  if (!kIsWeb) {
    await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();
  }
  await [
    Permission.camera,
    Permission.microphone,
  ].request();

  final session = await session_lib.AudioSession.instance;
  await session.configure(session_lib.AudioSessionConfiguration(
    avAudioSessionCategory: session_lib.AVAudioSessionCategory.playAndRecord,
    avAudioSessionCategoryOptions: session_lib.AVAudioSessionCategoryOptions.allowBluetooth,
    avAudioSessionMode: session_lib.AVAudioSessionMode.spokenAudio,
    avAudioSessionRouteSharingPolicy: session_lib.AVAudioSessionRouteSharingPolicy.defaultPolicy,
    avAudioSessionSetActiveOptions: session_lib.AVAudioSessionSetActiveOptions.none,
    androidAudioAttributes: const session_lib.AndroidAudioAttributes(
      contentType: session_lib.AndroidAudioContentType.speech,
      flags: session_lib.AndroidAudioFlags.none,
      usage: session_lib.AndroidAudioUsage.voiceCommunication,
    ),
    androidAudioFocusGainType: session_lib.AndroidAudioFocusGainType.gain,
    androidWillPauseWhenDucked: true,
  ));


  final cameras = await availableCameras();
  runApp(MyApp(cameras: cameras));
}

class MyApp extends StatelessWidget {
  final List<CameraDescription> cameras;
  const MyApp({super.key, required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aidly AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: HomePage(cameras: cameras),
    );
  }
}

class HomePage extends StatefulWidget {
  final List<CameraDescription> cameras;
  const HomePage({super.key, required this.cameras});

  @override
  State<HomePage> createState() => _HomePageState();
}

final List<String> _audioQueue = [];
bool _isPlaying = false;

Future<void> _handleAudio(AudioPlayer player,String base64Audio) async {
  _audioQueue.add(base64Audio);
  if (!_isPlaying) {
    _playNext(player);
  }

}

Future<void> _playNext(AudioPlayer player) async {
  if (_audioQueue.isEmpty) {
    _isPlaying = false;
    return;
  }

  _isPlaying = true;

  final audio = _audioQueue.removeAt(0);

  if (kIsWeb) {
    await handleAudioWeb(player, audio);
  } else {
    await handleAudioMobile(player, audio);
  }
}



Future<void> handleAudioMobile(AudioPlayer player,String base64audio) async {
  try {
    debugPrint("Handling audio");
    final bytes = base64Decode(base64audio);

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/response.mp3');
    await file.writeAsBytes(bytes);

    // await player.setFilePath(file.path);
    await player.play(DeviceFileSource(file.path));
    // await player.
    // await player.stop();
  } catch (e) {
    print("Audio decode error: $e");
  }
}

Future<void> handleAudioWeb(AudioPlayer player,String base64audio) async {
  try {
    final bytes = base64Decode(base64audio);

    // Create Blob
    // final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'audio/mp3'));
    //
    // // 2. Create Object URL
    // // Instead of html.Url, we use web.URL
    // final String url = web.URL.createObjectURL(blob);
    //
    // // Play
    // await player.play(UrlSource(url));
    // // await player.play();
    //
    // // Cleanup (optional but good)
    // web.URL.revokeObjectURL(url);
    // html.Url.revokeObjectUrl(url);

  } catch (e) {
    print("Web audio error: $e");
  }
}

class _HomePageState extends State<HomePage> {
  final FrameService _frameService = FrameService();
  final AudioService _audioService = AudioService();
  final AudioRecorder _audioRecorder = AudioRecorder();
  final player = AudioPlayer();

  // player.setAudioContext(ctx);
  // player.setAudioContext(AudioContextConfig(
  //   forceSpeaker: true,
  //   handleAudioFocus: false,
  // ).build());


  CameraController? _cameraController;
  Timer? _frameTimer;

  String _status = "Idle";
  String _response = "No response yet";
  bool _running = false;
  double currentAmp = 0.0;
  late StreamSubscription _wsSubscription;
  bool _micActive = false;

  @override
  void initState() {
    super.initState();
    WebSocketService.instance.connect();
    initAudioListener(player);
    // _wsSubscription = WebSocketService.instance.stream.listen((data) {
    //   print("Got some data");
    //   final type = data["type"];
    //
    //   if (type == "audio") {
    //     _handleAudio(player,data["data"]);
    //   } else if (type == "text") {
    //     if (mounted) {
    //       setState(() {
    //         _response = data["message"];
    //       });
    //     }
    //   }
    // });
  }

  @override
  void dispose() {
    _wsSubscription.cancel();
    _stopAll();
    _audioRecorder.dispose();
    super.dispose();
  }

  void initAudioListener(AudioPlayer player) {
    player.onPlayerComplete.listen((event) async {
      print("Audio queue length: ${_audioQueue.length}");
      if (_audioQueue.isEmpty) {
        setState(() {
          _response="Mic On";
        });
        print("As audio is complete, restarting mic");
        await _restartMic();
      }
      _playNext(player); // 🔥 play next only after complete
      // Force reset the audio session to "communication" mode to wake up the mic
      // final session = await session_lib.AudioSession.instance;
      // await session.setActive(true);



      print("Playback finished: Mic should be active now.");
    });

    player.setAudioContext(
      AudioContext(
        android: AudioContextAndroid(
          isSpeakerphoneOn: true,
          stayAwake: true,
          contentType: AndroidContentType.speech,
          usageType: AndroidUsageType.media,
        ),
      ),
    );

    player.onPlayerStateChanged.listen((state) async {
      if (state == PlayerState.completed || state == PlayerState.stopped) {
        // Force reset the audio session to "communication" mode to wake up the mic
        final session = await session_lib.AudioSession.instance;
        await session.setActive(true);
        // if(_audioQueue.isEmpty) {
        //   _restartMic();
        // }
        print("Playback finished: Mic should be active now.");
      }
    });
  }


  Future<void> _initializeCamera() async {
    final backCamera = widget.cameras.firstWhere(
          (camera) => camera.lensDirection == CameraLensDirection.back,
      orElse: () => widget.cameras.first,
    );

    _cameraController = CameraController(
      backCamera,
      ResolutionPreset.medium,
      enableAudio: false,
    );

    await _cameraController!.initialize();
  }

  Future<void> _restartMic() async {
    try {
      print("Restarting mic...");

      await _audioRecorder.stop();
      _micActive=false;
      await Future.delayed(const Duration(milliseconds: 200));
      await _startMic();
      // if (_running) {
      //   await _startMic();
      // }

    } catch (e) {
      print("Mic restart error: $e");
    }
  }

  Future<void> _startMic() async {
    if (_micActive) return;
    _micActive = true;
    const double noiseThreshold = 0.12;
    if (await _audioRecorder.hasPermission()) {
      if (kIsWeb) {
        // print("Web");
        final stream = await _audioRecorder.startStream(const RecordConfig(
          encoder: AudioEncoder.pcm16bits, // Standard for VLMs
          sampleRate: 16000,
          numChannels: 1,
          // These help the browser "focus" on the voice
          autoGain: true,
          echoCancel: true,
          noiseSuppress: true,
        ));

        stream.listen((data) async {
          if (!_running) return;
          final amp = await _audioRecorder.getAmplitude();
          double linearAmp = (amp.current + 60).clamp(0, 60) / 60;

          // 3. Pass to your service
          _audioService.processAudio(data, linearAmp);
          // _audioService.processAudio(data, amp.current.abs() / 50.0);
        });
      } else {
        const config = RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          androidConfig: AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceRecognition,
          ),
        );
        // final audioRecorder = AudioRecorder();
        final stream = await _audioRecorder.startStream(config);
        double smoothedAmp = 0.0;

        stream.listen((data) async {
          if (!_running) return;

          try {
            final amp = await _audioRecorder.getAmplitude();
            double db = amp.current;

            if (db.isInfinite || db.isNaN) {
              db = -60.0;
            }

            const double minDb = -60.0;

            double linearAmp;

            if (db <= minDb) {
              linearAmp = 0.0;
            } else if (db >= 0.0) {
              linearAmp = 1.0;
            } else {
              linearAmp = (db - minDb) / (-minDb);
            }

            smoothedAmp = 0.8 * smoothedAmp + 0.2 * linearAmp;
            double displayAmp = smoothedAmp > noiseThreshold ? smoothedAmp : 0.0;
            print("amplituted ${linearAmp}");

            setState(() {
              currentAmp = displayAmp;
              // _response = displayAmp.toStringAsFixed(2);
            });

            _audioService.processAudio(data, linearAmp);

          } catch (e) {
            print("Audio error: $e");
          }
        });
      }
    }
  }

  Future<void> start() async {
    if (_running) return;

    setState(() {
      _status = "Initializing...";
    });

    try {
      WebSocketService.instance.connect();
      // _wsSubscription.cancel();
      _wsSubscription = WebSocketService.instance.stream.listen((data) {
        print("Got some data");
        final type = data["type"];

        if (type == "audio") {
          _handleAudio(player,data["data"]);
          _response = "Received Audio";
        } else if (type == "text") {
          if (mounted) {
            setState(() {
              _response = data["message"];
            });
          }
        }
      });
      await _initializeCamera();
      await _startMic();

      setState(() {
        _running = true;
        _status = "Observing...";
      });

      _frameTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
        if (!_running || _cameraController == null || !_cameraController!.value.isInitialized) {
          return;
        }

        try {
          // Check again right before the async call
          if (_cameraController != null && _cameraController!.value.isInitialized) {
            final image = await _cameraController!.takePicture();
            // Check again after the await, as the controller might have been disposed during takePicture
            if (!_running || _cameraController == null) return;
            final bytes = await image.readAsBytes();
            _frameService.processFrame(bytes);
          }
        } catch (e) {
          debugPrint("Error capturing frame: $e");
        }
      });
    } catch (e) {
      debugPrint("Error starting: $e");
      setState(() {
        _status = "Error starting";
      });
      _stopAll();
    }
  }

  void _stopAll() {
    _running = false;
    _frameTimer?.cancel();
    _frameTimer = null;
    player.stop();

    // Check if initialized before disposing to avoid errors
    if (_cameraController != null) {
      final controller = _cameraController!;
      _cameraController = null; // Clear reference first
      controller.dispose();
    }

    _audioRecorder.stop();
    _micActive=false;
    _audioQueue.clear();
    _isPlaying = false;
  }

  void stop() {
    _stopAll();
    setState(() {
      _status = "Stopped";
    });
    WebSocketService.instance.disconnect();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Aidly AI')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text("Status: $_status", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text("Response: $_response"),
            const SizedBox(height: 20),
            if (_cameraController != null && _cameraController!.value.isInitialized)
              SizedBox(
                height: 300,
                width: 300,
                child: CameraPreview(_cameraController!),
              )
            else
              Container(
                height: 300,
                width: 300,
                color: Colors.grey[300],
                child: const Icon(Icons.camera_alt, size: 100, color: Colors.grey),
              ),
            const SizedBox(height: 40),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton(
                  onPressed: _running ? null : start,
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                  child: const Text("Start"),
                ),
                const SizedBox(width: 20),
                ElevatedButton(
                  onPressed: !_running ? null : stop,
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                  child: const Text("Stop"),
                ),
              ],
            ),
            const SizedBox(height: 20),
            buildWave(),
          ],
        ),
      ),
    );
  }

  Widget buildWave() {
    final random = Random();
    // Threshold should match what your service sends
    final bool isSpeaking = currentAmp > 0.12;
    print(currentAmp);

    return SizedBox(
      height: 50,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(48, (i) {
          // 1. Determine base height
          double height = 4.0;

          if (isSpeaking) {
            final center = 24;
            final distance = (i - center).abs();
            final falloff = (1 - (distance / center)).clamp(0.2, 1.0);

            // 2. Only apply variation if there is actual signal
            // We use currentAmp as a multiplier for the variation itself
            final variation = 0.8 + (random.nextDouble() * 0.4 * currentAmp);

            // 3. Calculate dynamic height
            height = (currentAmp * 45 * falloff * variation).clamp(4.0, 50.0);
          }

          // 4. Color Logic
          final color = isSpeaking
              ? Colors.black87 // Darker for visibility
              : Colors.black12; // Very faint when silent

          return AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeInOut,
            width: 3,
            height: height,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(10),
              boxShadow: isSpeaking && currentAmp > 0.2
                  ? [
                BoxShadow(
                  color: Colors.cyanAccent.withOpacity(0.3 * currentAmp),
                  blurRadius: 4,
                )
              ]
                  : [],
            ),
          );
        }),
      ),
    );
  }
}
