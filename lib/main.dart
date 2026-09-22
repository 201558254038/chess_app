// 应用入口文件
// 仅保留 runApp 入口与应用根 Widget（主题与首页配置）
// 首页模式选择逻辑见 pages/home_page.dart，对局逻辑见 pages/game_page.dart

import 'package:flutter/material.dart';

import 'pages/home_page.dart';

/// 应用入口函数，启动 Flutter 应用
void main() {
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
