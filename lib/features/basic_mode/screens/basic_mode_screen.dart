import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/models/audio_file_info.dart';
import '../../../core/services/ffmpeg_service.dart';
import '../../../core/services/soloud_engine_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/widgets/processing_sheet.dart';
import '../../../core/widgets/waveform_view.dart';
import '../controllers/basic_mode_controller.dart';
import '../models/basic_tool_models.dart';
import '../widgets/batch_queue_sheet.dart';

class BasicModeScreen extends ConsumerStatefulWidget {
  const BasicModeScreen({super.key});

  @override
  ConsumerState<BasicModeScreen> createState() => _BasicModeScreenState();
}

class _BasicModeScreenState extends ConsumerState<BasicModeScreen> {
  static const List<String> _formats = ['mp3', 'm4a', 'wav', 'flac', 'ogg'];

  AudioFileInfo? _originalInfo;
  AudioFileInfo? _workingInfo;
  AudioFileInfo? _previewInfo;
  String? _previewPath;
  int _chainSteps = 0;

  BasicAudioTool _selectedTool = BasicAudioTool.trimLossless;
  String _outputExt = 'm4a';

  // Tool parameters
  double _startFrac = 0.0;
  double _endFrac = 1.0;
  double _tempo = 1.0;
  double _pitch = 0.0;
  bool _slowedReverb = false;
  double _targetLufs = -16.0;
  double _gainDb = 0.0;
  double _silenceDb = -35.0;
  double _minSilenceSec = 0.6;
  ChannelRepairMode _channelMode = ChannelRepairMode.duplicateLeft;
  double _targetMb = 16.0;
  double _noiseFloorDb = -25.0;
  bool _stripMeta = true;
  String _titleTag = '';
  String _artistTag = '';

  // Playback & playhead state
  AudioSource? _playingSource;
  SoundHandle? _playingHandle;
  String? _playingTargetPath;
  bool _isPaused = false;
  double _playheadFrac = 0.0;
  Duration _playRangeStart = Duration.zero;
  Duration _playRangeEnd = Duration.zero;
  Timer? _playTimer;

  // Live microphone recording state
  final AudioRecorder _recorder = AudioRecorder();
  bool _isRecording = false;
  String? _recordingTempPath;

  static final List<BasicAudioTool> _basicTools = BasicAudioTool.values
      .where((t) => t != BasicAudioTool.extractVideo)
      .toList();

  @override
  void dispose() {
    _playTimer?.cancel();
    if (_isRecording) {
      unawaited(_recorder.stop());
    }
    unawaited(_recorder.dispose());
    unawaited(_stopPlayback());
    super.dispose();
  }

  void _startPlayheadTimer(Duration totalDuration) {
    _playTimer?.cancel();
    final totalMs = totalDuration.inMilliseconds <= 0 ? 1 : totalDuration.inMilliseconds;
    _playTimer = Timer.periodic(const Duration(milliseconds: 50), (_) async {
      if (!mounted) return;
      final handle = _playingHandle;
      if (handle == null || !SoLoud.instance.getIsValidVoiceHandle(handle)) {
        await _stopPlayback();
        if (mounted) setState(() {});
        return;
      }
      if (_isPaused) return;

      final pos = SoLoud.instance.getPosition(handle);
      if (_playRangeEnd > Duration.zero && pos >= _playRangeEnd) {
        await _stopPlayback();
        if (mounted) setState(() {});
        return;
      }

      setState(() {
        _playheadFrac = (pos.inMilliseconds / totalMs).clamp(0.0, 1.0);
      });
    });
  }

