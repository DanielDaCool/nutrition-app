// Training tab: placeholder until the plan lands.
import 'package:flutter/material.dart';

/// Training tab. Only a placeholder for now.
class TrainingScreen extends StatelessWidget {
  const TrainingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Training')),
      body: const Center(child: Text('Training plan coming soon')),
    );
  }
}
