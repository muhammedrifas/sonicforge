import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../../core/models/audio_file_info.dart';
import '../../../core/services/ffmpeg_service.dart';
import '../../../core/services/storage_service.dart';
import '../models/basic_tool_models.dart';

final basicModeControllerProvider = Provider<BasicModeController>((ref) {
  return BasicModeController(
    ffmpeg: ref.read(ffmpegServiceProvider),
    storage: ref.read(storageServiceProvider),
  );
});

class BasicModeController {
  final FfmpegService ffmpeg;
  final StorageService storage;

  BasicModeController({required this.ffmpeg, required this.storage});

  String _sec(Duration d) => (d.inMilliseconds / 1000.0).toStringAsFixed(3);

  String _q(String path) => '"${path.replaceAll('"', '\\"')}"';

  Future<String?> runTool({
    required BasicAudioTool tool,
    required AudioFileInfo source,
    Duration? rangeStart,
    Duration? rangeEnd,
    bool losslessCopy = true,
    double fadeInSec = 0.0,
    double fadeOutSec = 0.0,
    String outputExt = 'm4a',
    double targetLufs = -16.0,
    double gainDb = 0.0,
    double tempo = 1.0,
    double pitchSemitones = 0.0,
    bool slowedReverbPreset = false,
    double silenceThresholdDb = -35.0,
    double minSilenceSec = 0.6,
    ChannelRepairMode channelMode = ChannelRepairMode.duplicateLeft,
    double targetSizeMb = 16.0,
    double noiseFloorDb = -25.0,
    bool stripAllMetadata = true,
    String titleTag = '',
    String artistTag = '',
    void Function(double progress)? onProgress,
  }) async {
    final outPath = await storage.buildOutputPath(
      source.path,
      tool.name,
      tool == BasicAudioTool.trimLossless ? p.extension(source.path).replaceFirst('.', '') : outputExt,
    );

    final start = rangeStart ?? Duration.zero;
    final end = rangeEnd ?? source.duration;
    final hasSubRange = start > Duration.zero || end < source.duration;

    String cmd;

    switch (tool) {
      case BasicAudioTool.trimLossless:
        cmd = '-y -ss ${_sec(start)} -to ${_sec(end)} -i ${_q(source.path)} -c copy ${_q(outPath)}';
        break;

      case BasicAudioTool.trimAccurate:
        final filters = <String>[
          'atrim=start=${_sec(start)}:end=${_sec(end)},asetpts=PTS-STARTPTS',
        ];
        if (fadeInSec > 0) filters.add('afade=t=in:st=0:d=${fadeInSec.toStringAsFixed(2)}');
        if (fadeOutSec > 0) {
          final segSec = math.max(0.2, (end - start).inMilliseconds / 1000.0);
          final outStart = math.max(0.0, segSec - fadeOutSec);
          filters.add('afade=t=out:st=${outStart.toStringAsFixed(2)}:d=${fadeOutSec.toStringAsFixed(2)}');
        }
        cmd = '-y -i ${_q(source.path)} -af "${filters.join(',')}" ${_encodeArgs(outputExt)} ${_q(outPath)}';
        break;

      case BasicAudioTool.reverse:
        if (hasSubRange) {
          // Extract sub-range, reverse it, and splice back with surrounding segments
          final work = await storage.getWorkDir();
          final prePath = p.join(work.path, 'pre_${DateTime.now().microsecondsSinceEpoch}.wav');
          final midPath = p.join(work.path, 'mid_${DateTime.now().microsecondsSinceEpoch}.wav');
          final postPath = p.join(work.path, 'post_${DateTime.now().microsecondsSinceEpoch}.wav');
          final listFile = File(p.join(work.path, 'concat_${DateTime.now().microsecondsSinceEpoch}.txt'));

          final concatParts = <String>[];
          if (start > Duration.zero) {
            await ffmpeg.runCommand(
              command: '-y -i ${_q(source.path)} -t ${_sec(start)} -c:a pcm_s16le ${_q(prePath)}',
              totalDuration: start,
            );
            concatParts.add("file '${prePath.replaceAll("'", "'\\''")}'");
          }

          await ffmpeg.runCommand(
            command: '-y -ss ${_sec(start)} -to ${_sec(end)} -i ${_q(source.path)} -af areverse -c:a pcm_s16le ${_q(midPath)}',
            totalDuration: end - start,
          );
          concatParts.add("file '${midPath.replaceAll("'", "'\\''")}'");

          if (end < source.duration) {
            await ffmpeg.runCommand(
              command: '-y -ss ${_sec(end)} -i ${_q(source.path)} -c:a pcm_s16le ${_q(postPath)}',
              totalDuration: source.duration - end,
            );
            concatParts.add("file '${postPath.replaceAll("'", "'\\''")}'");
          }

          await listFile.writeAsString(concatParts.join('\n'));
          cmd = '-y -f concat -safe 0 -i ${_q(listFile.path)} ${_encodeArgs(outputExt)} ${_q(outPath)}';
        } else {
          cmd = '-y -i ${_q(source.path)} -af areverse ${_encodeArgs(outputExt)} ${_q(outPath)}';
        }
        break;

      case BasicAudioTool.extractVideo:
        if (losslessCopy && outputExt == 'm4a') {
          cmd = '-y -i ${_q(source.path)} -vn -c:a copy ${_q(outPath)}';
        } else {
          cmd = '-y -i ${_q(source.path)} -vn ${_encodeArgs(outputExt)} ${_q(outPath)}';
        }
        break;

      case BasicAudioTool.loudness:
        final filter = gainDb.abs() > 0.05
            ? 'volume=${gainDb.toStringAsFixed(1)}dB,alimiter=limit=0.95'
            : 'loudnorm=I=${targetLufs.toStringAsFixed(1)}:TP=-1.5:LRA=11';
        cmd = '-y -i ${_q(source.path)} -af "$filter" ${_encodeArgs(outputExt)} ${_q(outPath)}';
        break;

      case BasicAudioTool.pitchTempo:
        final effTempo = slowedReverbPreset ? 0.84 : tempo.clamp(0.5, 2.0);
        final effSemitones = slowedReverbPreset ? -2.0 : pitchSemitones;
        final pitchFactor = math.pow(2.0, effSemitones / 12.0).toDouble();
        final sr = source.sampleRate > 0 ? source.sampleRate : 44100;
        final shiftedSr = (sr * pitchFactor).round();
        final tempoComp = (effTempo / pitchFactor).clamp(0.5, 2.0);

        final parts = <String>[
          'asetrate=$shiftedSr',
          'aresample=$sr',
          ..._atempoChain(tempoComp),
        ];
        if (slowedReverbPreset) {
          parts.add('aecho=0.8:0.88:60:0.4');
        }
        cmd = '-y -i ${_q(source.path)} -af "${parts.join(',')}" ${_encodeArgs(outputExt)} ${_q(outPath)}';
        break;

      case BasicAudioTool.silenceRemove:
        final f = 'silenceremove=start_periods=1:start_duration=${minSilenceSec.toStringAsFixed(2)}:start_threshold=${silenceThresholdDb.toStringAsFixed(1)}dB:'
            'stop_periods=-1:stop_duration=${minSilenceSec.toStringAsFixed(2)}:stop_threshold=${silenceThresholdDb.toStringAsFixed(1)}dB';
        cmd = '-y -i ${_q(source.path)} -af "$f" ${_encodeArgs(outputExt)} ${_q(outPath)}';
        break;

      case BasicAudioTool.channelFix:
        final panExpr = switch (channelMode) {
          ChannelRepairMode.mono => 'pan=mono|c0=0.5*c0+0.5*c1',
          ChannelRepairMode.duplicateLeft => 'pan=stereo|c0=c0|c1=c0',
          ChannelRepairMode.duplicateRight => 'pan=stereo|c0=c1|c1=c1',
        };
        cmd = '-y -i ${_q(source.path)} -af "$panExpr" ${_encodeArgs(outputExt)} ${_q(outPath)}';
        break;

      case BasicAudioTool.targetSize:
        final durSec = math.max(1.0, source.duration.inMilliseconds / 1000.0);
        final targetBits = (targetSizeMb * 8 * 1024 * 1024 * 0.94); // 6% container overhead margin
        final kbps = (targetBits / durSec / 1000.0).round().clamp(32, 320);
        cmd = '-y -i ${_q(source.path)} -c:a aac -b:a ${kbps}k ${_q(outPath)}';
        break;

      case BasicAudioTool.denoise:
        cmd = '-y -i ${_q(source.path)} -af "afftdn=nf=${noiseFloorDb.toStringAsFixed(1)}" ${_encodeArgs(outputExt)} ${_q(outPath)}';
        break;

      case BasicAudioTool.metadata:
        final ext = p.extension(source.path).replaceFirst('.', '');
        final metaOut = await storage.buildOutputPath(source.path, 'tags', ext.isEmpty ? 'm4a' : ext);
        if (stripAllMetadata) {
          cmd = '-y -i ${_q(source.path)} -map_metadata -1 -c copy ${_q(metaOut)}';
        } else {
          final metaFlags = [
            if (titleTag.trim().isNotEmpty) '-metadata title="${titleTag.trim().replaceAll('"', '')}"',
            if (artistTag.trim().isNotEmpty) '-metadata artist="${artistTag.trim().replaceAll('"', '')}"',
          ].join(' ');
          cmd = '-y -i ${_q(source.path)} $metaFlags -c copy ${_q(metaOut)}';
        }
        final ok = await ffmpeg.runCommand(
          command: cmd,
          totalDuration: source.duration,
          onProgress: onProgress,
        );
        return ok ? metaOut : null;
    }

    final ok = await ffmpeg.runCommand(
      command: cmd,
      totalDuration: hasSubRange ? (end - start) : source.duration,
      onProgress: onProgress,
    );
    return ok ? outPath : null;
  }

  /// FFmpeg `atempo` supports 0.5..2.0 per stage; chain stages for wider ranges.
  List<String> _atempoChain(double factor) {
    final stages = <String>[];
    double rem = factor;
    while (rem < 0.5) {
      stages.add('atempo=0.5');
      rem /= 0.5;
    }
    while (rem > 2.0) {
      stages.add('atempo=2.0');
      rem /= 2.0;
    }
    stages.add('atempo=${rem.toStringAsFixed(3)}');
    return stages;
  }

  String _encodeArgs(String ext) {
  return switch (ext.toLowerCase()) {
    'mp3' => '-c:a libmp3lame -b:a 192k',
    'wav' => '-c:a pcm_s16le',
    'flac' => '-c:a flac',
    'ogg' => '-c:a libvorbis -q:a 5',
    'opus' => '-c:a libopus -b:a 128k',
    _ => '-c:a aac -b:a 192k',
  };
}
}