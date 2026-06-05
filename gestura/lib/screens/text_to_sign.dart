import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:path_provider/path_provider.dart';
import '../widgets/animation_painter.dart';

class TextToSignScreen extends StatefulWidget {
  final String? initialWord;
  final bool readOnly;
  const TextToSignScreen({super.key, this.initialWord, this.readOnly = false});

  @override
  State<TextToSignScreen> createState() => _TextToSignScreenState();
}

class _TextToSignScreenState extends State<TextToSignScreen> with SingleTickerProviderStateMixin {
  List<dynamic> _frames = [];
  late AnimationController _animationController;
  Timer? _playbackTimer; // Still useful for non-interpolated loops if needed, but we'll use controller
  bool _isPlaying = false;
  double _speedMultiplier = 1.0;
  final TextEditingController _textController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(vsync: this);
    _animationController.addListener(() => setState(() {}));
    _animationController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() => _isPlaying = false);
      }
    });

    if (widget.initialWord != null) {
      _textController.text = widget.initialWord!;
      _loadJsonForWord(widget.initialWord!);
    }
  }

  /// Reads a large Flutter asset by writing it to temp storage first.
  /// Bypasses the ~2MB rootBundle limit Android enforces for in-memory reads.
  Future<String> _readLargeAsset(String assetPath) async {
    final byteData = await rootBundle.load(assetPath);
    final tempDir = await getTemporaryDirectory();
    final fileName = assetPath.replaceAll('/', '_');
    final file = File('${tempDir.path}/$fileName');
    await file.writeAsBytes(
      byteData.buffer.asUint8List(byteData.offsetInBytes, byteData.lengthInBytes),
    );
    return file.readAsString();
  }

  Future<void> _loadJsonForWord(String input) async {
    if (input.isEmpty) return;
    if (mounted) setState(() { _frames = []; _isPlaying = false; });

    List<dynamic> finalCombinedFrames = [];
    final tokens = input.toUpperCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

    for (int wordIdx = 0; wordIdx < tokens.length; wordIdx++) {
      final token = tokens[wordIdx].toLowerCase();
      
      try {
        // 1. Try Word-level animation
        final content = await _readLargeAsset('assets/animations/$token.json');
        final data = json.decode(content);
        List<dynamic> frames = data['data'] ?? [];
        if (frames.isNotEmpty) {
          // Trim to the first repetition (user records 3 reps per file)
          final trimmedCount = (frames.length / 3).round();
          finalCombinedFrames.addAll(frames.take(trimmedCount));
        }
      } catch (e) {
        // 2. Fallback: Letter-level spelling
        final cleanToken = token.replaceAll(RegExp(r'[^a-z]'), '');
        for (int i = 0; i < cleanToken.length; i++) {
          try {
            final lContent = await _readLargeAsset('assets/animations/${cleanToken[i]}.json');
            final lData = json.decode(lContent);
            List<dynamic> lFrames = lData['data'] ?? [];
            if (lFrames.isNotEmpty) {
              // Trim to the first repetition
              final trimmedCount = (lFrames.length / 3).round();
              finalCombinedFrames.addAll(lFrames.take(trimmedCount));
            }
          } catch (le) {
            debugPrint('Letter "${cleanToken[i]}" not found');
          }
        }
      }

      // 3. Add 3-frame gap between words (empty frames)
      if (wordIdx < tokens.length - 1) {
        for (int i = 0; i < 3; i++) {
          finalCombinedFrames.add(<String, dynamic>{}); 
        }
      }
    }

    if (finalCombinedFrames.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("No animations found for '$input'"), backgroundColor: Colors.red[900]),
        );
      }
      return;
    }

    if (mounted) {
      setState(() {
        _frames = finalCombinedFrames;
      });
      _playAnimation();
    }
  }

  void _playAnimation() {
    if (_frames.isEmpty) return;
    
    // Set duration based on frame count and speed
    // Standard recording is slowed down to ~22fps (45ms per frame) for better readability
    final totalMs = (_frames.length * (45 / _speedMultiplier)).round();
    _animationController.duration = Duration(milliseconds: totalMs);
    _animationController.forward(from: 0);
    setState(() => _isPlaying = true);
  }

  void _togglePlayPause() {
    if (_isPlaying) {
      _animationController.stop();
      setState(() => _isPlaying = false);
    } else {
      if (_animationController.status == AnimationStatus.completed) {
        _animationController.forward(from: 0);
      } else {
        _animationController.forward();
      }
      final totalMs = (_frames.length * (45 / _speedMultiplier)).round();
      _animationController.duration = Duration(milliseconds: totalMs);
      setState(() => _isPlaying = true);
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    _playbackTimer?.cancel();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    bool isPortrait = MediaQuery.of(context).size.width < 768;

    Map<String, dynamic> currentFrameData = {};
    Map<String, dynamic>? nextFrameData;
    double progress = 0.0;

    if (_frames.isNotEmpty) {
      double exactFrame = _animationController.value * (_frames.length - 1);
      int currentIdx = exactFrame.floor();
      int nextIdx = (currentIdx + 1 < _frames.length) ? currentIdx + 1 : currentIdx;
      
      progress = exactFrame - currentIdx;
      currentFrameData = _frames[currentIdx];
      nextFrameData = _frames[nextIdx];
    }

    Widget animationStage = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF0F111A), // Dark space
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF252936)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _frames.isEmpty 
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.movie_filter_outlined, size: 48, color: Colors.white.withOpacity(0.05)),
                        const SizedBox(height: 16),
                        const Text(
                          'READY FOR ANIMATION',
                          style: TextStyle(color: Colors.white10, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 2.0),
                        ),
                      ],
                    ),
                  )
                : SizedBox.expand(
                    child: CustomPaint(
                      painter: AnimationPainter(
                        frameData: currentFrameData,
                        nextFrameData: nextFrameData,
                        progress: progress,
                      ),
                    ),
                  ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        // Timeline Controls
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF161A25),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              // Speed selector
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    for (final spd in [0.5, 1.0, 2.0])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('${spd}x', style: const TextStyle(fontSize: 12)),
                          selected: _speedMultiplier == spd,
                          selectedColor: const Color(0xFF2B8A9E),
                          backgroundColor: const Color(0xFF0F111A),
                          labelStyle: TextStyle(
                            color: _speedMultiplier == spd ? Colors.white : Colors.white54,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (_) {
                            setState(() {
                              _speedMultiplier = spd;
                              if (_isPlaying) {
                                final totalMs = (_frames.length * (45 / _speedMultiplier)).round();
                                final currentProgress = _animationController.value;
                                _animationController.duration = Duration(milliseconds: totalMs);
                                _animationController.forward(from: currentProgress);
                              }
                            });
                          },
                        ),
                      ),
                  ],
                ),
              ),
              SliderTheme(
                data: SliderThemeData(
                  activeTrackColor: const Color(0xFFD4E157),
                  inactiveTrackColor: Colors.grey[800],
                  thumbColor: const Color(0xFFD4E157),
                  trackHeight: 4.0,
                ),
                child: Slider(
                  value: _animationController.value,
                  min: 0,
                  max: 1.0,
                  onChanged: (val) {
                    setState(() {
                      _animationController.value = val;
                      _animationController.stop();
                      _isPlaying = false;
                    });
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.first_page, color: Colors.white70),
                        onPressed: () {
                          setState(() { _animationController.value = 0; });
                        },
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F111A),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow),
                        label: Text(_isPlaying ? 'Pause' : 'Play'),
                        onPressed: _togglePlayPause,
                      ),
                      IconButton(
                        icon: const Icon(Icons.last_page, color: Colors.white70),
                        onPressed: () {
                          if (_frames.isNotEmpty) {
                            setState(() { _animationController.value = 1.0; });
                          }
                        },
                      ),
                    ],
                  ),
                  Text(
                    "${(_animationController.value * _frames.length).toInt()} / ${_frames.length}",
                    style: const TextStyle(color: Colors.grey, fontFamily: 'monospace'),
                  )
                ],
              )
            ],
          ),
        ),
      ],
    );

    Widget inputStage = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Text to Sign Input
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF161A25),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _textController,
                decoration: InputDecoration(
                  hintText: 'e.g. Hello',
                  hintStyle: const TextStyle(color: Colors.white30),
                  filled: true,
                  fillColor: const Color(0xFF0F111A),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2B8A9E),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Play Sign', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  onPressed: () {
                    if (_textController.text.isNotEmpty) {
                      _loadJsonForWord(_textController.text);
                    }
                  },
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
                    SizedBox(height: 450, child: animationStage),
                    if (!widget.readOnly) ...[
                      const SizedBox(height: 24),
                      inputStage,
                    ] else ...[
                      const SizedBox(height: 24),
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: const Color(0xFF161A25),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF2B8A9E).withOpacity(0.3)),
                        ),
                        child: Column(
                          children: [
                            const Text('SIGN LABEL', style: TextStyle(color: Colors.white38, fontSize: 10, letterSpacing: 1.5)),
                            const SizedBox(height: 4),
                            Text(
                              widget.initialWord ?? '',
                              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Color(0xFF2B8A9E)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: animationStage),
                  const SizedBox(width: 24),
                  Expanded(
                    flex: 1, 
                    child: widget.readOnly 
                      ? Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: const Color(0xFF161A25),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('SIGN LABEL', style: TextStyle(color: Colors.white38, fontSize: 10, letterSpacing: 1.5)),
                              const SizedBox(height: 4),
                              Text(
                                widget.initialWord ?? '',
                                style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Color(0xFF2B8A9E)),
                              ),
                            ],
                          ),
                        )
                      : SingleChildScrollView(child: inputStage)
                  ),
                ],
              ),
      ),
    );
  }
}