  Future<void> _stopPlayback() async {
    _playTimer?.cancel();
    _playTimer = null;
    final engine = ref.read(soloudEngineProvider);
    await engine.stopAndDispose(_playingHandle, _playingSource);
    _playingHandle = null;
    _playingSource = null;
    _playingTargetPath = null;
    _isPaused = false;
    _playheadFrac = 0.0;
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<AudioSource?> _loadPlayableSource(String filePath, Duration duration) async {
    final engine = ref.read(soloudEngineProvider);
    await engine.ensureInitialized();

    try {
      return await engine.loadAudioFile(filePath);
    } on SoLoudFileLoadFailedException {
      final storage = ref.read(storageServiceProvider);
      final ffmpeg = ref.read(ffmpegServiceProvider);
      final fallbackWav = await storage.buildPreviewPath(filePath, 'soloud_fallback', 'wav');
      final ok = await ffmpeg.runCommand(
        command: '-y -i "$filePath" -vn -ac 2 -ar 48000 -c:a pcm_s16le "$fallbackWav"',
        totalDuration: duration,
      );
      if (!ok || !await File(fallbackWav).exists() || await File(fallbackWav).length() == 0) {
        rethrow;
      }
      return engine.loadAudioFile(fallbackWav);
    }
  }

  Future<void> _togglePlay(
    String filePath, {
    required Duration totalDuration,
    Duration? rangeStart,
    Duration? rangeEnd,
  }) async {
    final file = File(filePath);
    if (!await file.exists() || await file.length() == 0) {
      _showMsg('Cannot play file: missing or empty audio file.');
      return;
    }

    if (_playingTargetPath == filePath &&
        _playingHandle != null &&
        SoLoud.instance.getIsValidVoiceHandle(_playingHandle!)) {
      final nextPaused = !_isPaused;
      SoLoud.instance.setPause(_playingHandle!, nextPaused);
      if (mounted) setState(() => _isPaused = nextPaused);
      return;
    }

    await _stopPlayback();
    try {
      final src = await _loadPlayableSource(filePath, totalDuration);
      if (src == null) return;

      final start = rangeStart ?? Duration.zero;
      final end = rangeEnd ?? totalDuration;
      final handle = await SoLoud.instance.play(src);
      if (start > Duration.zero) {
        SoLoud.instance.seek(handle, start);
      }

      _playRangeStart = start;
      _playRangeEnd = end;
      _playingSource = src;
      _playingHandle = handle;
      _playingTargetPath = filePath;
      _isPaused = false;
      _playheadFrac = totalDuration.inMilliseconds > 0
          ? (start.inMilliseconds / totalDuration.inMilliseconds).clamp(0.0, 1.0)
          : 0.0;

      _startPlayheadTimer(totalDuration);
      if (mounted) setState(() {});
    } catch (e) {
      _showMsg('Playback failed: $e');
    }
  }

  void _onRangeChanged(RangeValues r, AudioFileInfo working) {
    final newStart = Duration(milliseconds: (working.duration.inMilliseconds * r.start).round());
    final newEnd = Duration(milliseconds: (working.duration.inMilliseconds * r.end).round());

    setState(() {
      _startFrac = r.start;
      _endFrac = r.end;
      _playRangeStart = newStart;
      _playRangeEnd = newEnd;
    });

    if (_playingTargetPath == working.path &&
        _playingHandle != null &&
        SoLoud.instance.getIsValidVoiceHandle(_playingHandle!)) {
      SoLoud.instance.seek(_playingHandle!, newStart);
      if (_isPaused) {
        SoLoud.instance.setPause(_playingHandle!, false);
        _isPaused = false;
      }
      if (working.duration.inMilliseconds > 0) {
        setState(() {
          _playheadFrac = (newStart.inMilliseconds / working.duration.inMilliseconds).clamp(0.0, 1.0);
        });
      }
    }
  }

  String _normalizeExt(String rawExt) {
    final clean = rawExt.replaceFirst('.', '').toLowerCase();
    return _formats.contains(clean) ? clean : 'mp3';
  }

  Future<void> _runWithProgress(
    String title,
    Duration totalDuration,
    Future<void> Function(void Function(double) reportProgress) task,
  ) async {
    double progress = 0.0;
    late StateSetter setModal;

    if (!mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setStateDialog) {
          setModal = setStateDialog;
          return ProcessingProgressDialog(
            title: title,
            progress: progress,
            onCancel: () async {
              await ref.read(ffmpegServiceProvider).cancelCurrent();
              if (ctx.mounted) Navigator.pop(ctx);
            },
          );
        },
      ),
    );

    try {
      await task((p) {
        progress = p;
        if (mounted) {
          try {
            setModal(() {});
          } catch (_) {}
        }
      });
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  }

