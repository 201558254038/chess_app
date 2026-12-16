---
trigger: glob
glob:
  - "lib/services/**"
  - "lib/widgets/analysis_dialog.dart"
  - "lib/widgets/ai_log_sheet.dart"
---

# 服务层与后台 Isolate 规范

## 后台计算（Isolate）统一范式

新增任何后台计算服务，必须对齐 `services/ai_engine_service.dart` 的范式：

- **顶层入口函数 + `kIsWeb` 回退**（Isolate 入口不能是闭包/实例方法）。
- 需要**流式进度**时用 `Isolate.spawn` + `ReceivePort`，而非 `Isolate.run`。
- **降级不可缺**：
  - Web 端不支持 `dart:isolate` → 自动降级主线程**逐帧让出**；
  - Isolate 启动失败或看门狗超时 → 改走主线程路径。
  → 目标是功能**永不静默失败**。
- **取消必须做全三件事**：`isolate.kill()` + **`rp.close()` 关闭 ReceivePort** + 停止看门狗。
  ⚠️ 只 kill 不关端口 → 端口泄漏、isolate 组无法回收；成功 / 失败 / 取消**所有退出分支**都要确保端口关闭。
- UI 侧（如 `analysis_dialog.dart`）必须在 `dispose()` 中调用取消，弹窗关闭即回收算力。
- 主线程降级路径**无法取消**，这是已接受的技术权衡；但后台路径必须完全释放。
- 新增后台分析服务时，需在 `analysis_dialog.dart` 集成入口（如 `runGameAnalysis`）并实现 `dispose()` 取消逻辑。

## 各服务职责

| 服务 | 职责 | 关键约束 |
|---|---|---|
| `ai_engine_service.dart` | 后台搜索、难度参数映射、思考倍率/开局库/禁走阈值接入、跨端兼容与降级（**支招同样走此入口**） | 设置值在此读取并下行给 core |
| `analysis_service.dart` | 后台复盘分析（`Isolate.spawn` + 端口流式进度） | 见上 Isolate 范式 |
| `game_record_service.dart` | 对局记录 JSON 单键整表持久化、60 局 FIFO、存档位覆盖、版本监听驱动列表刷新 | 格式向后兼容见 `80-persistence.md` |
| `settings_service.dart` | `AppSettings` 单例（`shared_preferences` 持久化） | **加载失败静默回退默认值** |
| `backup_service.dart` | 全 prefs 键「类型标记 JSON」剪贴板往返，导入后刷新各内存服务 | **非法文本零写盘** |
| `opening_book_service.dart` | 开局库 asset 加载 | 失败置空并回退正常搜索 |
| `endgame_service.dart` | 残局题集 asset 加载与通关进度持久化 | 分类登记 / 题集取读 / 首个未通关 |
| `sound_service.dart` | 音效（受设置页总开关控制） | **静态播放器不随页面销毁**，被销毁后惰性重建防跨局哑火 |
| `ai_log.dart` | 应用内 AI 日志缓冲 | 日志面板仅 debug / profile 构建显示 |

## 设置项接入约定

- **所有功能开关/参数统一放设置页（`AppSettings`）作为全局默认值管理，不放开局选择界面。**
- 新增设置项必须满足：默认值 **= 历史行为**（不改设置则与旧版本完全一致）+ 加载失败静默回退。
- 生效时机分三类，实现时明确归类：
  - 即时生效：音效开关、评估条默认展开；
  - 开局定格、局中不改：棋钟、难度、执子；
  - 从 AI 下一手生效：思考时间倍率（0.5×/1×/2×，下限 100ms、封顶 20 秒）、开局库总闸、重复禁走阈值（且对红黑双方一致）。
- **引擎内核常量（评估权重、PST）刻意不进设置体系**，防误调导致棋力崩坏。

## 资源与跨局状态

- 音效 `AudioPlayer` 全局静态复用，**禁止在页面 `dispose()` 中销毁**。
- 任何"进入某模式 → 退出"的功能，退出时必须把状态完整还原到进入前，不留残留（防跨局串扰）。
