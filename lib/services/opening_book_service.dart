// 开局库加载服务：应用启动时从 asset 读入库文件（一次性），
// 解析为 core 层纯查表结构挂到静态单例供 AI 入口查询。
// 库缺失/损坏一律静默降级为无库（AI 走普通搜索）——开局库是增强项不是依赖项。
import 'package:flutter/services.dart' show rootBundle;

import '../core/opening_book.dart';

/// 开局库资源路径（tool/gen_book.dart 的产出位置，两者保持一致）
const String kOpeningBookAsset = 'assets/book/standard.json';

class OpeningBookService {
  OpeningBookService._();

  /// 已加载的开局库；null = 无库（未加载完成/文件缺失/版本作废）
  static OpeningBook? book;

  /// 加载开局库（应用启动时调用一次，失败不抛出）
  static Future<void> load() async {
    try {
      final source = await rootBundle.loadString(kOpeningBookAsset);
      final parsed = OpeningBook.parse(source);
      book = parsed.isEmpty ? null : parsed;
    } catch (_) {
      book = null; // 资产缺失（未造谱即构建）等场景：正常回退纯搜索
    }
  }
}
