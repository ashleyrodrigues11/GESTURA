import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'video_call.dart';

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _searchController = TextEditingController();
  String _currentUid = '';
  String _currentUsername = 'USER';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    _loadCurrentUsername();
  }

  Future<void> _loadCurrentUsername() async {
    final doc = await FirebaseFirestore.instance.collection('users').doc(_currentUid).get();
    if (doc.exists) {
      setState(() => _currentUsername = doc.data()?['username'] ?? 'USER');
    }
  }

  Future<void> _startCall(String targetUid, String targetName) async {
    // Create signaling document in 'calls'
    final callRef = await FirebaseFirestore.instance.collection('calls').add({
      'callerId': _currentUid,
      'callerName': _currentUsername,
      'receiverId': targetUid,
      'receiverName': targetName,
      'status': 'ringing',
      'createdAt': FieldValue.serverTimestamp(),
    });

    if (mounted) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (context) => VideoCallScreen(channelName: callRef.id, isCaller: true),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('FIND CONTACTS', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2.0, fontSize: 16)),
        backgroundColor: const Color(0xFF0F111A),
        elevation: 0,
      ),
      body: Container(
        color: const Color(0xFF0F111A),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(24.0),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF161A25),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
                ),
                child: TextField(
                  controller: _searchController,
                  style: const TextStyle(color: Colors.white),
                  onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, color: Color(0xFF2B8A9E)),
                    hintText: 'Search by username...',
                    hintStyle: TextStyle(color: Colors.white24),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  ),
                ),
              ),
            ),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance.collection('users').snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text('Error connecting to database.', style: TextStyle(color: Colors.redAccent.withValues(alpha: 0.7))));
                  }
                  if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

                  final users = snapshot.data!.docs.where((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    String name = (data['username'] as String? ?? '').trim();
                    
                    // Filter logic: Not me AND matches search exactly (case-insensitive)
                    return doc.id != _currentUid && name.toLowerCase().contains(_searchQuery);
                  }).toList();

                  if (_searchQuery.isEmpty) {
                    return const Center(child: Text('Type a username to start searching', style: TextStyle(color: Colors.white30)));
                  }

                  if (users.isEmpty) {
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.person_search_rounded, size: 64, color: Colors.white10),
                        const SizedBox(height: 16),
                        Text('No users found with that username.', style: const TextStyle(color: Colors.white30)),
                        const SizedBox(height: 8),
                        Text('Checked ${snapshot.data!.docs.length} total users', style: const TextStyle(color: Colors.white10, fontSize: 10)),
                      ],
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: users.length,
                    itemBuilder: (context, index) {
                      final data = users[index].data() as Map<String, dynamic>;
                      final name = data['username'] ?? 'Anonymous';
                      
                      // Smart Online Check: Boolean must be true AND lastActive must be recent (3 mins)
                      bool isOnline = data['isOnline'] ?? false;
                      final lastActive = data['lastActive'] as Timestamp?;
                      if (isOnline && lastActive != null) {
                        final now = DateTime.now();
                        final diff = now.difference(lastActive.toDate());
                        if (diff.inMinutes > 3) {
                          isOnline = false;
                        }
                      }

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF161A25),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white.withOpacity(0.02)),
                        ),
                        child: Row(
                          children: [
                            Stack(
                              children: [
                                CircleAvatar(
                                  radius: 24,
                                  backgroundColor: const Color(0xFF2B8A9E).withValues(alpha: 0.1),
                                  child: Text(name[0].toUpperCase(), style: const TextStyle(color: Color(0xFF2B8A9E), fontWeight: FontWeight.bold)),
                                ),
                                if (isOnline)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 12,
                                      height: 12,
                                      decoration: BoxDecoration(
                                        color: Colors.greenAccent,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: const Color(0xFF161A25), width: 2),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white)),
                                  Text(isOnline ? 'Active Now' : 'Offline', style: TextStyle(fontSize: 12, color: isOnline ? Colors.greenAccent.withValues(alpha: 0.7) : Colors.white24)),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.video_call_rounded, color: Color(0xFF2B8A9E)),
                              onPressed: () => _startCall(users[index].id, name),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
