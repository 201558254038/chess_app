import 'package:audioplayers/audioplayers.dart';

import 'settings_service.dart';

class SoundService {
  static final AudioPlayer _movePlayer = AudioPlayer();
  static final AudioPlayer _effectPlayer = AudioPlayer();
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
  }

  static Future<void> playMove() async {
    await _safePlay(_movePlayer, 'audio/move.wav');
  }

  static Future<void> playCapture() async {
    await _safePlay(_movePlayer, 'audio/capture.mp3');
  }

  static Future<void> playCheck() async {
    await _safePlay(_effectPlayer, 'audio/check.wav');
  }

  static Future<void> playCheckmate() async {
    await _safePlay(_effectPlayer, 'audio/checkmate.wav');
  }

  static Future<void> _safePlay(AudioPlayer player, String path) async {
    // 设置页音效开关：关闭时直接不出声（默认开，历史行为不变）
    if (!AppSettings.instance.soundOn) return;
    try {
      await player.stop();
      await player.play(AssetSource(path));
    } catch (_) {
      // 音频文件暂未提供，静默忽略
    }
  }

  static void dispose() {
    _movePlayer.dispose();
    _effectPlayer.dispose();
  }
}
