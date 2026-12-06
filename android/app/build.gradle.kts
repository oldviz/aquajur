plugins {
    id("com.android.application")
    // УДАЛЕНО: id("kotlin-android") или org.jetbrains.kotlin.android
    // Теперь Kotlin подключается автоматически благодаря builtInKotlin=true
    
    id("dev.flutter.flutter-gradle-plugin")
}

import java.util.Properties
import java.io.FileInputStream

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.example.aquarium_journal"
    // flutter_local_notifications 23 требует compileSdk 37.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications использует java.time на старых Android.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // УДАЛЕН блок kotlinOptions { ... }
    // Он больше не поддерживается в KGP 2.2+ и вызывает ошибку компиляции скрипта

    defaultConfig {
        applicationId = "com.example.aquarium_journal"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String?
                keyPassword = keystoreProperties["keyPassword"] as String?
                storeFile = keystoreProperties["storeFile"]?.let { file(it) }
                storePassword = keystoreProperties["storePassword"] as String?
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            // Для стабильности сборки можно оставить R8 выключенным, 
            // если есть проблемы с proguard файлами
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

// НОВЫЙ СПОСОБ НАСТРОЙКИ JVM TARGET ДЛЯ BUILT-IN KOTLIN
// Этот блок находится ВНЕ блока android {}
kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}