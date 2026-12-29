import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release-подпись: android/key.properties + keystore (не коммитятся).
// Если файла нет — release собирается с отладочным ключом (для локальной проверки).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "ru.okiok.okiok_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ru.okiok.mobile"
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
        // RuStore Push: ID проекта из RuStore Console (android/gradle.properties).
        manifestPlaceholders["rustorePushProjectId"] =
            (project.findProperty("rustorePushProjectId") as String?) ?: ""
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                // Максимальная совместимость с OEM-установщиками Android:
                // v1 (JAR) + v2 + v3. Только v2 часть устройств/ROM отклоняет
                // как «пакет недействителен или повреждён».
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
                enableV4Signing = false
            }
        }
    }

    buildTypes {
        release {
            // Debug-подпись оставлена только для конфигурации: если запрошена
            // release-сборка без keystore, задача ниже упадёт с ошибкой.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

// Release нельзя молча подписывать debug-ключом: такой артефакт либо
// отклонят в RuStore, либо он навсегда «застрянет» с отладочной подписью.
if (!hasReleaseKeystore) {
    gradle.taskGraph.whenReady {
        val releaseTask = allTasks.any {
            (it.name.startsWith("assemble") || it.name.startsWith("bundle")) && it.name.contains("Release")
        }
        if (releaseTask) {
            throw GradleException(
                "Release keystore не найден: создайте android/key.properties и android/app/okiok-release.jks"
            )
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
