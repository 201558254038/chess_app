# 中国象棋 (Chinese Chess - Xiangqi)

一个基于 Flutter 开发的中国象棋游戏应用，支持人机对战模式。

## ✨ 功能特性

- 🎮 **完整象棋规则**：实现所有棋子的标准走法规则
  - 帅/将（King）
  - 仕/士（Advisor）
  - 相/象（Elephant）
  - 傌/马（Knight）- 含蹩马腿规则
  - 俥/车（Rook）
  - 砲/炮（Cannon）- 含翻山规则
  - 兵/卒（Pawn）- 含过河规则

- 🤖 **AI 对手**：基于 Minimax 算法的智能 AI
  - 可调节搜索深度（默认深度2）
  - 棋子价值评估系统
  - 位置价值评估（兵卒过河加分）

- 🎨 **精美界面**：
  - 标准 9×10 棋盘布局
  - 传统中国象棋棋子显示（红黑双方）
  - 选中高亮和可移动位置提示
  - 棕色主题配色

- 🏆 **游戏功能**：
  - 红方先手，玩家执红
  - 黑方由 AI 控制
  - 实时胜负判定
  - 游戏结束弹窗提示

## 🛠️ 技术栈

- **框架**: Flutter (Dart)
- **SDK**: ^3.13.3
- **平台支持**:
  - Android
  - Web
  - Windows

## 📁 项目结构

```
lib/
├── main.dart          # 应用入口和主界面
├── chess_model.dart   # 棋子数据模型（棋子类型、颜色、移动）
├── chess_board.dart   # 棋盘逻辑（初始化、走法验证、规则判断）
├── chess_ai.dart      # AI 算法（局面评估、最佳走法搜索）
└── board_painter.dart # 棋盘绘制组件
```

## 🚀 快速开始

### 环境要求

- Flutter SDK >= 3.13.3
- Dart SDK >= 3.0.0

### 安装依赖

```bash
flutter pub get
```

### 运行项目

```bash
# 运行在默认设备
flutter run

# 指定平台运行
flutter run -d chrome     # Web
flutter run -d windows    # Windows
flutter run              # Android（需连接设备或模拟器）
```

### 打包apk

```bash
cider bump patch --bump-build && flutter build apk --release
```

## 🎯 游戏玩法

1. **开始游戏**：红方（玩家）先行
2. **选择棋子**：点击己方棋子选中（高亮显示）
3. **移动棋子**：点击合法位置移动棋子
4. **AI 回合**：黑方（AI）自动走棋
5. **胜利条件**：吃掉对方帅/将即为获胜

## 📊 AI 算法说明

本项目使用 **Minimax 算法** 实现 AI 对手：

- **评估函数**：基于棋子价值和位置评分
- **搜索深度**：默认 2 层（可调整）
- **棋子价值**：
  - 帅/将: 10000
  - 车: 90
  - 炮: 45
  - 马: 40
  - 相/象: 20
  - 仕/士: 20
  - 兵/卒: 10（过河+10）

## 🔧 开发计划

- [ ] 增加难度选择（简单/中等/困难）
- [ ] 添加悔棋功能
- [ ] 实现双人对战模式
- [ ] 添加走法历史记录
- [ ] 支持存档和读档
- [ ] 添加音效和动画
- [ ] 实现联机对战

## 📄 许可证

MIT License

## 👨‍💻 作者

Chess App Development Team