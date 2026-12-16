---
trigger: glob
glob:
  - "lib/**"
  - "lib/main.dart"
---

# 分层架构与依赖方向（四层）

```
pages（页面层） ──┬──> widgets（渲染层）
                  ├──> services（服务层） ──> core（纯逻辑层）
                  └──> core
```

## 各层职责与硬性约束

| 层 | 目录 | 职责 | 硬性约束 |
|---|---|---|---|
| 纯逻辑层 | `lib/core/` | 数据模型、棋盘规则、AI 引擎、杀型识别、记谱、复盘算法、开局库/残局编解码 | **不得 import Flutter UI**；**不得读取设置**（规则参数由服务层下行传入）；必须是可单测的纯逻辑 |
| 服务层 | `lib/services/` | 持久化、后台 Isolate 搜索/分析、asset 加载、音效、备份 | 负责把 `AppSettings` 的值注入到 core 的调用参数；负责 IO / 平台兼容 / 降级 |
| 渲染层 | `lib/widgets/` | 棋盘、棋子、网格、评估条、复盘叠加层及各类 Painter | 只做绘制与命中，业务判定回落到 core |
| 页面层 | `lib/pages/` | 交互编排、状态机、终局判定、AI 触发、棋钟、沙盘 | 组合 widgets + services，**不写规则算法** |
| 工具层 | `tool/` | 开发机造谱/产题脚本 | **App 不依赖 `tool/`**；`pgns/` 谱源与 `.*_cache/` 已 gitignore |

## 唯一权威源（禁止出现第二份实现）

- **棋盘几何与翻转坐标反演** → `lib/widgets/board_metrics.dart`（渲染与点击命中共享同一权威源），各处**禁止自算像素**。
- **规则判定**（合法着、将军、绝杀、困毙、重复局面、键历史）→ `lib/core/chess_board.dart`，页面层禁止复制一套判定。
- **FEN ↔ 棋盘、ICCS ↔ Move 转换** → `lib/core/endgame_codec.dart`。
- **胜负文案与配色口径** → 数据层 `GameRecord.resultLabel` 一处生成，历史页与回放页共用（详见持久化规则）。

## 目录落点速查

| 需求落点 | 文件 |
|---|---|
| 棋子/走法/模式数据模型 | `lib/core/chess_model.dart` |
| 走法校验、将军/绝杀/困毙、悔棋、快照哈希、键历史 | `lib/core/chess_board.dart` |
| 评估函数、Alpha-Beta、静态搜索、走法排序 | `lib/core/chess_ai.dart` |
| 终局杀法具名识别 | `lib/core/mate_pattern.dart` |
| 整局复盘（单方损失法） | `lib/core/move_analyzer.dart` |
| 中文纵线记谱 | `lib/core/move_notation.dart` |
| 残局题模型 / 开局库查表 | `lib/core/endgame_puzzle.dart` / `lib/core/opening_book.dart` |
| 后台 AI 搜索 / 后台复盘分析 | `lib/services/ai_engine_service.dart` / `lib/services/analysis_service.dart` |
| 设置、对局记录、备份、题集、开局库加载、音效 | `lib/services/{settings,game_record,backup,endgame,opening_book,sound}_service.dart` |
| 对局主流程（走子/棋钟/沙盘/终局判定） | `lib/pages/game_page.dart` |
| 棋盘渲染与几何、复盘叠加、评估条 | `lib/widgets/{chess_board_widget,board_metrics,review_overlay,eval_bar}.dart` |

## `lib/main.dart`

应用入口：`runApp` + 根 Widget 主题配置 + 设置/开局库**启动时预加载**。新增需要冷启动就绪的全局服务，在此处串接加载，勿在页面里各自拉取。
