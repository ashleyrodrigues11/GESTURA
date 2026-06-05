import 'package:flutter/material.dart';
import 'text_to_sign.dart';

class DictionaryScreen extends StatelessWidget {
  const DictionaryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    List<String> words = ['HELLO', 'THANK YOU', 'PLEASE', 'YES', 'NO', 'SORRY'];
    List<String> letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('');
    List<String> library = [...words, ...letters];

    return Container(
      color: const Color(0xFF0F111A),
      child: GridView.builder(
        padding: const EdgeInsets.all(24),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 120,
          childAspectRatio: 1.2,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
        ),
        itemCount: library.length,
        itemBuilder: (context, index) {
          final isWord = words.contains(library[index]);
          return InkWell(
            onTap: () {
               Navigator.of(context).push(MaterialPageRoute(
                 builder: (context) => Scaffold(
                   appBar: AppBar(
                     backgroundColor: const Color(0xFF0F111A),
                     title: Text(library[index].toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 16)),
                     elevation: 0,
                   ),
                   body: TextToSignScreen(initialWord: library[index], readOnly: true),
                 ),
               ));
            },
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF161A25),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withOpacity(0.03)),
              ),
              child: Stack(
                children: [
                   if (isWord)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Icon(Icons.star_rounded, size: 12, color: const Color(0xFF2B8A9E).withOpacity(0.5)),
                    ),
                  Center(
                    child: Text(
                      library[index].toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Colors.white, letterSpacing: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
