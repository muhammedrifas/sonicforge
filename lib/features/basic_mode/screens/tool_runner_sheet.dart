// lib/features/basic_mode/screens/tool_runner_sheet.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/models/audio_file_info.dart';
import '../../../core/services/ffmpeg_service.dart';
import '../../../core/widgets/processing_sheet.dart';
import '../../../core/widgets/waveform_view.dart';
import '../controllers/basic_mode_controller.dart';
import '../models/basic_tool_models.dart';

class ToolRunnerSheet extends ConsumerStatefulWidget {
  final BasicAudioTool tool;
  final AudioFileInfo source;

  const ToolRunnerSheet({super.key, required this.tool, required this.source});

  @override
  ConsumerState<ToolRunnerSheet> createState() => _ToolRunnerSheetState();
}

class _ToolRunnerSheetState extends ConsumerState<ToolRunnerSheet> {
  double _startFrac = 0.0;
  double _endFrac = 1.0;
  double _tempo = 1.0;
  double _pitch = 0.0;
  bool _slowedReverb = false;
  double _targetLufs = -16.0;
  double _gainDb = 0.0;
  double _targetMb = 16.0;
  double _silenceDb = -35.0;
  double _minSilenceSec = 0.6;
  ChannelRepairMode _channelMode = ChannelRepairMode.duplicateLeft;
  bool _stripMeta = true;
  String _outputExt = 'm4a';

  Future<void> _execute() async {
    double progress = 0.0;
    late StateSetter setModalState;

    if (!mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setStateDialog) {
          setModalState = setStateDialog;
          return ProcessingProgressDialog(
            title: widget.tool.label,
            progress: progress,
            onCancel: () async {
              await ref.read(ffmpegServiceProvider).cancelCurrent();
              if (ctx.mounted) Navigator.pop(ctx);
            },
          );
        },
      ),
    );

    final startDur = Duration(
      milliseconds: (widget.source.duration.inMilliseconds * _startFrac).round(),
    );
    final endDur = Duration(
      milliseconds: (widget.source.duration.inMilliseconds * _endFrac).round(),
    );

    final outPath = await ref.read(basicModeControllerProvider).runTool(
          tool: widget.tool,
          source: widget.source,
          rangeStart: startDur,
          rangeEnd: endDur,
          tempo: _tempo,
          pitchSemitones: _pitch,
          slowedReverbPreset: _slowedReverb,
          targetLufs: _targetLufs,
          gainDb: _gainDb,
          targetSizeMb: _targetMb,
          silenceThresholdDb: _silenceDb,
          minSilenceSec: _minSilenceSec,
          channelMode: _channelMode,
          stripAllMetadata: _stripMeta,
          outputExt: _outputExt,
          onProgress: (p) {
            progress = p;
            if (mounted) {
              try {
                setModalState(() {});
              } catch (_) {}
            }
          },
        );

    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      Navigator.pop(context, outPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showWaveform = widget.tool == BasicAudioTool.trimLossless ||
        widget.tool == BasicAudioTool.trimAccurate ||
        widget.tool == BasicAudioTool.reverse;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.tool.label, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(widget.source.name, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            if (showWaveform)
              WaveformRangeSelector(
                filePath: widget.source.path,
                totalDuration: widget.source.duration,
                startFraction: _startFrac,
                endFraction: _endFrac,
                onRangeChanged: (r) => setState(() {
                  _startFrac = r.start;
                  _endFrac = r.end;
                }),
              ),
            if (widget.tool == BasicAudioTool.pitchTempo) ...[
              SwitchListTile(
                title: const Text('Slowed + Reverb Preset'),
                value: _slowedReverb,
                onChanged: (v) => setState(() => _slowedReverb = v),
              ),
              Text('Tempo: ${_tempo.toStringAsFixed(2)}x'),
              Slider(value: _tempo, min: 0.5, max: 2.0, onChanged: (v) => setState(() => _tempo = v)),
              Text('Pitch: ${_pitch >= 0 ? '+' : ''}${_pitch.toStringAsFixed(1)} semitones'),
              Slider(value: _pitch, min: -12, max: 12, divisions: 24, onChanged: (v) => setState(() => _pitch = v)),
            ],
            if (widget.tool == BasicAudioTool.loudness) ...[
              Text('Target Loudness: ${_targetLufs.toStringAsFixed(1)} LUFS'),
              Slider(value: _targetLufs, min: -24, max: -9, onChanged: (v) => setState(() => _targetLufs = v)),
              Text('Additional Gain Boost: ${_gainDb >= 0 ? '+' : ''}${_gainDb.toStringAsFixed(1)} dB'),
              Slider(value: _gainDb, min: -10, max: 18, onChanged: (v) => setState(() => _gainDb = v)),
            ],
            if (widget.tool == BasicAudioTool.silenceRemove) ...[
              Text('Silence Threshold: ${_silenceDb.toStringAsFixed(0)} dB'),
              Slider(value: _silenceDb, min: -60, max: -15, onChanged: (v) => setState(() => _silenceDb = v)),
              Text('Min Pause Duration: ${_minSilenceSec.toStringAsFixed(1)}s'),
              Slider(value: _minSilenceSec, min: 0.2, max: 3.0, onChanged: (v) => setState(() => _minSilenceSec = v)),
            ],
            if (widget.tool == BasicAudioTool.channelFix)
              SegmentedButton<ChannelRepairMode>(
                segments: const [
                  ButtonSegment(value: ChannelRepairMode.duplicateLeft, label: Text('L → Both')),
                  ButtonSegment(value: ChannelRepairMode.duplicateRight, label: Text('R → Both')),
                  ButtonSegment(value: ChannelRepairMode.mono, label: Text('Mix Mono')),
                ],
                selected: {_channelMode},
                onSelectionChanged: (s) => setState(() => _channelMode = s.first),
              ),
            if (widget.tool == BasicAudioTool.targetSize) ...[
              Text('Target File Size: ${_targetMb.toStringAsFixed(1)} MB'),
              Slider(value: _targetMb, min: 1.0, max: 64.0, onChanged: (v) => setState(() => _targetMb = v)),
            ],
            if (widget.tool == BasicAudioTool.metadata)
              SwitchListTile(
                title: const Text('Strip All Metadata (Privacy Mode)'),
                value: _stripMeta,
                onChanged: (v) => setState(() => _stripMeta = v),
              ),
            if (widget.tool != BasicAudioTool.trimLossless && widget.tool != BasicAudioTool.metadata) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _outputExt,
                decoration: const InputDecoration(labelText: 'Output Format', border: OutlineInputBorder()),
                items: const ['m4a', 'mp3', 'wav', 'flac']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e.toUpperCase())))
                    .toList(),
                onChanged: (v) => setState(() => _outputExt = v!),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _execute,
              icon: const Icon(Icons.check),
              label: const Text('Process & Export'),
            ),
          ],
        ),
      ),
    );
  }
}