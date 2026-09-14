plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.chess_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.chess_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
    // 自动重命名输出的 APK 文件名，带上版本号
    // AGP 9.x 移除了 VariantOutput.outputFileName，通过 task doLast 在打包后重命名
    applicationVariants.all {
        val vName = versionName
        val vCode = versionCode
        val bType = buildType.name
        val variantName = name
        val capName = variantName.replaceFirstChar { it.uppercase() }

        tasks.named("assemble$capName").configure {
            doLast {
                val apkDir = project.layout.buildDirectory.dir("outputs/apk/$variantName").get().asFile
                if (apkDir.exists()) {
                    apkDir.listFiles()?.filter {
                        it.name.endsWith(".apk") && !it.name.startsWith("chess_app-")
                    }?.forEach { apk ->
                        val newName = "chess_app-v${vName}+${vCode}-${bType}.apk"
                        apk.renameTo(File(apk.parentFile, newName))
                    }
                }
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}