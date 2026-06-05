import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/sign_to_text.dart';
import 'screens/text_to_sign.dart';
import 'screens/dictionary.dart';
import 'screens/video_call.dart';
import 'screens/auth_screen.dart';
import 'screens/contacts_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GesturaApp());
}

class GesturaApp extends StatelessWidget {
  const GesturaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gestura',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F111A),
        primaryColor: const Color(0xFF2B8A9E),
        fontFamily: 'Inter',
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF2B8A9E),
          surface: Color(0xFF161A25),
        ),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Future<void> _initApp() async {
    // 1. Splash Screen must handle ALL Initialization
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );

      final prefs = await SharedPreferences.getInstance();
      final bool isLoggedIn = prefs.getBool('isLoggedIn') ?? false;
      final String cachedName = prefs.getString('cachedName') ?? 'USER';

      if (isLoggedIn && mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (context) => MainLayout(initialName: cachedName)),
        );
      } else if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (context) => const AuthScreen()),
        );
      }
    } catch (e) {
      debugPrint("Startup Error: $e");
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (context) => const AuthScreen()),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.gesture, size: 80, color: Color(0xFF2B8A9E)),
            SizedBox(height: 24),
            CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2B8A9E)),
          ],
        ),
      ),
    );
  }
}

class MainLayout extends StatefulWidget {
  final String? initialName;
  const MainLayout({super.key, this.initialName});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> with WidgetsBindingObserver {
  String _username = '...';
  Timer? _heartbeat;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _username = widget.initialName ?? '...';
    _loadUser();
    _listenForCalls();
    _startHeartbeat();
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _updateStatus(true);
    _heartbeat = Timer.periodic(const Duration(seconds: 60), (timer) {
      _updateStatus(true);
    });
  }

  void _stopHeartbeat() {
    _heartbeat?.cancel();
    _updateStatus(false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopHeartbeat();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startHeartbeat();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _stopHeartbeat();
    }
  }