  void _setLoadedAudio(AudioFileInfo info, String ext) {
    if (!mounted) return;
    setState(() {
      _originalInfo = info;
      _workingInfo = info;
      _previewInfo = null;
      _previewPath = null;
      _chainSteps = 0;
      _startFrac = 0.0;
      _endFrac = 1.0;
      _outputExt = ext;
    });
  }

  Future<void> _pickAudioFile() async {
    if (_isRecording) {
      _showMsg('Stop live recording first.');
      return;
    }
    final path = await ref.read(storageServiceProvider).pickSingleMedia(allowVideo: false);
    if (path == null) return;
    await _stopPlayback();

    final info = await ref.read(ffmpegServiceProvider).inspectFile(path);
    _setLoadedAudio(info, _normalizeExt(p.extension(path)));
  }

  Future<void> _pickAudioFromVideo() async {
    if (_isRecording) {
      _showMsg('Stop live recording first.');
      return;
    }
    final videoPath = await ref.read(storageServiceProvider).pickSingleMedia(allowVideo: true);
    if (videoPath == null) return;

    await _stopPlayback();
    final ffmpeg = ref.read(ffmpegServiceProvider);
    final storage = ref.read(storageServiceProvider);
    final meta = await ffmpeg.inspectFile(videoPath);
    final duration = meta.duration > Duration.zero ? meta.duration : const Duration(seconds: 60);

    const defaultVideoAudioExt = 'mp3';
    final extractedPath = await storage.buildPreviewPath(videoPath, 'from_video', defaultVideoAudioExt);

    bool ok = false;
    await _runWithProgress('Extracting Audio from Video', duration, (report) async {
      ok = await ffmpeg.runCommand(
        command: '-y -i "$videoPath" -vn -c:a libmp3lame -b:a 192k "$extractedPath"',
        totalDuration: duration,
        onProgress: report,
      );
    });

    final outFile = File(extractedPath);
    if (!ok || !await outFile.exists() || await outFile.length() == 0) {
      if (await outFile.exists()) await outFile.delete();
      _showMsg('Could not extract audio from the selected video.');
      return;
    }

    final audioInfo = await ffmpeg.inspectFile(extractedPath);
    _setLoadedAudio(audioInfo, defaultVideoAudioExt);
  }

