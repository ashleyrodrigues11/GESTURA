import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

class VideoCallScreen extends StatefulWidget {
  final String channelName;
  final bool isCaller;

  const VideoCallScreen({
    super.key,
    required this.channelName,
    required this.isCaller,
  });

  @override
  State<VideoCallScreen> createState() => _VideoCallScreenState();
}

class _VideoCallScreenState extends State<VideoCallScreen> {
  // WebRTC
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  RTCDataChannel? _dataChannel;
  Uint8List? _remoteAIVideoFrame;

  // AI Tracking state
  late final WebViewController _trackerController;
  bool _isAITracking = false;
  String _localPrediction = '';

  // Call Controls
  bool _isMuted = false;
  bool _isFrontCamera = true;
  Interpreter? _interpreter;
  List<String> _labels = [];
  bool _hasExited = false;
  bool _isRestoringCamera = false;
  bool _remoteIsAITracking = false;
  Timer? _disconnectTimer;

  // Signaling guards
  bool _remoteDescSet = false;
  bool _answerSet = false;
  final List<RTCIceCandidate> _pendingCandidates = [];
  StreamSubscription<DocumentSnapshot>? _signalingSub;
  StreamSubscription<QuerySnapshot>? _candidatesSub;

  final Map<String, dynamic> _iceConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ]
  };

  @override
  void initState() {
    super.initState();
    _initializeAll();
  }

  Future<void> _initializeAll() async {
    // Initialize background elements safely
    await _initRenderers();
    await _initTfLite();
    _initTracker();

    // Start WebRTC streams
    _initCall();
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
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

  void _initTracker() {
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is AndroidWebViewPlatform) {
      params = AndroidWebViewControllerCreationParams();
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    _trackerController = WebViewController.fromPlatformCreationParams(params);

    if (_trackerController.platform is AndroidWebViewController) {
      (_trackerController.platform as AndroidWebViewController)
          .setOnPlatformPermissionRequest((request) => request.grant());
    }

    _trackerController
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..addJavaScriptChannel(
        'FlutterChannel',
        onMessageReceived: (JavaScriptMessage message) async {
          _runInference(message.message);
        },
      )
      ..addJavaScriptChannel(
        'VideoSink',
        onMessageReceived: (JavaScriptMessage message) {
          if (_dataChannel?.state == RTCDataChannelState.RTCDataChannelOpen) {
            _dataChannel!.send(RTCDataChannelMessage(message.message));
          }
        },
      )
      ..loadFlutterAsset('assets/tracker.html');
  }

  // ─── Clean Signaling Flow ────────────────────────────────────────────────

  Future<void> _initCall() async {
    // Step 1: Get local media for both parties
    try {
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {'facingMode': 'user'},
      });
      if (mounted) setState(() => _localRenderer.srcObject = _localStream);
    } catch (e) {
      debugPrint("Error getting user media: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Camera/Microphone access denied or unavailable: $e', 
                   style: const TextStyle(color: Colors.white)),
          backgroundColor: Colors.red,
        ));
      }
    }

    // Step 2: Create peer connection
    _peerConnection = await createPeerConnection(_iceConfig);

    // Step 3: Add local tracks (if we have them)
    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }
    }

    // Step 3.5: Create DataChannel for Proxying live AI video frames
    void setupDataChannel(RTCDataChannel channel) {
      channel.onMessage = (RTCDataChannelMessage message) {
        if (message.isBinary) return;
        if (_remoteIsAITracking) {
          try {
            final b64 = message.text.split(',').last;
            if (mounted) {
              setState(() => _remoteAIVideoFrame = base64Decode(b64));
            }
          } catch (_) {}
        }
      };
    }

    if (widget.isCaller) {
      _dataChannel = await _peerConnection!.createDataChannel('ai_video', RTCDataChannelInit());
      setupDataChannel(_dataChannel!);
    } else {
      _peerConnection!.onDataChannel = (channel) {
        if (channel.label == 'ai_video') {
          _dataChannel = channel;
          setupDataChannel(_dataChannel!);
        }
      };
    }

    // Step 4: ICE candidate handler - store locally until sent
    _peerConnection!.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      FirebaseFirestore.instance
          .collection('calls')
          .doc(widget.channelName)
          .collection('candidates')
          .add({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
        'type': widget.isCaller ? 'caller' : 'receiver',
      });
    };

    // Step 5: Remote track handler
    _peerConnection!.onTrack = (event) {
      if (event.streams.isNotEmpty && mounted) {
        setState(() => _remoteRenderer.srcObject = event.streams[0]);
      }
    };

    // Step 6: Connection state monitor — auto-end if peer drops
    _peerConnection!.onConnectionState = (state) {
      debugPrint('PeerConnection state: $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        // Give 4 seconds for a brief network blip before ending
        _disconnectTimer ??= Timer(const Duration(seconds: 4), () {
          if (!_hasExited) _endCall();
        });
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        // Cancel pending disconnect timer if connection recovers
        _disconnectTimer?.cancel();
        _disconnectTimer = null;
      }
    };

    // Step 6: If caller, create and upload offer
    if (widget.isCaller) {
      final offer = await _peerConnection!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': true,
      });
      await _peerConnection!.setLocalDescription(offer);
      await FirebaseFirestore.instance
          .collection('calls')
          .doc(widget.channelName)
          .update({'offer': {'type': offer.type, 'sdp': offer.sdp}});
    }

    // Step 7: Start listening for signaling events
    _startSignalingListener();
    _startCandidatesListener();
  }

  void _startSignalingListener() {
    _signalingSub = FirebaseFirestore.instance
        .collection('calls')
        .doc(widget.channelName)
        .snapshots()
        .listen((snapshot) async {
      if (!snapshot.exists || _peerConnection == null) return;
      final data = snapshot.data() as Map<String, dynamic>;
      final String status = data['status'] ?? '';

      // Call ended or declined - show notification and exit
      if ((status == 'declined' || status == 'ended') && !_hasExited) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: const Row(children: [
              Icon(Icons.call_end_rounded, color: Colors.white),
              SizedBox(width: 8),
              Text('Call Ended', style: TextStyle(fontWeight: FontWeight.bold)),
            ]),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            duration: const Duration(seconds: 2),
          ));
        }
        _cleanupAndExit();
        return;
      }
      
      // Update remote AI tracking status
      final bool remoteAITrackingActive = data[widget.isCaller ? 'receiverAITracking' : 'callerAITracking'] ?? false;
      if (mounted && _remoteIsAITracking != remoteAITrackingActive) {
        setState(() => _remoteIsAITracking = remoteAITrackingActive);
      }

      // Receiver: set remote description from offer and create answer
      if (!widget.isCaller && data['offer'] != null && !_remoteDescSet) {
        _remoteDescSet = true;
        final offer = RTCSessionDescription(
            data['offer']['sdp'], data['offer']['type']);
        await _peerConnection!.setRemoteDescription(offer);

        // Drain any pending candidates
        for (final c in _pendingCandidates) {
          await _peerConnection!.addCandidate(c);
        }
        _pendingCandidates.clear();

        // Create and upload answer
        final answer = await _peerConnection!.createAnswer({
          'offerToReceiveAudio': true,
          'offerToReceiveVideo': true,
        });
        await _peerConnection!.setLocalDescription(answer);
        await FirebaseFirestore.instance
            .collection('calls')
            .doc(widget.channelName)
            .update({'answer': {'type': answer.type, 'sdp': answer.sdp}});
      }

      // Caller: set remote description from answer
      if (widget.isCaller && data['answer'] != null && !_answerSet) {
        _answerSet = true;
        final answer = RTCSessionDescription(
            data['answer']['sdp'], data['answer']['type']);
        await _peerConnection!.setRemoteDescription(answer);

        // Drain any pending candidates
        for (final c in _pendingCandidates) {
          await _peerConnection!.addCandidate(c);
        }
        _pendingCandidates.clear();
      }
    });
  }

  void _startCandidatesListener() {
    _candidatesSub = FirebaseFirestore.instance
        .collection('calls')
        .doc(widget.channelName)
        .collection('candidates')
        .snapshots()
        .listen((snapshot) async {
      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final data = change.doc.data() as Map<String, dynamic>;

        // Only accept candidates from the OTHER party
        final bool isRemote = (widget.isCaller && data['type'] == 'receiver') ||
            (!widget.isCaller && data['type'] == 'caller');
        if (!isRemote) continue;

        final candidate = RTCIceCandidate(
          data['candidate'],
          data['sdpMid'],
          data['sdpMLineIndex'],
        );

        // If remote desc not set yet, queue the candidate
        if (!_remoteDescSet && !_answerSet) {
          _pendingCandidates.add(candidate);
        } else if (_peerConnection != null) {
          await _peerConnection!.addCandidate(candidate);
        }
      }
    });
  }

  // ─── Inference & Captions ────────────────────────────────────────────────

  void _runInference(String featuresJson) {
    if (_interpreter == null || _labels.isEmpty || !_isAITracking) return;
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
        final detected = maxProb > 0.6 ? _labels[maxIdx] : '?';
        if (detected != '?' && detected != _localPrediction) {
          setState(() => _localPrediction = detected);
          _sendTranslation(detected);
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted && _localPrediction == detected) setState(() => _localPrediction = '');
          });
        }
      }
    } catch (e) {
      debugPrint('Inference error: $e');
    }
  }

  Future<void> _sendTranslation(String text) async {
    await FirebaseFirestore.instance.collection('calls').doc(widget.channelName).update({
      'lastCaption': text,
      'captionTimestamp': FieldValue.serverTimestamp(),
    });
  }

  // ─── Camera Controls ─────────────────────────────────────────────────────

  Future<void> _switchCamera() async {
    if (_localStream == null) return;
    try {
      final videoTrack = _localStream!.getVideoTracks().first;
      await Helper.switchCamera(videoTrack);
      setState(() => _isFrontCamera = !_isFrontCamera);
      if (_isAITracking) {
        _trackerController.runJavaScript("window.switchCamera()");
      }
    } catch (e) {
      debugPrint("Camera Switch Error: $e");
    }
  }

  Future<void> _toggleAITracking() async {
    final nextState = !_isAITracking;
    setState(() => _isAITracking = nextState);

    // Sync state to partner so they know why the video froze
    FirebaseFirestore.instance.collection('calls').doc(widget.channelName).update({
      (widget.isCaller ? 'callerAITracking' : 'receiverAITracking'): nextState,
    }).catchError((_) {});

    if (nextState) {
      _localStream?.getVideoTracks().forEach((t) => t.stop());
      final mode = _isFrontCamera ? 'user' : 'environment';
      _trackerController.runJavaScript("window.startTracking('$mode')");
    } else {
      _trackerController.runJavaScript("window.stopTracking()");
      setState(() => _isRestoringCamera = true);

      bool restored = false;
      for (int attempt = 0; attempt < 5 && !restored && mounted; attempt++) {
        await Future.delayed(Duration(milliseconds: 800 + (attempt * 400)));
        try {
          final newStream = await navigator.mediaDevices.getUserMedia({
            'audio': false,
            'video': {'facingMode': _isFrontCamera ? 'user' : 'environment'},
          });
          final newVideoTrack = newStream.getVideoTracks()[0];

          // Seamlessly migrate the active microphone track into the new camera stream
          if (_localStream != null) {
            for (final audioTrack in _localStream!.getAudioTracks()) {
              await newStream.addTrack(audioTrack);
            }
          }

          if (_peerConnection != null) {
            final senders = await _peerConnection!.getSenders();
            for (final s in senders) {
              if (s.track?.kind == 'video') await s.replaceTrack(newVideoTrack);
            }
          }

          // Fully overwrite the media stream reference for the UI renderer to catch the memory change
          _localStream = newStream;

          if (mounted) {
            setState(() => _localRenderer.srcObject = null);
            await Future.delayed(const Duration(milliseconds: 50));
            setState(() => _localRenderer.srcObject = _localStream);
          }
          restored = true;
        } catch (e) {
          debugPrint("Camera restore attempt ${attempt + 1} failed: $e");
        }
      }
      if (mounted) setState(() => _isRestoringCamera = false);
    }
  }

  // ─── Cleanup ─────────────────────────────────────────────────────────────

  Future<void> _cleanupAndExit() async {
    if (_hasExited) return;
    _hasExited = true;
    
    // Immediately close the screen before doing ANY background hardware cleanup
    if (mounted) Navigator.pop(context);
    
    _disconnectTimer?.cancel();
    _signalingSub?.cancel();
    _candidatesSub?.cancel();
    _localStream?.getTracks().forEach((t) => t.stop());
    
    try {
      await _localStream?.dispose();
      await _peerConnection?.dispose();
      _localRenderer.dispose();
      _remoteRenderer.dispose();
    } catch (e) {
      debugPrint("Error during cleanup: $e");
    }
  }

  void _endCall() {
    // Fire-and-forget the status update so it doesn't block closing the UI
    FirebaseFirestore.instance.collection('calls').doc(widget.channelName).update({
      'status': 'ended',
      'endedAt': FieldValue.serverTimestamp(),
    }).catchError((_) {});

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Row(children: [
          Icon(Icons.call_end_rounded, color: Colors.white),
          SizedBox(width: 8),
          Text('Call Ended', style: TextStyle(fontWeight: FontWeight.bold)),
        ]),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ));
    }
    
    // Snap close instantly without waiting
    _cleanupAndExit();
  }

  @override
  void dispose() {
    _cleanupAndExit();
    super.dispose();
  }

  // ─── UI ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F111A),
      body: SizedBox.expand(
        child: Stack(children: [
          // Remote video (full screen)
          Positioned.fill(
            child: _remoteRenderer.srcObject != null
                ? RTCVideoView(_remoteRenderer,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                : const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(color: Color(0xFF2B8A9E)),
                      SizedBox(height: 16),
                      Text('WAITING FOR PARTNER...',
                          style: TextStyle(color: Colors.white54, letterSpacing: 1.5)),
                    ],
                  ),
          ),

          // 'Magic Wand API' Overlay or DataChannel Video Proxy over frozen remote video
          if (_remoteIsAITracking)
            Positioned.fill(
              child: _remoteAIVideoFrame != null
                  ? Image.memory(_remoteAIVideoFrame!, fit: BoxFit.cover, gaplessPlayback: true)
                  : Container(
                      color: Colors.black.withValues(alpha: 0.6),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.auto_awesome_rounded, color: Color(0xFF2B8A9E), size: 48),
                          const SizedBox(height: 16),
                          const CircularProgressIndicator(color: Color(0xFF2B8A9E), strokeWidth: 2),
                          const SizedBox(height: 16),
                          Text('Partner is scanning signs with Magic Wand...',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.8), letterSpacing: 1.5, fontSize: 12)),
                        ],
                      ),
                    ),
            ),

        // Local preview (top-right)
        Positioned(
          right: 16,
          top: 48,
          child: SizedBox(
            width: 120,
            height: 180,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                color: Colors.grey[900],
                child: _isRestoringCamera
                    ? const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Color(0xFF2B8A9E)),
                          ),
                          SizedBox(height: 6),
                          Text('Restoring...',
                              style: TextStyle(color: Colors.white54, fontSize: 9)),
                        ],
                      )
                    : (_localRenderer.srcObject == null
                        ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                        : (_isAITracking
                            ? WebViewWidget(controller: _trackerController)
                            : RTCVideoView(_localRenderer,
                                mirror: _isFrontCamera,
                                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover))),
              ),
            ),
          ),
        ),

        // Remote captions (from Firestore)
        _buildCaptions(),

        // Local prediction bubble
        if (_localPrediction.isNotEmpty && _localPrediction != '?')
          Positioned(
            top: 240,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                  color: const Color(0xFF2B8A9E),
                  borderRadius: BorderRadius.circular(8)),
              child: Text(_localPrediction,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
            ),
          ),

        // Controls
        Positioned(
          bottom: 32,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _circularButton(
                  icon: Icons.call_end_rounded,
                  color: Colors.redAccent,
                  onPressed: _endCall),
              _circularButton(
                  icon: _isAITracking
                      ? Icons.auto_awesome_rounded
                      : Icons.auto_awesome_outlined,
                  color: _isAITracking ? const Color(0xFF2B8A9E) : Colors.white24,
                  onPressed: _toggleAITracking),
              _circularButton(
                  icon: Icons.flip_camera_ios_rounded,
                  color: Colors.white12,
                  onPressed: _switchCamera),
              _circularButton(
                  icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  color: _isMuted
                      ? Colors.redAccent.withValues(alpha: 0.7)
                      : Colors.white12,
                  onPressed: () {
                    final nowMuted = !_isMuted;
                    setState(() => _isMuted = nowMuted);
                    _localStream?.getAudioTracks().forEach((t) {
                      t.enabled = !nowMuted;
                    });
                  }),
            ],
          ),
        ),
        ]),
      ),
    );
  }

  Widget _buildCaptions() {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('calls')
          .doc(widget.channelName)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || !snapshot.data!.exists) return const SizedBox();
        final data = snapshot.data!.data() as Map<String, dynamic>;
        final caption = data['lastCaption'] ?? '';
        if (caption.isEmpty || caption == '?') return const SizedBox();
        return Positioned(
          bottom: 120,
          left: 24,
          right: 24,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: const Color(0xFF2B8A9E).withValues(alpha: 0.5)),
            ),
            child: Text(caption,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.0)),
          ),
        );
      },
    );
  }

  Widget _circularButton(
      {required IconData icon,
      required Color color,
      required VoidCallback onPressed}) {
    return InkWell(
      onTap: onPressed,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Icon(icon, color: Colors.white, size: 28),
      ),
    );
  }
}
