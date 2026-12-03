import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
//import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import '../../../core/services/ffmpeg_service.dart';
import '../../../core/services/soloud_engine_service.dart';
import '../../../core/services/storage_service.dart';
import '../models/work_item.dart';
import '../services/works_repository.dart';

enum _WorkFilter { all, saved, recorded }

class MyWorksScreen extends ConsumerStatefulWidget {
  final ValueChanged<String> onOpenInBasicMode;

  const MyWorksScreen({super.key, required this.onOpenInBasicMode});

  @override
  ConsumerState<MyWorksScreen> createState() => _MyWorksScreenState();
}

class _MyWorksScreenState extends ConsumerState<MyWorksScreen> {
  _WorkFilter _filter = _WorkFilter.all;
  String _searchQuery = '';

  String? _playingId;
  AudioSource? _source;
  SoundHandle? _handle;
  double _playProgress = 0.0;
  Timer? _progressTimer;

  @override
  void dispose() {
    _progressTimer?.cancel();
    unawaited(_stopPlayback());
    super.dispose();
  }

  Future<void> _stopPlayback() async {
    _progressTimer?.cancel();
    _progressTimer = null;
    final engine = ref.read(soloudEngineProvider);
    await engine.stopAndDispose(_handle, _source);
    _handle = null;
    _source = null;
    _playingId = null;
    _playProgress = 0.0;
  }

  Future<AudioSource> _loadPlayable(WorkItem item) async {
    final engine = ref.read(soloudEngineProvider);
    await engine.ensureInitialized();
    try {
      return await engine.loadAudioFile(item.filePath);
    } on SoLoudFileLoadFailedException {
      final storage = ref.read(storageServiceProvider);
      final ffmpeg = ref.read(ffmpegServiceProvider);
      final fallback = await storage.buildPreviewPath(item.filePath, 'works_fb', 'wav');
      await ffmpeg.runCommand(
        command: '-y -i "${item.filePath}" -vn -ac 2 -ar 48000 -c:a pcm_s16le "$fallback"',
        totalDuration: Duration(milliseconds: item.durationMs),
      );
      return engine.loadAudioFile(fallback);
    }
  }

  Future<void> _togglePlay(WorkItem item) async {
    if (_playingId == item.id &&
        _handle != null &&
        SoLoud.instance.getIsValidVoiceHandle(_handle!)) {
      await _stopPlayback();
      if (mounted) setState(() {});
      return;
    }

    await _stopPlayback();
    final file = File(item.filePath);
    if (!await file.exists() || await file.length() == 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('File not found on storage.')),
        );
      }
      return;
    }

    try {
      final src = await _loadPlayable(item);
      final handle = await SoLoud.instance.play(src);
      _source = src;
      _handle = handle;
      _playingId = item.id;
      _playProgress = 0.0;

      final totalMs = item.durationMs <= 0 ? 1 : item.durationMs;
      _progressTimer = Timer.periodic(const Duration(milliseconds: 60), (_) async {
        if (!mounted) return;
        final h = _handle;
        if (h == null || !SoLoud.instance.getIsValidVoiceHandle(h)) {
          await _stopPlayback();
          if (mounted) setState(() {});
          return;
        }
        final pos = SoLoud.instance.getPosition(h).inMilliseconds;
        setState(() {
          _playProgress = (pos / totalMs).clamp(0.0, 1.0);
        });
      });

      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Playback failed: $e')),
        );
      }
    }
  }

  Future<void> _exportViaOsSheet(WorkItem item) async {
    final file = File(item.filePath);
    if (!await file.exists()) return;
    final cleanName = '${item.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.${item.format}';
    final saved = await ref.read(storageServiceProvider).saveFileWithSaf(
          sourceFile: file,
          fileNameWithExt: cleanName,
        );
    if (saved != null && saved.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Exported: $cleanName')),
      );
    }
  }

  Future<void> _confirmDelete(WorkItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Audio?'),
        content: Text('Delete "${item.title}.${item.format}" from storage?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    if (_playingId == item.id) {
      await _stopPlayback();
    }
    await ref.read(worksListProvider.notifier).removeWork(item.id);
  }

  String _fmtDuration(int ms) {
    final d = Duration(milliseconds: ms);
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _fmtSize(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final allItems = ref.watch(worksListProvider);
    final filtered = allItems.where((item) {
      if (_filter == _WorkFilter.saved && item.category != WorkCategory.saved) return false;
      if (_filter == _WorkFilter.recorded && item.category != WorkCategory.recorded) return false;
      if (_searchQuery.isNotEmpty &&
          !item.title.toLowerCase().contains(_searchQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('SonicForge • My Works'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.read(worksListProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search recordings or saved works...',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('All (${allItems.length})'),
                      selected: _filter == _WorkFilter.all,
                      onSelected: (_) => setState(() => _filter = _WorkFilter.all),
                    ),
                    ChoiceChip(
                      label: const Text('Saved Outputs'),
                      selected: _filter == _WorkFilter.saved,
                      onSelected: (_) => setState(() => _filter = _WorkFilter.saved),
                    ),
                    ChoiceChip(
                      label: const Text('Recorded'),
                      selected: _filter == _WorkFilter.recorded,
                      onSelected: (_) => setState(() => _filter = _WorkFilter.recorded),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'No works yet. Record live or save an edited audio first.',
                      style: Theme.of(context).textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final item = filtered[idx];
                      final isPlaying = _playingId == item.id;
                      final badge = item.category == WorkCategory.recorded ? 'REC' : 'SAVED';

                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  IconButton.filledTonal(
                                    onPressed: () => _togglePlay(item),
                                    icon: Icon(isPlaying ? Icons.stop : Icons.play_arrow),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${item.title}.${item.format}',
                                          style: const TextStyle(fontWeight: FontWeight.w600),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '$badge • ${_fmtDuration(item.durationMs)} • ${_fmtSize(item.sizeBytes)}',
                                          style: Theme.of(context).textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Share',
                                    onPressed: () => Share.shareXFiles([XFile(item.filePath)]),
                                    icon: const Icon(Icons.share),
                                  ),
                                  PopupMenuButton<String>(
                                    onSelected: (action) async {
                                      if (action == 'edit') {
                                        await _stopPlayback();
                                        widget.onOpenInBasicMode(item.filePath);
                                      } else if (action == 'export') {
                                        await _exportViaOsSheet(item);
                                      } else if (action == 'delete') {
                                        await _confirmDelete(item);
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'edit',
                                        child: ListTile(
                                          leading: Icon(Icons.tune),
                                          title: Text('Load in Basic Mode'),
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'export',
                                        child: ListTile(
                                          leading: Icon(Icons.save_alt),
                                          title: Text('Save Copy (OS Sheet)'),
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: ListTile(
                                          leading: Icon(Icons.delete_outline),
                                          title: Text('Delete'),
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              if (isPlaying) ...[
                                const SizedBox(height: 8),
                                LinearProgressIndicator(value: _playProgress),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}