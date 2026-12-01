import 'dart:async';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../models/audio_file_info.dart';

final ffmpegServiceProvider = Provider<FfmpegService>((ref) => FfmpegService());

class FfmpegService {
  int? _activeSessionId;

  Future<AudioFileInfo> inspectFile(String filePath) async {
    final session = await FFprobeKit.getMediaInformation(filePath);
    final info = session.getMediaInformation();
    final file = File(filePath);
    final size = await file.exists() ? await file.length() : 0;

    final durationSec = double.tryParse(info?.getDuration() ?? '0') ?? 0.0;
    final bitrate = int.tryParse(info?.getBitrate() ?? '0') ?? 0;

    String codec = 'unknown';
    int sampleRate = 44100;
    int channels = 2;

    final streams = info?.getStreams() ?? [];
    for (final s in streams) {
      if (s.getType() == 'audio') {
        codec = s.getCodec() ?? 'unknown';
        sampleRate = int.tryParse(s.getSampleRate() ?? '44100') ?? 44100;
        final props = s.getAllProperties();
        channels = (props?['channels'] as int?) ?? 2;
        break;
      }
    }

    return AudioFileInfo(
      path: filePath,
      name: p.basename(filePath),
      duration: Duration(milliseconds: (durationSec * 1000).round()),
      codec: codec,
      sampleRate: sampleRate,
      channels: channels,
      bitrateBps: bitrate,
      fileSizeBytes: size,
    );
  }

  /// Runs an FFmpeg command asynchronously with 0.0..1.0 progress reporting.
  Future<bool> runCommand({
    required String command,
    required Duration totalDuration,
    void Function(double progress)? onProgress,
    void Function(String logLine)? onLog,
  }) async {
    final completer = Completer<bool>();
    final totalMs = totalDuration.inMilliseconds;

    final session = await FFmpegKit.executeAsync(
      command,
      (completedSession) async {
        _activeSessionId = null;
        final rc = await completedSession.getReturnCode();
        if (!completer.isCompleted) {
          completer.complete(ReturnCode.isSuccess(rc));
        }
      },
      (log) {
        onLog?.call(log.getMessage());
      },
      (stats) {
        if (totalMs > 0 && onProgress != null) {
          final timeMs = stats.getTime();
          final ratio = (timeMs / totalMs).clamp(0.0, 1.0);
          onProgress(ratio);
        }
      },
    );

    _activeSessionId = session.getSessionId();
    return completer.future;
  }

  Future<void> cancelCurrent() async {
    if (_activeSessionId != null) {
      await FFmpegKit.cancel(_activeSessionId!);
      _activeSessionId = null;
    } else {
      await FFmpegKit.cancel();
    }
  }

  Future<String> detectVideoAudioExtension(String videoPath) async {
  final session = await FFprobeKit.getMediaInformation(videoPath);
  final info = session.getMediaInformation();
  final streams = info?.getStreams() ?? [];
  for (final s in streams) {
    if (s.getType() == 'audio') {
      final codec = (s.getCodec() ?? '').toLowerCase();
      if (codec.contains('aac')) return 'm4a';
      if (codec.contains('mp3')) return 'mp3';
      if (codec.contains('opus')) return 'opus';
      if (codec.contains('vorbis')) return 'ogg';
      if (codec.contains('flac')) return 'flac';
      if (codec.contains('pcm')) return 'wav';
    }
  }
  return 'mp3';
}
}