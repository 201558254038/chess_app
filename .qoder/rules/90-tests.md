---
trigger: glob
glob:
  - "test/**"
  - "lib/**"
---

# 测试规范

## 基本要求

- 框架 `flutter_test`；测试全部置于 `test/`，文件名 `xxx_test.dart`；用 `group` + `test` 组织，**用例名用中文**描述场景。
- **每个新功能必须配套回归测试**；纯逻辑模块（`lib/core/`、`lib/services/`）优先直接单测，UI 用 `widget_test` 冒烟（首页渲染 / 棋盘初始化 / 开局走法合法性）。
- 改动相关模块后**对应测试文件必须全绿**，并在回复中说明跑了哪些。

## 常用命令

```bash
flutter test                                # 全量
flutter test test/mate_pattern_test.dart    # 单文件
flutter analyze                             # 静态检查（须零 error / 零 warning）
```

## 既有回归护栏（改动对应模块时必须跑）

| 测试文件 | 守护内容 |
|---|---|
| `tactics_test.dart` | **棋力不退化护栏**（得子/闪将/困毙判负/大子脱身等 9 题）——改评估函数/搜索必跑 |
| `mate_pattern_test.dart` | 11 种杀型几何判据（含「复现用户棋谱终局判闷宫」） |
| `perpetual_check_test.dart` | 长将/重复禁走 12 例（含顿挫/回踩放行、阈值 4/3/2/0 分界） |
| `game_record_test.dart` | 序列化往返 / FIFO 淘汰 / 存档位覆盖与转正 / 普通与暗棋回放重建终盘等价 / 和棋往返 |
| `move_analyzer_test.dart` · `move_notation_test.dart` · `analysis_service_test.dart` | 复盘损失法定级、中文记谱消歧、后台分析与取消 |
| `opening_book_test.dart` | 开局库 v2 键查表、加权随机、合法复核与回退 |
| `endgame_test.dart` · `endgame_draw_test.dart` · `endgame_research_test.dart` · `endgame_search_test.dart` · `qp_test.dart` | 残局题树重放、和局题通关、QP 解码不变量与码表钉死、选题页搜索 UI |
| `settings_test.dart` | 设置项持久化 4 例 + 设置页/入口冒烟 |
| `backup_test.dart` | 备份导出/导入往返回归（非法文本零写盘） |
| `position_setup_test.dart` | 自摆局面校验口径（落点约束逐棋种、缺将/双将/上限/照面/被将、error·warning 分级）；
  **含「标准开局必须整体合规」这条硬护栏**（口径改错会先被自己拦住） |
| `position_setup_page_test.dart` | 摆盘页交互冒烟：像素命中→落子→校验→「开始对局」门禁→跳转对局页起盘（黑先行方随 FEN） |
| `custom_position_service_test.dart` | 收藏局面持久化：往返/同 FEN 去重/50 条 FIFO/单条损坏只丢该条/随备份还原 |
| `widget_test.dart` | 应用冒烟 |

## 编写用例的风格

- **判卷三段式**（规则/识别类必用）：
  ① 先用规则层断言**题面自洽**（`isKingInCheck` / `isCheckmated` 等），题目本身错了要先在测试里暴露；
  ② 再断言被测函数的输出结果；
  ③ 需要归属判定时**显式传入 `lastMove` 等上下文参数**。
- **摆盘两种方式**：几何能用 FEN 表达就用 `boardFromFen('...')`（行序 `r0 = 黑底 → r9 = 红底`，大写红小写黑）；
  FEN 难表达的几何（马定身、铁门栓、天地炮等）用**程序化摆盘**（`_blank()` 空盘 + `_put()` 逐子放置）。
- 构造终局盘时须保证败方**仅光杆将**或其子被牵制，`isCheckmated == true` 才成立，否则用例本身不成立。
- 涉及 asset 的 UI 测试**不依赖真实资产读取**，改用注入函数提供数据（如 `seedCollectionsForTest`）。
- **FEN 数字字符是「连续几格空」而不是坐标**：列 0/3/6 三个子是 `R2R2R2`（R+空2+R+空2+R+空2），
  写成 `R22R22R2` 会把列算飞（曾导致用例报 FormatException）。每行列数之和必须恰为 9。
- **UI 点击坐标一律用 `BoardMetrics` 正算**：`tester.getRect(find.byType(ChessBoardWidget)).topLeft +
  metrics.intersectionCenter(row, col)`，**禁止写死像素**（窗口尺寸/内边距一变就偏）。
- **静态服务类测试先复位再用**：`setUp` 里 `XxxService.resetForTest()` + `SharedPreferences.setMockInitialValues({})`，
  否则进程级缓存跨用例串台（去重/上限类断言会莫名其妙地红）。
- **测页面提示文案时给目标 Text 加固定 Key**（如摆盘页的 `kSetupIssueBarKey`）：提示条会随分级切三分支文案
  （需修正/提示/合规），靠 `textContaining` 前缀匹配会在分支切换时找不到元素而报 `No element`。
- `find.byIcon` 匹的是 **`Icon` 本体**，不是 `IconButton`；要断言 `onPressed` 得用
  `find.ancestor(of: find.byIcon(...), matching: find.byType(IconButton))`。
- 每个用例文件顶部用 `//` 注释说明判卷方式与坐标/FEN 口径。
