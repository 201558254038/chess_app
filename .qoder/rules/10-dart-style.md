---
trigger: glob
glob:
  - "lib/**/*.dart"
  - "test/**/*.dart"
---

# Dart 编码规范

## Lint 与格式化

- 启用 `analysis_options.yaml` 的 `package:flutter_lints/flutter.yaml`；提交前必须 `flutter analyze` **零 error / 零 warning**。
- `analysis_options.yaml` 已排除分析：`build/**`、`android/**`、`web/**`、`windows/**`——不要往这些目录写 Dart 业务代码。
- 个别 lint 用 `// ignore: rule_name`（单行）或 `// ignore_for_file: rule_name`（整文件）抑制，**必须紧邻写明原因**；禁止无理由大面积关闭规则。

## 命名

- 类 / 枚举成员用 `PascalCase` / `lowerCamelCase`；文件名 `snake_case.dart`；私有成员统一 `_` 前缀。
- 仅供内部使用的工具类采用私有构造，例：`MatePatternRecognizer._()`。
- **中文语境标识符用拼音**（`baJiaoMa`、`woCaoMa`、`tieMenShuan`、`duiMianXiao`、`menSha`）。
- 布尔用 `isXxx` / `hasXxx`；派生语义用 getter（如 `GameRecord.resultLabel`）。

## 标识符与展示文案解耦（重要）

- 枚举**成员名保留拼音标识，对外文案走 `label` 字段**，两者允许不同：
  `menSha('闷宫')`、`duiMianXiao('对面笑')`。
  → **改文案不得改成员名**，落库/流转一律用成员名（如杀法名经 `GameRecord.reason` 流转）。

## 注释

- **注释一律中文**，写"为什么 / 设计约束 / 踩过的坑"，不写逐行直译。
- 每个 Dart 文件顶部用 `//` 块注释说明模块职责与关键约束；对外公开的类型/方法用 `///` 文档注释（含参数语义）。
- 复杂判据（杀型几何条件、重复局面裁断、坐标换算）必须在代码旁写清几何/规则含义与边界条件。
- 棋子汉字保持传统红黑区分：帥/將、仕/士、相/象、碼/馬、俥/車、砲/炮、兵/卒。

## 结构习惯

- 规则/算法写成**可单测的纯函数或静态方法**，避免隐藏 IO 与全局状态（便于 `test/` 直接回归）。
- 常量集中定义并命名（如 `kSandboxExitMs`），不要散落魔法数字。
- 引擎内核常量（评估权重、PST）**刻意不进设置体系**，防误调导致棋力崩坏；试验性评估项须有独立开关，A/B 未过门槛（如胜率 <53%）保持默认关闭。
