import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 1. 读取 key.properties 签名配置 (Kotlin DSL 写法)
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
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

    // 2. signingConfigs 必须写在 buildTypes 之前！
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            // 3. 使用 Kotlin 赋值语法引用上面创建的 release 签名
            signingConfig = signingConfigs.getByName("release")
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
