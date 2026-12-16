---
trigger: glob
glob:
  - "pubspec.yaml"
  - "analysis_options.yaml"
  - "android/**"
  - "windows/**"
  - "web/**"
  - ".gitignore"
---

# 构建、签名与发布

## 常用命令

```bash
flutter pub get

flutter run                # 默认设备（Android 需连设备或模拟器）
flutter run -d chrome      # Web
flutter run -d windows     # Windows

# 发布打包：先升版本再打包
cider bump patch --bump-build && flutter build apk --release
cider bump patch --bump-build && flutter build apk --profile
```

- 版本段位：`cider bump patch` 改末段（1.0.32 → 1.0.33）、`minor` 改中段（→ 1.1.0）、`major` 改首段（→ 2.0.0）。
- **发布必须同时 bump build 号**（`--bump-build`），否则覆盖安装不生效于测试端。
- 版本号唯一来源是 `pubspec.yaml` 的 `version`。

## 正式签名（覆盖安装的前提）

- `android/app/build.gradle.kts` 已读取 `android/key.properties`，在 `signingConfigs { create("release") }` 绑定签名，
  并在 `buildTypes { release { signingConfig = ... } }` 应用。
  ⚠️ **`signingConfigs` 必须声明在 `buildTypes` 之前**，顺序不可颠倒。
- 密钥别名 `chess_key`；密钥库 `~/chess_app_key.jks`；`key.properties` 含四项：`storePassword` / `keyPassword` / `keyAlias` / `storeFile`。
- `storeFile` 用**绝对路径**；换机后密钥放到哪就写哪。
- 打包后校验（输出指纹应与证书一致）：

```bash
keytool -printcert -jarfile build/app/outputs/flutter-apk/app-release.apk
```

## 红线

- **Android 按签名证书识别「同一应用」**：签名一变（换机、误删密钥、回退默认 debug 签名）就无法覆盖安装，只能卸载重装并**丢用户数据**。
  → **任何改动签名的操作必须先征得用户明确同意。**
- `android/.gitignore` 已忽略 `key.properties`、`**/*.jks`、`**/*.keystore`——它们**不在仓库里**。
  **禁止**把这些文件或其密码提交入库、写进文档/注释/日志/长期记忆。
- 密钥三件套（`.jks` 本体、两个密码、`key.properties`）由用户离线双备份；仓库只保存「怎么用」的代码与 README 说明。
- 首次/丢失后重建密钥：`keytool -genkey -v -keystore ~/chess_app_key.jks -keyalg RSA -keysize 2048 -validity 10000 -alias chess_key`
  （`-validity 10000` ≈ 27 年；到期须用同一证书续期）。

## 平台注意

- **Web 端不支持 `dart:isolate`**，后台搜索/复盘必须降级主线程（见 `50-services-isolate.md`）；Web 比原生慢约 5~10 倍，AI 深度仅供参考。
- `analysis_options.yaml` 排除 `build/**`、`android/**`、`web/**`、`windows/**` 的 Dart 分析；平台目录里只放平台工程文件，不放业务逻辑。
- 依赖尽量保持 `audioplayers` + `shared_preferences` 两件套；新增依赖须先说明理由并取得用户同意。
