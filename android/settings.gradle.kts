pluginManagement {
    val flutterSdkPath = run {
        val properties = java.util.Properties()
        file("local.properties").inputStream().use { properties.load(it) }
        val flutterSdkPath = properties.getProperty("flutter.sdk")
        require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
        flutterSdkPath
    }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    
    // Версия AGP 9.1.0 (или 9.0.1, но 9.1.0 стабильнее с новыми плагинами)
    id("com.android.application") version "9.3.1" apply false 
    
    // КРИТИЧЕСКИ ВАЖНО: Не удаляйте эту строку! 
    // Даже при builtInKotlin=true, она задает версию компилятора в classpath.
    // Без нее AGP использует дефолтную 2.2.10, которая ниже минимума Flutter (2.2.20).
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
}

include(":app")