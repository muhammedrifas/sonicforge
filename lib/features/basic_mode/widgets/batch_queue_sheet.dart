import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/ffmpeg_service.dart';
import '../../../core/services/storage_service.dart';
import '../controllers/basic_mode_controller.dart';
import '../models/basic_tool_models.dart';

class BatchQueueSheet extends ConsumerStatefulWidget {
  const BatchQueueSheet({super.key});

  @override
  ConsumerState<BatchQueueSheet> createState() => _BatchQueueSheetState();
}

class _BatchQueueSheetState extends ConsumerState<BatchQueueSheet> {
  List<String> _files = const [];
  BatchOperation _operation = BatchOperation.normalizeLufs;
  bool _running = false;
  int _completedCount = 0;
  double _currentItemProgress = 0.0;

  Future<void> _pickFiles() async {
    final picked = await ref.read(storageServiceProvider).pickMultipleAudio();
    if (picked.isNotEmpty && mounted) {
      setState(() {
        _files = [..._files, ...picked];
        _completedCount = 0;
      });
    }
  }

  Future<void> _runBatch() async {
    if (_files.isEmpty || _running) return;
    setState(() {
      _running = true;
      _completedCount = 0;
      _currentItemProgress = 0.0;
    });

    final ffmpeg = ref.read(ffmpegServiceProvider);
    final controller = ref.read(basicModeControllerProvider);

    for (final path in _files) {
      if (!mounted || !_running) break;
      final info = await ffmpeg.inspectFile(path);
      final tool = switch (_operation) {
        BatchOperation.normalizeLufs => BasicAudioTool.loudness,
        BatchOperation.stripSilence => BasicAudioTool.silenceRemove,
        BatchOperation.compress128k => BasicAudioTool.targetSize,
        BatchOperation.stripMetadata => BasicAudioTool.metadata,
      };

      await controller.runTool(
        tool: tool,
        source: info,
        targetLufs: -16.0,
        silenceThresholdDb: -35.0,
        minSilenceSec: 0.6,
        targetSizeMb: 8.0,
        stripAllMetadata: true,
        onProgress: (p) {
          if (mounted) setState(() => _currentItemProgress = p);
        },
      );

      if (mounted) {
        setState(() {
          _completedCount++;
          _currentItemProgress = 0.0;
        });
      }
    }

    if (mounted) {
      setState(() => _running = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Batch finished: $_completedCount/${_files.length} files processed.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Batch Processing Queue', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          DropdownButtonFormField<BatchOperation>(
            value: _operation,
            decoration: const InputDecoration(labelText: 'Batch Action', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: BatchOperation.normalizeLufs, child: Text('EBU R128 Loudness (-16 LUFS)')),
              DropdownMenuItem(value: BatchOperation.stripSilence, child: Text('Auto-Remove Silence')),
              DropdownMenuItem(value: BatchOperation.compress128k, child: Text('Compress (~8 MB Target)')),
              DropdownMenuItem(value: BatchOperation.stripMetadata, child: Text('Strip All Metadata')),
            ],
            onChanged: _running ? null : (v) => setState(() => _operation = v!),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _running ? null : _pickFiles,
            icon: const Icon(Icons.playlist_add),
            label: Text('Add Audio Files (${_files.length} queued)'),
          ),
          if (_running) ...[
            const SizedBox(height: 12),
            Text('Processing $_completedCount of ${_files.length}...'),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: _currentItemProgress),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: (_files.isEmpty || _running) ? null : _runBatch,
            icon: const Icon(Icons.play_arrow),
            label: Text(_running ? 'Running Batch...' : 'Start Batch Queue'),
          ),
        ],
      ),
    );
  }
}