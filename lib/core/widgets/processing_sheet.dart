import 'package:flutter/material.dart';

class ProcessingProgressDialog extends StatelessWidget {
  final String title;
  final double progress;
  final VoidCallback onCancel;

  const ProcessingProgressDialog({
    super.key,
    required this.title,
    required this.progress,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final pct = (progress * 100).clamp(0, 100).round();
    return AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: progress > 0 ? progress : null),
          const SizedBox(height: 12),
          Text('$pct% complete'),
        ],
      ),
      actions: [
        TextButton(onPressed: onCancel, child: const Text('Cancel')),
      ],
    );
  }
}