  Future<void> _updateStatus(bool online) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      try {
        await FirebaseFirestore.instance.collection('users').doc(uid).update({
          'isOnline': online,
          'lastActive': FieldValue.serverTimestamp(),
        });
      } catch (_) {} 
    }
  }

  void _listenForCalls() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    FirebaseFirestore.instance
        .collection('calls')
        .where('receiverId', isEqualTo: uid)
        .where('status', isEqualTo: 'ringing')
        .snapshots()
        .listen((snapshot) {
      if (snapshot.docs.isNotEmpty) {
        final callData = snapshot.docs.first.data();
        final docId = snapshot.docs.first.id;
        _showIncomingCallDialog(docId, callData['callerName'] ?? 'Someone');
      }
    });
  }

  void _showIncomingCallDialog(String docId, String callerName) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF161A25),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('CALL FROM $callerName', 
          style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 16)),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.video_camera_front, size: 64, color: Color(0xFF2B8A9E)),
            SizedBox(height: 16),
            Text('Incoming Video Call...', style: TextStyle(color: Colors.white54)),
          ],
        ),
        actions: [
          TextButton(
            child: const Text('DECLINE', style: TextStyle(color: Colors.redAccent)),
            onPressed: () {
              FirebaseFirestore.instance.collection('calls').doc(docId).update({'status': 'declined'});
              Navigator.pop(context);
            },
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2B8A9E)),
            child: const Text('ACCEPT', style: TextStyle(color: Colors.white)),
            onPressed: () {
              FirebaseFirestore.instance.collection('calls').doc(docId).update({'status': 'accepted'});
              Navigator.pop(context);
              Navigator.of(context).push(MaterialPageRoute(
                builder: (context) => VideoCallScreen(channelName: docId, isCaller: false),
              ));
            },
          ),
        ],
      ),
    );
  }

  Future<void> _loadUser() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      // Use 'Source.cache' for instant loading if available
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get(const GetOptions(source: Source.serverAndCache));
            
        String name = 'USER';
        if (doc.exists) {
          name = doc.data()?['username'] as String? ?? 'USER';
          // Cache the real name for next boot
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('cachedName', name);
        } else {
          // Fallback to email prefix if profile document doesn't exist yet
          name = user.email?.split('@')[0] ?? 'USER';
        }

        if (mounted) {
          setState(() {
            _username = name.toUpperCase();
          });
        }
      } catch (e) {
        debugPrint("Error loading user: $e");
      }
    }
  }

  Future<void> _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isLoggedIn', false);
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const AuthScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('GESTURA', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 4.0, fontSize: 18)),
        backgroundColor: const Color(0xFF0F111A),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: Colors.white54),
            onPressed: _logout,
          ),
          const SizedBox(width: 8),
        ],
        elevation: 0,
        centerTitle: true,
      ),
      body: Stack(
        children: [
          // Background AI Pre-loading
          Offstage(
            child: SizedBox(
              width: 1, height: 1,
              child: WebViewWidget(
                controller: WebViewController()
                  ..setJavaScriptMode(JavaScriptMode.unrestricted)
                  ..runJavaScript('window.initializeOnly = true;')
                  ..loadFlutterAsset('assets/tracker.html'),
              ),
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0F111A),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              // Premium Executive Greeting Header
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 40, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2B8A9E).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF2B8A9E).withValues(alpha: 0.2)),
                          ),
                          child: Text(
                            DateTime.now().toString().split(' ')[0], 
                            style: const TextStyle(fontSize: 10, color: Color(0xFF2B8A9E), fontWeight: FontWeight.bold, letterSpacing: 1.0)
                          ),
                        ),
                        const Spacer(),
                        const CircleAvatar(radius: 4, backgroundColor: Colors.greenAccent),
                        const SizedBox(width: 6),
                        const Text('ONLINE', style: TextStyle(fontSize: 10, color: Colors.greenAccent, fontWeight: FontWeight.bold, letterSpacing: 1.0)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        colors: [Colors.white, Color(0xFF2B8A9E)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ).createShader(bounds),
                      child: Text(
                        'HELLO, \n$_username!!!',
                        style: const TextStyle(
                          fontSize: 42,
                          height: 1.1,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [Color(0xFF2B8A9E), Color(0xFF00E5FF)]),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'GESTURA AI ACTIVE',
                          style: TextStyle(color: const Color(0xFF2B8A9E).withValues(alpha: 0.6), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.2),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 2,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                crossAxisSpacing: 20,
                mainAxisSpacing: 20,
                children: [
                  _buildCard(context, 'Translate', 'SIGN TO TEXT', Icons.back_hand_rounded, const Color(0xFF2B8A9E), const SignToTextScreen()),
                  _buildCard(context, 'Animation', 'TEXT TO SIGN', Icons.auto_awesome_mosaic_rounded, const Color(0xFFc084fc), const TextToSignScreen()),
                  _buildCard(context, 'Library', 'DICTIONARY', Icons.menu_book_rounded, const Color(0xFFf97316), const DictionaryScreen()),
                  _buildCard(context, 'Connect', 'VIDEO CALL', Icons.video_camera_front_rounded, const Color(0xFF10b981), const ContactsScreen()),
                ],
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    ],
  ),
);
  }

  Widget _buildCard(BuildContext context, String title, String subtitle, IconData icon, Color accColor, Widget screen) {
    return InkWell(
      onTap: () {
        Navigator.of(context).push(MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: AppBar(
              backgroundColor: const Color(0xFF0F111A),
              title: Text(title.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 16)),
              elevation: 0,
            ),
            body: screen,
          ),
        ));
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF161A25),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withOpacity(0.03)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 15,
              offset: const Offset(0, 8),
            )
          ]
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 24, color: accColor),
            ),
            const Spacer(),
            Text(
              subtitle, 
              style: TextStyle(
                fontSize: 10, 
                fontWeight: FontWeight.bold, 
                letterSpacing: 1.0, 
                color: accColor.withValues(alpha: 0.8)
              )
            ),
            const SizedBox(height: 4),
            Text(
              title, 
              style: const TextStyle(
                fontWeight: FontWeight.w900, 
                fontSize: 16, 
                color: Colors.white,
                letterSpacing: -0.5,
              )
            ),
          ],
        ),
      ),
    );
  }
}
