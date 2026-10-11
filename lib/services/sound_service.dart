import 'package:audioplayers/audioplayers.dart';

import 'settings_service.dart';

class SoundService {
  static AudioPlayer? _movePlayer;
  static AudioPlayer? _effectPlayer;
  // 被 dispose 过的标记：静态实例销毁后不可再用，播放入口据此惰性重建
  static bool _moveDisposed = false;
  static bool _effectDisposed = false;
  static bool _initialized = false;

  static Future<void> init() async {
    // 播放器为全局静态资源，首次使用时惰性建实例；页面退出不销毁（见 _move/_effect）
    if (_initialized) return;
    _initialized = true;
  }

  /// 惰性确保可用实例：未被销毁则复用，历史上有被 dispose 过则重建，
  /// 防止「上一局退出时销毁了静态播放器 → 新一局对已销毁实例播放
  /// 被静默吞掉 → 音效永久失效」
  static AudioPlayer get _move {
    if (_movePlayer == null || _moveDisposed) {
      _movePlayer = AudioPlayer();
      _moveDisposed = false;
    }
    return _movePlayer!;
  }

  static AudioPlayer get _effect {
    if (_effectPlayer == null || _effectDisposed) {
      _effectPlayer = AudioPlayer();
      _effectDisposed = false;
    }
    return _effectPlayer!;
  }

  static Future<void> playMove() async {
    await _safePlay(_move, 'audio/move.wav');
  }

  static Future<void> playCapture() async {
    await _safePlay(_move, 'audio/capture.mp3');
  }

  static Future<void> playCheck() async {
    await _safePlay(_effect, 'audio/check.wav');
  }

  static Future<void> playCheckmate() async {
    await _safePlay(_effect, 'audio/checkmate.wav');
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

  /// 仅供全局 teardown（如应用退出）使用；页面 dispose 不调用，
  /// 避免异步销毁竞态杀死新一局的音效。销毁后播放入口会自动重建实例
  static void dispose() {
    _moveDisposed = true;
    _effectDisposed = true;
    _movePlayer?.dispose();
    _effectPlayer?.dispose();
  }
}