  Future<void> _toggleLiveRecord() async {
    if (_isRecording) {
      final stoppedPath = await _recorder.stop();
      if (mounted) setState(() => _isRecording = false);

      final finalPath = stoppedPath ?? _recordingTempPath;
      if (finalPath == null || !await File(finalPath).exists() || await File(finalPath).length() == 0) {
        _showMsg('Live recording produced no audio.');
        return;
      }

      await _stopPlayback();
      final info = await ref.read(ffmpegServiceProvider).inspectFile(finalPath);
      _setLoadedAudio(info, 'm4a');
      return;
    }

    final hasPerm = await _recorder.hasPermission();
    if (!hasPerm) {
      _showMsg('Microphone permission is required for live recording.');
      return;
    }

    await _stopPlayback();
    final outPath = await ref.read(storageServiceProvider).buildPreviewPath('live_mic', 'rec', 'm4a');
    _recordingTempPath = outPath;

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 192000,
        sampleRate: 44100,
        numChannels: 2,
      ),
      path: outPath,
    );

    if (mounted) setState(() => _isRecording = true);
  }

  Future<void> _resetToOriginal() async {
    if (_originalInfo == null) return;
    await _stopPlayback();
    setState(() {
      _workingInfo = _originalInfo;
      _previewInfo = null;
      _previewPath = null;
      _chainSteps = 0;
      _startFrac = 0.0;
      _endFrac = 1.0;
      _outputExt = _normalizeExt(p.extension(_originalInfo!.path));
    });
  }

  Future<void> _usePreviewAsNewInput() async {
    if (_previewInfo == null || _previewPath == null) return;
    await _stopPlayback();
    final nextExt = _normalizeExt(p.extension(_previewPath!));
    setState(() {
      _workingInfo = _previewInfo;
      _previewInfo = null;
      _previewPath = null;
      _chainSteps += 1;
      _startFrac = 0.0;
      _endFrac = 1.0;
      _outputExt = nextExt;
    });
    _showMsg('Processed audio set as new working input.');
  }

  Future<void> _processCurrentTool() async {
    final active = _workingInfo;
    if (active == null) return;

    await _stopPlayback();
    final controller = ref.read(basicModeControllerProvider);
    final storage = ref.read(storageServiceProvider);
    final ffmpeg = ref.read(ffmpegServiceProvider);

    final rawWorkingExt = p.extension(active.path).replaceFirst('.', '').toLowerCase();
    final ext = _selectedTool == BasicAudioTool.trimLossless
        ? (rawWorkingExt.isEmpty ? _outputExt : rawWorkingExt)
        : _outputExt;
    final tempOut = await storage.buildPreviewPath(active.path, _selectedTool.name, ext);

    final startDur = Duration(milliseconds: (active.duration.inMilliseconds * _startFrac).round());
    final endDur = Duration(milliseconds: (active.duration.inMilliseconds * _endFrac).round());

    String? producedPath;
    await _runWithProgress('Processing ${_selectedTool.label}', active.duration, (report) async {
      final res = await controller.runTool(
        tool: _selectedTool,
        source: active,
        rangeStart: startDur,
        rangeEnd: endDur,
        tempo: _tempo,
        pitchSemitones: _pitch,
        slowedReverbPreset: _slowedReverb,
        targetLufs: _targetLufs,
        gainDb: _gainDb,
        silenceThresholdDb: _silenceDb,
        minSilenceSec: _minSilenceSec,
        channelMode: _channelMode,
        targetSizeMb: _targetMb,
        noiseFloorDb: _noiseFloorDb,
        stripAllMetadata: _stripMeta,
        titleTag: _titleTag,
        artistTag: _artistTag,
        outputExt: ext,
        onProgress: report,
      );
      if (res != null && await File(res).exists() && await File(res).length() > 0) {
        await File(res).copy(tempOut);
        if (await File(tempOut).exists() && await File(tempOut).length() > 0) {
          producedPath = tempOut;
        }
      }
    });

    if (producedPath == null) {
      _showMsg('${_selectedTool.label} failed or produced empty output.');
      return;
    }

    final previewInfo = await ffmpeg.inspectFile(producedPath!);
    if (mounted) {
      setState(() {
        _previewPath = producedPath;
        _previewInfo = previewInfo;
      });
    }
  }

  Future<void> _openSaveDialog() async {
    final targetInfo = _previewInfo ?? _workingInfo;
    if (targetInfo == null) return;

    final storage = ref.read(storageServiceProvider);
    final defaultDir = await storage.getDefaultExportDir();
    String currentFolder = await storage.getActiveSaveDir();
    bool useSafPicker = (await storage.getCustomSaveDir()) != null;

    final rawExt = p.extension(targetInfo.path).replaceFirst('.', '').toLowerCase();
    final currentExt = rawExt.isEmpty ? _outputExt : rawExt;
    final defaultBase = '${p.basenameWithoutExtension(_originalInfo?.name ?? targetInfo.name)}_edited';

    final nameCtrl = TextEditingController(text: defaultBase);
    final folderLabelCtrl = TextEditingController(text: currentFolder);

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Save Audio Output'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: 'File Name',
                  suffixText: '.$currentExt',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: folderLabelCtrl,
                readOnly: true,
                decoration: const InputDecoration(
                  labelText: 'Current Target Folder',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await storage.pickSaveDirectory();
                      if (picked != null && picked.isNotEmpty) {
                        currentFolder = picked;
                        folderLabelCtrl.text = picked;
                        useSafPicker = true;
                        await storage.setCustomSaveDir(picked);
                        setDialogState(() {});
                      }
                    },
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Choose Folder'),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await storage.clearCustomSaveDir();
                      currentFolder = defaultDir;
                      folderLabelCtrl.text = defaultDir;
                      useSafPicker = false;
                      setDialogState(() {});
                    },
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('Default'),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    try {
      final cleanName = nameCtrl.text.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final baseName = cleanName.isEmpty ? defaultBase : cleanName;
      final fileNameWithExt = '$baseName.$currentExt';

      final savedPath = await storage.saveAudioFile(
        sourceFile: File(targetInfo.path),
        targetFolder: currentFolder,
        fileNameWithExt: fileNameWithExt,
        preferSaf: useSafPicker,
      );

      if (savedPath == null || savedPath.isEmpty) {
        _showMsg('Save cancelled.');
        return;
      }

      if (mounted) {
        final isLocalFile = !savedPath.startsWith('content://') && await File(savedPath).exists();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved: $savedPath'),
            action: isLocalFile
                ? SnackBarAction(
                    label: 'Share',
                    onPressed: () => Share.shareXFiles([XFile(savedPath)]),
                  )
                : null,
          ),
        );
      }
    } catch (e) {
      _showMsg('Failed to save output: $e');
    }
  }

  bool _isPlaying(String? path) =>
      path != null && _playingTargetPath == path && !_isPaused;

  @override
  Widget build(BuildContext context) {
    final working = _workingInfo;
    final showRange = working != null &&
        (_selectedTool == BasicAudioTool.trimLossless ||
            _selectedTool == BasicAudioTool.trimAccurate ||
            _selectedTool == BasicAudioTool.reverse);

    final rangeStart = working == null
        ? Duration.zero
        : Duration(milliseconds: (working.duration.inMilliseconds * _startFrac).round());
    final rangeEnd = working == null
        ? Duration.zero
        : Duration(milliseconds: (working.duration.inMilliseconds * _endFrac).round());

    final canReset = _originalInfo != null &&
        working != null &&
        (_chainSteps > 0 || working.path != _originalInfo!.path);

    return Scaffold(
      appBar: AppBar(
        title: const Text('SonicForge • Basic'),
        actions: [
          IconButton(
            tooltip: 'Batch Queue',
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => const BatchQueueSheet(),
            ),
            icon: const Icon(Icons.playlist_play),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // SECTION 1: INPUT AUDIO (OR FROM VIDEO / LIVE RECORD)
          Text('1. Input Audio', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pickAudioFile,
                        icon: const Icon(Icons.audiotrack),
                        label: const Text('Pick Audio'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _pickAudioFromVideo,
                        icon: const Icon(Icons.video_file),
                        label: const Text('Audio from Video'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _toggleLiveRecord,
                        icon: Icon(_isRecording ? Icons.stop : Icons.mic),
                        label: Text(_isRecording ? 'Stop Recording' : 'Record Live'),
                      ),
                    ],
                  ),
                  if (working != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                working.name,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${working.codec.toUpperCase()} • ${working.sampleRate} Hz • $_chainSteps chained step(s)',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton.filledTonal(
                          onPressed: () => _togglePlay(
                            working.path,
                            totalDuration: working.duration,
                            rangeStart: rangeStart,
                            rangeEnd: rangeEnd,
                          ),
                          icon: Icon(_isPlaying(working.path) ? Icons.pause : Icons.play_arrow),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    WaveformRangeSelector(
                      filePath: working.path,
                      totalDuration: working.duration,
                      startFraction: showRange ? _startFrac : 0.0,
                      endFraction: showRange ? _endFrac : 1.0,
                      playheadFraction: _playingTargetPath == working.path ? _playheadFrac : null,
                      onRangeChanged: (r) => _onRangeChanged(r, working),
                    ),
                    if (canReset)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _resetToOriginal,
                          icon: const Icon(Icons.restore),
                          label: const Text('Reset to Original'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // SECTION 2: CHOOSE OPERATION CHIPS & PROCESS
          Text('2. Operation & Preview', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _basicTools.map((tool) {
                      final selected = _selectedTool == tool;
                      return ChoiceChip(
                        avatar: Icon(tool.icon, size: 18),
                        label: Text(tool.label),
                        selected: selected,
                        onSelected: (_) => setState(() => _selectedTool = tool),
                      );
                    }).toList(),
                  ),
                  if (_selectedTool != BasicAudioTool.trimLossless) ...[
                    const SizedBox(height: 14),
                    Text('Output Format', style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: _formats.map((fmt) {
                        return ChoiceChip(
                          label: Text(fmt.toUpperCase()),
                          selected: _outputExt == fmt,
                          onSelected: (_) => setState(() => _outputExt = fmt),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _buildToolControls(),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: working == null ? null : _processCurrentTool,
                    icon: const Icon(Icons.auto_fix_high),
                    label: const Text('Process'),
                  ),
                  if (_previewPath != null && _previewInfo != null) ...[
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: IconButton.filled(
                        onPressed: () => _togglePlay(
                          _previewPath!,
                          totalDuration: _previewInfo!.duration,
                        ),
                        icon: Icon(_isPlaying(_previewPath) ? Icons.pause : Icons.play_arrow),
                      ),
                      title: const Text('Processed Audio Ready'),
                      subtitle: Text(
                        p.basename(_previewPath!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _usePreviewAsNewInput,
                      icon: const Icon(Icons.input),
                      label: const Text('Use this as new input audio'),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // SECTION 3: SAVE OUTPUT
          Text('3. Save Output', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: (_previewPath == null && working == null) ? null : _openSaveDialog,
            icon: const Icon(Icons.save_alt),
            label: const Text('Save Output'),
          ),
        ],
      ),
    );
  }

  Widget _buildToolControls() {
    switch (_selectedTool) {
      case BasicAudioTool.pitchTempo:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Slowed + Reverb Preset'),
              value: _slowedReverb,
              onChanged: (v) => setState(() => _slowedReverb = v),
            ),
            Text('Tempo: ${_tempo.toStringAsFixed(2)}x'),
            Slider(value: _tempo, min: 0.5, max: 2.0, onChanged: (v) => setState(() => _tempo = v)),
            Text('Pitch: ${_pitch >= 0 ? '+' : ''}${_pitch.toStringAsFixed(1)} semitones'),
            Slider(value: _pitch, min: -12, max: 12, divisions: 24, onChanged: (v) => setState(() => _pitch = v)),
          ],
        );
      case BasicAudioTool.loudness:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Target Loudness: ${_targetLufs.toStringAsFixed(1)} LUFS'),
            Slider(value: _targetLufs, min: -24, max: -9, onChanged: (v) => setState(() => _targetLufs = v)),
            Text('Gain Boost: ${_gainDb >= 0 ? '+' : ''}${_gainDb.toStringAsFixed(1)} dB'),
            Slider(value: _gainDb, min: -10, max: 18, onChanged: (v) => setState(() => _gainDb = v)),
          ],
        );
      case BasicAudioTool.silenceRemove:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Threshold: ${_silenceDb.toStringAsFixed(0)} dB'),
            Slider(value: _silenceDb, min: -60, max: -15, onChanged: (v) => setState(() => _silenceDb = v)),
            Text('Min Silence: ${_minSilenceSec.toStringAsFixed(1)}s'),
            Slider(value: _minSilenceSec, min: 0.2, max: 3.0, onChanged: (v) => setState(() => _minSilenceSec = v)),
          ],
        );
      case BasicAudioTool.channelFix:
        return SegmentedButton<ChannelRepairMode>(
          segments: const [
            ButtonSegment(value: ChannelRepairMode.duplicateLeft, label: Text('L → Both')),
            ButtonSegment(value: ChannelRepairMode.duplicateRight, label: Text('R → Both')),
            ButtonSegment(value: ChannelRepairMode.mono, label: Text('Mono')),
          ],
          selected: {_channelMode},
          onSelectionChanged: (s) => setState(() => _channelMode = s.first),
        );
      case BasicAudioTool.targetSize:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Target Size: ${_targetMb.toStringAsFixed(1)} MB'),
            Slider(value: _targetMb, min: 1.0, max: 64.0, onChanged: (v) => setState(() => _targetMb = v)),
          ],
        );
      case BasicAudioTool.denoise:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Noise Floor: ${_noiseFloorDb.toStringAsFixed(1)} dB'),
            Slider(value: _noiseFloorDb, min: -50, max: -10, onChanged: (v) => setState(() => _noiseFloorDb = v)),
          ],
        );
      case BasicAudioTool.metadata:
        return Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Strip All Metadata'),
              value: _stripMeta,
              onChanged: (v) => setState(() => _stripMeta = v),
            ),
            if (!_stripMeta) ...[
              TextField(
                decoration: const InputDecoration(labelText: 'Title Tag', border: OutlineInputBorder()),
                onChanged: (v) => _titleTag = v,
              ),
              const SizedBox(height: 8),
              TextField(
                decoration: const InputDecoration(labelText: 'Artist Tag', border: OutlineInputBorder()),
                onChanged: (v) => _artistTag = v,
              ),
            ],
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }
}