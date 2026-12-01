import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

final soloudEngineProvider = Provider<SoloudEngineService>((ref) {
  final service = SoloudEngineService();
  ref.onDispose(service.dispose);
  return service;
});

class SoloudEngineService {
  final SoLoud _soloud = SoLoud.instance;
  bool _initialized = false;

  Future<void> ensureInitialized() async {
    if (_initialized && _soloud.isInitialized) return;
    await _soloud.init(
      sampleRate: 48000,
      bufferSize: 1024,
      channels: Channels.stereo,
    );
    _soloud.setVisualizationEnabled(true);
    _initialized = true;
  }

  Future<AudioSource> loadAudioFile(String filePath) async {
    await ensureInitialized();
    return _soloud.loadFile(filePath, mode: LoadMode.memory);
  }

  Future<SoundHandle> playLooped(
    AudioSource source, {
    bool looping = true,
    Duration loopingStartAt = Duration.zero,
    double volume = 1.0,
  }) async {
    await ensureInitialized();
    return _soloud.play(
      source,
      looping: looping,
      loopingStartAt: loopingStartAt,
      volume: volume,
    );
  }

  void setSpeed(SoundHandle handle, double speed) {
    if (_soloud.getIsValidVoiceHandle(handle)) {
      _soloud.setRelativePlaySpeed(handle, speed.clamp(0.25, 3.0));
    }
  }

  void setVolume(SoundHandle handle, double volume) {
    if (_soloud.getIsValidVoiceHandle(handle)) {
      _soloud.setVolume(handle, volume.clamp(0.0, 2.0));
    }
  }

  void seek(SoundHandle handle, Duration position) {
    if (_soloud.getIsValidVoiceHandle(handle)) {
      _soloud.seek(handle, position);
    }
  }

  Duration getPosition(SoundHandle handle) {
    if (!_soloud.getIsValidVoiceHandle(handle)) return Duration.zero;
    return _soloud.getPosition(handle);
  }

  Future<void> stopAndDispose(SoundHandle? handle, AudioSource? source) async {
    if (handle != null && _soloud.getIsValidVoiceHandle(handle)) {
      await _soloud.stop(handle);
    }
    if (source != null) {
      await _soloud.disposeSource(source);
    }
  }

  void dispose() {
    if (_soloud.isInitialized) {
      _soloud.deinit();
    }
  }
}