# 项目开发规则索引（rule.md）

> 本项目的工程约定已**按主题拆分**到 [`.qoder/rules/`](.qoder/rules/)，每条规则用 `trigger: glob` 限定生效范围，
> 只在触及匹配文件时按需注入上下文。本文件仅作**索引与快速总览**，内容以规则文件为准；
> 新增/修改约定请直接落到对应主题文件，不要往本文件堆正文。

## 规则清单

| 规则文件 | 主题 | 生效范围（glob） |
|---|---|---|
| [`00-project-general.md`](.qoder/rules/00-project-general.md) | 项目概况、技术栈与版本、离线/少依赖/向后兼容三原则、AGPL-3.0 版权、README 文档同步义务、**Git 安全红线**、AI 协作约定 | `**/*`（等同始终生效） |
| [`10-dart-style.md`](.qoder/rules/10-dart-style.md) | lint 与忽略策略、命名（拼音标识 + `label` 解耦）、中文注释规范、纯函数化、内核常量不进设置 | `lib/**/*.dart`、`test/**/*.dart` |
| [`20-architecture.md`](.qoder/rules/20-architecture.md) | core / services / widgets / pages 四层职责与单向依赖、四个「唯一权威源」、需求落点文件速查 | `lib/**` |
| [`30-core-logic.md`](.qoder/rules/30-core-logic.md) | core 禁 Flutter/禁读设置、坐标与双向 FEN 口径（`boardToFen` 与产谱同源）、ICCS ↔ 中文记谱、暗棋 effective 换算、**重复局面与长捉裁断**、**自摆局面校验口径**、AI 引擎与复盘算法不变量 | `lib/core/**` |
| [`40-mate-pattern.md`](.qoder/rules/40-mate-pattern.md) | 终局杀型识别：只读几何、特殊到一般短路顺序、致杀子绑定 + 炮必要性、八角/卧槽按九宫内外、**白脸将踩坑**、回归测试要求 | `lib/core/mate_pattern.dart`、`lib/pages/game_page.dart`、`test/mate_pattern_test.dart` |
| [`50-services-isolate.md`](.qoder/rules/50-services-isolate.md) | **Isolate 范式与取消三件事（kill + `rp.close()` + 停看门狗）**、Web/异常降级、各服务职责表、设置项接入约定、跨局资源复用 | `lib/services/**`、`lib/widgets/analysis_dialog.dart`、`lib/widgets/ai_log_sheet.dart` |
| [`60-pages-flow.md`](.qoder/rules/60-pages-flow.md) | 终局判定与结算接入、悔棋复活、求和认输裁断、**对战棋钟（仅人人局）**、**对局沙盘推演约束**、**自摆残局摆盘与演练门控**、支招/评估条、历史·回放·残局页规则 | `lib/pages/**` |
| [`70-widgets-render.md`](.qoder/rules/70-widgets-render.md) | `board_metrics` 几何权威源、2D 假 3D 动画体系口径、复盘叠加层与评级配色集中、暗棋信息门控、绘制性能 | `lib/widgets/**` |
| [`80-persistence.md`](.qoder/rules/80-persistence.md) | prefs 单键整表、60 局 FIFO、存档位覆盖、**自摆收藏局面（50 条 FIFO/同 FEN 去重/逐条容错）**、**尾部可空字段向后兼容**、备份零写盘与新键 `reloadFromDisk` 义务、`resultLabel` 胜负展示口径唯一 | `lib/services/{game_record,custom_position,backup,settings}_service.dart`、`lib/core/endgame_puzzle.dart`、`lib/pages/{history,replay}_page.dart` |
| [`90-tests.md`](.qoder/rules/90-tests.md) | 测试命令、既有回归护栏清单（20 个 test 文件）、**判卷三段式**、FEN vs 程序化摆盘（数字字符踩坑）、UI 点击用 `BoardMetrics` 正算、asset 用注入 | `test/**`、`lib/**` |
| [`95-build-release.md`](.qoder/rules/95-build-release.md) | `cider bump` + 打包命令、**签名绑定与不可擅改**、敏感文件禁入库、Web 平台限制、依赖两件套 | `pubspec.yaml`、`analysis_options.yaml`、`android/**`、`windows/**`、`web/**`、`.gitignore` |
| [`98-tool-and-assets.md`](.qoder/rules/98-tool-and-assets.md) | `tool/` 与 App 的边界、造谱/产题脚本职责、v2 局面键与离线校验、题号尾部追加不错位、运行时静默回退护栏 | `tool/**`、`assets/**`、`pubspec.yaml` |

## 常用命令速查

```bash
flutter pub get
flutter run -d chrome            # / -d windows / 默认设备
flutter analyze                  # 提交前须零 error / 零 warning
flutter test                     # 全量；或 flutter test test/xxx_test.dart
cider bump patch --bump-build && flutter build apk --release
```

## 规则文件格式（新增时照此写）

```markdown
---
trigger: glob
glob:
  - "lib/core/**"
---

# 标题
正文（中文，写"为什么 / 约束 / 踩过的坑"）
```

- `trigger` 可选值：`always_on`（始终注入）、`glob`（按 glob 生效，**必须配 `glob` 字段**）、`model_decision`（须配非空 `description`）、`manual`（手动引入）。
- `glob` / `paths` 采用 gitignore 风格、相对项目根目录匹配，**只是路由元数据不会注入正文**；`**/*` 会被视为始终生效。
- 生效方式选择建议：跨层通用约定 → `**/*`；层内约定 → 目录 glob；单文件的历史踩坑/判据 → 精确文件 glob。
- 规则文件被 Qoder 持续监视，编辑后下一轮即生效，无需重启。

## 其它

- 功能与玩法的完整说明见 [README.md](README.md)；许可条款见 [LICENSE](LICENSE)。
- 历史遗留：本文件曾存放全部正文，现已迁出。若发现某条约定在规则文件里找不到，优先补进最贴近主题的文件。
