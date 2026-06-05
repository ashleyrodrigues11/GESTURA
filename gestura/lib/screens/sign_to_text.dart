import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

class SignToTextScreen extends StatefulWidget {
  const SignToTextScreen({super.key});

  @override
  State<SignToTextScreen> createState() => _SignToTextScreenState();
}

class _SignToTextScreenState extends State<SignToTextScreen> {
  late final WebViewController _controller;
  bool _cameraGranted = false;
  bool _webViewReady = false;
  Interpreter? _interpreter;
  List<String> _labels = [];
  String _prediction = "?";
  double _confidence = 0.0;

  @override
  void initState() {
    super.initState();
    _initTfLite();
    _requestPermissions();
  }

  Future<void> _initTfLite() async {
    try {
      _interpreter = await Interpreter.fromAsset('assets/model.tflite');
      final labelsData = await rootBundle.loadString('assets/labels.txt');
      _labels = labelsData.split('\n').where((s) => s.isNotEmpty).toList();
    } catch (e) {
      debugPrint('TfLite Error: $e');
    }
  }

  Future<void> _requestPermissions() async {
    final status = await Permission.camera.request();
    if (status.isGranted) {
      setState(() => _cameraGranted = true);
      _initWebView();
    }
  }

  void _initWebView() async {
    _controller = WebViewController();

    if (_controller.platform is AndroidWebViewController) {
      AndroidWebViewController.enableDebugging(false); // disable in prod for speed
      (_controller.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
      (_controller.platform as AndroidWebViewController)
          .setOnPlatformPermissionRequest((request) => request.grant());
    }

    _controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0F111A))
      ..addJavaScriptChannel('FlutterChannel', onMessageReceived: (msg) {
        _runInference(msg.message);
      });

    final html = await rootBundle.loadString('assets/tracker.html');
    _controller.loadHtmlString(html, baseUrl: 'https://localhost/');
    if (mounted) setState(() => _webViewReady = true);
  }

  void _runInference(String featuresJson) {
    if (_interpreter == null || _labels.isEmpty) return;
    try {
      final List<dynamic> parsed = jsonDecode(featuresJson);
      if (parsed.length != 225) return;

      final input = [parsed.map((v) => (v as num).toDouble()).toList()];
      final output = List<double>.filled(_labels.length, 0).reshape([1, _labels.length]);
      _interpreter!.run(input, output);

      final probs = output[0] as List<double>;
      double maxProb = 0;
      int maxIdx = -1;
      for (int i = 0; i < probs.length; i++) {
        if (probs[i] > maxProb) { maxProb = probs[i]; maxIdx = i; }
      }

      if (maxIdx >= 0) {
        setState(() {
          _prediction = maxProb > 0.6 ? _labels[maxIdx] : '?'; 
          _confidence = maxProb;
        });
      }
    } catch (e) {
      print('Inference error: $e');
    }
  }

  @override
  void dispose() {
    _interpreter?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPortrait = MediaQuery.of(context).size.width < 768;

    Widget cameraStage = Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF0F111A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF252936)),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _cameraGranted && _webViewReady
                      ? WebViewWidget(controller: _controller)
                      : Center(
                          child: _cameraGranted
                              ? const CircularProgressIndicator()
                              : const Text('Camera Permission Required',
                                  style: TextStyle(color: Colors.white70)),
                        ),
                ),
              ),
            ),
          ],
        ),
        if (_cameraGranted)
          Positioned(
            top: 40,
            right: 16,
            child: CircleAvatar(
              backgroundColor: Colors.black54,
              child: IconButton(
                icon: const Icon(Icons.flip_camera_ios, color: Colors.white),
                onPressed: () => _controller.runJavaScript(
                    "if (typeof switchCamera === 'function') switchCamera();"),
              ),
            ),
          ),
      ],
    );

    Widget sidebar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF161A25),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              const Text(
                'SIGN RECOGNITION',
                style: TextStyle(color: Colors.white24, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 2.0),
              ),
              const SizedBox(height: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _prediction,
                  style: TextStyle(
                    fontSize: 64,
                    fontWeight: FontWeight.bold,
                    color: _prediction == '?' ? Colors.grey[700] : const Color(0xFF2B8A9E),
                  ),
                ),
              ),
              if (_confidence > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Confidence: ${(_confidence * 100).toStringAsFixed(1)}%',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: isPortrait
            ? SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: 450, child: cameraStage),
                    const SizedBox(height: 24),
                    sidebar,
                  ],
                ),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: cameraStage),
                  const SizedBox(width: 24),
                  Expanded(flex: 1, child: SingleChildScrollView(child: sidebar)),
                ],
              ),
      ),
    );
  }
}
