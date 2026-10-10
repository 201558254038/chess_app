// 应用入口文件
// 仅保留 runApp 入口与应用根 Widget（主题与首页配置）
// 首页模式选择逻辑见 pages/home_page.dart，对局逻辑见 pages/game_page.dart

import 'package:flutter/material.dart';

import 'pages/home_page.dart';
import 'services/endgame_service.dart';
import 'services/opening_book_service.dart';
import 'services/settings_service.dart';

/// 应用入口函数，启动 Flutter 应用
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 设置须先于首帧读完（首页/对局页 build 即读取）：失败静默用默认值，不阻塞启动
  await AppSettings.load();
  // 开局库异步加载（不阻塞首帧）：AI 首着最早也在数百毫秒之后，
  // 万一未就绪仅退化为一次普通搜索，无正确性影响
  OpeningBookService.load();
  // 残局题集异步加载（不阻塞首帧）：首页残局入口就绪前保持置灰，点入时若未就绪则不响应
  EndgameService.load();
  runApp(const XiangqiApp());
}

/// 应用根 Widget，配置主题与首页
class XiangqiApp extends StatelessWidget {
  const XiangqiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '中国象棋',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(primarySwatch: Colors.brown),
      home: const GameModePage(),
    );
  }
}
