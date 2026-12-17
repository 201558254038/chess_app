---
trigger: glob
glob:
  - "lib/core/**"
---

# `lib/core/` 纯逻辑层约束

## 层内铁律

- **禁止 import 任何 Flutter / Material / Widgets 包**，禁止依赖 `shared_preferences` 等 IO 插件；仅允许 `dart:math`、`dart:convert` 等标准库。
- **禁止读取设置**：`AppSettings` 的任何值都不进 core。规则参数（思考时间、开局库开关、重复禁走阈值、难度档位）由 services 层作为**函数参数/请求对象下行**。
- 所有模块必须可在 `flutter test` 中直接实例化/调用，不依赖运行环境与资源加载。

## 坐标与棋盘约定

- 棋盘 **9 列 × 10 行**；`board.pieces[row][col]`。
- 坐标一律是 `Point<int>` 且 **`(x = 行 row, y = 列 col)`**；`Move` 由 `from` / `to` 两点构成。写几何判据时时刻牢记 x 是行。
- 红方永远先行；`row <= 4` 为黑方半场、`row >= 5` 为红方半场。
- FEN 约定：行序 **`r0 = 黑底 → r9 = 红底`**，字母 `k a b n r c p`（将士象马车炮卒），**大写红、小写黑**；转换只走 `endgame_codec.dart`。
- **双向 FEN 均在此**：`fillBoardFromFen` / `boardFromFen`（盘 ← FEN）与 `boardToFen`（盘 → FEN）；
  `boardToFen` 必须与 `tool/book_lib.dart` 的同名函数**逐字符同源**（同一字母表、同一行序），
  并由 `endgame_test.dart` 直接 import 两者比对钉住（产谱与摆盘导出不允许漂移）。
- QP 杀局谱解码为「红在上」口径，摆盘需 180° 旋转（详见 `tool/qp_lib.dart` 的钉死说明）。

## 自摆局面校验（`position_setup.dart`）

- **摆盘合法性的唯一权威源**：落点约束 `setupCellProblem` 与整盘校验 `validateSetup` 共用同一套判据，
  页面不得另写一套；校验文案（`setupPieceLabel` / `setupSideName`）也在 core 一处生成。
- 口径为「**严格 + 子力上限**」：只允许摆出实战可达的局面。双方各恰好一枚帅/将且在九宫；
  士只落九宫 5 个斜点；象只落己方半场 7 个「田」字点（底线 2 + 中路 3 + 河沿 2）；
  **兵/卒只进不退**（红兵行 0~6、黑卒行 3~9，起点行之后不可达）；
  上限 ≤2 车 2 马 2 象 2 士 2 炮 5 兵；将帅不照面；**行棋方不得已处于被将军**。
- 为什么必须严：下游评估函数按子力价值 + PST 打分，放过实战不可能出现的形状会让 AI 给出
  毫无参考价值的着法（玩家只会觉得引擎抽风），所以宁可开局前拦住。
- **落点集合逐点列举，不用奇偶推算**：(9,0)/(9,8) 同为偶列却并非象可落点，推算会误判；
  落点集用 `Set<int>`（行*9+列，`setupCellIndex`）而不用 `Set<Point>`——`Point` 重写了 `==`，不能进 `const` 集合。
- 照面、被将军、困毙三项**直接调 `ChessBoard` 的权威规则**（`areKingsFacingEachOther` / `isKingInCheck` /
  `isCheckmated`），不在本文件重写几何；故调用方必须传入**真实在用的 board 实例**（摆盘页就地改 `pieces`）。
- `error` 与 `warning` 分级：拦开局的是 `error`；「开局即无路可走」「单边除将帅外无子」属 `warning`，
  不拦（用户可能就想摆个一步成杀的演示盘）。

## 记谱约定

- 引擎与存储层用 **ICCS 坐标**（如 `b2e2`）。
- 面向用户展示必须经 `move_notation.dart` 转成**中文纵线记谱**：红用中文数字、黑用阿拉伯数字，同纵线同名同色子自动「前/后」消歧。
- **复盘记谱必须在"走子前局面"捕获**（`move_analyzer.dart` 第一循环 `makeMove` 之前），否则记出的着法错位。

## 暗棋（`GameMode.dark`）规则口径

- 未翻面暗子的走法与阵营**必须**走 `piece.getEffectiveType(mode)` / `piece.getEffectiveColor(mode, row)`，**禁止直接读 `type` / `color`**。
- 普通模式专用逻辑（如 `mate_pattern.dart` 识别器）可直接读 `type` / `color`，但必须确保调用路径不经过暗棋（暗棋终局走 `_checkDarkGameOver`）。
- 随机初始布局必须固化进快照，保证回放/续局棋面与原局完全一致。

## 重复局面与长捉裁断（`chess_board.dart`）

- 采用**方案 A**：重复禁走豁免范围包含「被将军方应将」与「**正在躲捉的子**」（被单方长捉时的被捉方）。
- **互捉不豁免**：双方可互相吃子时维持双方禁走，掏空后按「不变作和」裁断。
- **长捉犯方不享受豁免**（如红炮长捉黑车），须承担变着压力，否则面临禁走或作和。
- 同形禁走把**未被将的行棋方**掏空且禁集全为非将着时判和；禁集含将着则判负——`repetitionOutcome` 掏空即裁，**无兜底放行**。
- 连续 **60 半步**无吃子自动判和。
- **玩家侧禁走过滤与 AI 侧同规**，禁止两套标准。
- 长将键为复合键（局面 × 行方 + 将军标志），跨 Isolate 快照传输；根节点硬禁第 N 次同形照将着（阈值可配：4/3/关闭）。

## AI 引擎（`chess_ai.dart`）

- 搜索骨架固定：Alpha-Beta + 迭代加深 + Zobrist **48 位加性哈希**置换表（跨端一致，Web/原生通用）+ quiescence 静态搜索 + PV/MVV-LVA/Killer/History 走法排序 + 硬性限时。
- 超时采用**最后一个算完的深度**的结果，不得返回未完成搜索的部分结果。
- 难度档位（简单 2 层 / 中等 4 层 / 困难 6 层）与开局库门控绑定：简单不开库、中等仅前 4 整步、困难全库。
- 开局库着法出手前必须过**子色 + 合法着双重复核**；库缺失/版本不符/数据损坏一律静默回退正常搜索；`hashVersion` 漂移自动整本作废。

## 复盘分析算法（`move_analyzer.dart`）

- 固定采用**单方损失法**：`loss = score[i] + score[i+1]`（零和换算），相邻步复用中间局面同一次搜索，**N 步只做 N+1 次搜索**（不得退化为 2N 次）。
- 分档六级：最佳 / 优 / 良 / 小差 / 失误 / 大漏；并汇总双方准确率（封顶平均损失经验映射）与各评级失误分布。
- 引擎状态必须独立，**不与走棋 AI 串扰**；对外暴露 `ChessAI.analyzePosition` 的 `bestScore` 供损失换算。
