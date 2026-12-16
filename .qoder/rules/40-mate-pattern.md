---
trigger: glob
glob:
  - "lib/core/mate_pattern.dart"
  - "lib/pages/game_page.dart"
  - "test/mate_pattern_test.dart"
---

# 终局杀型识别（`mate_pattern.dart`）细则

## 定位与调用前提

- **纯只读几何启发式**：绝不修改棋盘状态；只在**已知胜/负方**且败方 `ChessBoard.isCheckmated == true` 的终局盘上调用。
- 入口签名：`MatePatternRecognizer.recognize(board, winner, loser, {Move? lastMove})`。
- 仅服务**普通模式**；暗棋自曝走 `_checkDarkGameOver`，不经此路径，故内部直接取 `piece.color / piece.type` 不做 effective 换算。

## 判定顺序：从特殊到一般短路（顺序不可随意调整）

```
未被将军 → 困毙(kunBi)
① 铁门栓 tieMenShuan   胜方帅与将同列 + 同列有炮镇中 + 车封将门（同行/同列/|Δc|≤1）+ 致杀之子须为车或炮
② 天地炮 tianDiPao     一炮与将同列（镇中）+ 另一炮与将同行（沉底），且至少一门炮实质照将
③ 炮照将（该炮即致杀之子）→ 按炮架细分：马后炮 maHouPao（架为马且非贴身士象架）/ 重炮 chongPao（架为炮）
④ 马定身（存在不将军的胜方马控制将的九宫空格邻格且败方 getSafeLegalMoves 为空，致杀之子非马）
   → 八角马 baJiaoMa / 卧槽马 woCaoMa / 列马车 lieMaChe（见下）
⑤ 双车错 shuangCheCuo  ≥2 车 且 致杀之子为车照将 且 同列无实质参与的炮
⑥ 闷宫 menSha          将 ≥1 邻格被己方子塞住 + 自身无路 + 无马定身
⑦ 回落 generic（文案「绝杀」）
```

- **判不准就回落通用「绝杀」，绝不允许误标具名杀法**——调用方据此保留原文案。

## 三条防误判机制（新增杀型必须遵守）

1. **致杀之子绑定**：必须用 `lastMove` 校验"命名所依据的那颗子就是致杀之子"（致杀子与将军子绑定），避免多子场景蹭标。
2. **炮必要性验证**：涉及中炮的杀型必须验证炮与将之间**隔子数 ≤ 1**（火力线可达），即 `_countBetween(board, cannonRow, king.y) <= 1`，避免"死炮"参与命名。
3. **几何短路**：更特殊的杀型先判，后置项不得抢占已有更具体命名。

## 八角马 / 卧槽马 / 列马车 的区分口径

- **八角马**：马位于败方**九宫内**（占据士角位）且控制将门 —— 强调马的定身角色。
- **卧槽马**：马位于九宫**外**经典肋外/象眼位，满足 `|dc| == 2` 且 `|dr| ∈ {1, 2}` —— 强调马的落位特征。
- **列马车**：马已过河且控住将的逃路，但**不在**标准八角位/卧槽位，且**致杀之子为车照将**（尤其车与马同列 `to.y == knightC` 穿透）—— 强调车马协同的动态封锁。
- 此「九宫内外」口径**取代**早期仅用 `(c - king.y).abs() == 1` 的简单区分，勿回退。

## 历史踩坑（禁止重犯）

- ❌ **白脸将不能用"将帅同列"作判据**——同列有遮挡时帅根本没在将军。曾因此把"沉底炮借塞心士成杀"误判为白脸将。
- ✅ **对面笑（duiMianXiao）只走 `game_page` 的将帅照面违规分支**（`_checkGameOver` step2），reason 写死「"对面笑"照面!」；绝杀支路（step3 经 `_mateReason`）**不做**照面判定。
- 具名杀法只在**绝杀/困毙**两条支路生效，结果名写入 `GameRecord.reason` 流转历史/回放，**零 schema 改动**。

## 回归测试要求（`test/mate_pattern_test.dart`）

- **判卷三段式**：① 先用规则层断言题面自洽（`isKingInCheck` / `isCheckmated`），题目本身错了先在这里暴露；② 再断言 `recognize` 命中预期杀法；③ 显式传入 `lastMove` 校验致杀归属。
- 摆盘：简单杀型用 `boardFromFen`；**马定身 / 铁门栓 / 天地炮用程序化摆盘**（`_blank()` + `_put()`），因这些几何 FEN 难表达；须保证败方仅光杆将或其子被牵制，`isCheckmated == true` 才成立。
- 新增/调整杀型判据时必须补对应用例，并保持既有用例全绿（当前 11 例，含「复现用户棋谱终局判闷宫」）。
