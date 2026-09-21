// 应用内 AI 日志缓冲
// AI 搜索在后台 Isolate 中执行，其 debugPrint 日志不会出现在主线程界面；
// 由 ai_engine_service 把日志随搜索结果带回并写入此环形缓冲，
// 界面上的日志面板通过 ChangeNotifier 监听更新，实现手机免数据线查看日志

import 'dart:collection';

import 'package:flutter/foundation.dart';

class AiLog extends ChangeNotifier {
  AiLog._();

  /// 全局单例（各 isolate 内存独立，只有主 isolate 会访问到这里）
  static final AiLog instance = AiLog._();

  static const int _maxLines = 400; // 环形缓冲容量：只保留最近若干行

  final Queue<String> _lines = Queue<String>();

  /// 追加一批日志并通知界面刷新（超出容量自动丢弃最旧条目）
  void appendAll(Iterable<String> lines) {
    var changed = false;
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      _lines.addLast(line);
      changed = true;
      while (_lines.length > _maxLines) {
        _lines.removeFirst();
      }
    }
    if (changed) notifyListeners();
  }

  /// 当前缓冲的全部日志（按时间正序）
  List<String> get lines => _lines.toList();

  /// 清空日志
  void clear() {
    if (_lines.isEmpty) return;
    _lines.clear();
    notifyListeners();
  }
}
