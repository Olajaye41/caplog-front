import org.gradle.api.initialization.resolve.RepositoriesMode

pluginManagement {
    val flutterSdkPath = run {
        val properties = java.util.Properties()
        val localPropertiesFile = file("local.properties")
        require(localPropertiesFile.exists()) { "local.properties missing. It must contain flutter.sdk and sdk.dir." }
        localPropertiesFile.inputStream().use { properties.load(it) }
        properties.getProperty("flutter.sdk") ?: error("flutter.sdk not set in local.properties")
    }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        gradlePluginPortal()
        google()
        mavenCentral()
        maven(url = uri("$flutterSdkPath/bin/cache/artifacts/engine/android"))
        maven(url = uri("https://download.shorebird.dev/maven"))
        maven(url = uri("https://download.shorebird.dev/download.flutter.io"))
        maven(url = uri("https://download.shorebird.dev/flutter_infra_release"))
        maven(url = uri("https://storage.googleapis.com/download.flutter.io"))
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.PREFER_SETTINGS)

    val flutterSdkPath = run {
        val properties = java.util.Properties()
        val localPropertiesFile = file("local.properties")
        require(localPropertiesFile.exists()) { "local.properties missing. It must contain flutter.sdk and sdk.dir." }
        localPropertiesFile.inputStream().use { properties.load(it) }
        properties.getProperty("flutter.sdk") ?: error("flutter.sdk not set in local.properties")
    }

    repositories {
        google()
        mavenCentral()
        maven(url = uri("$flutterSdkPath/bin/cache/artifacts/engine/android"))
        maven(url = uri("https://download.shorebird.dev/maven"))
        maven(url = uri("https://download.shorebird.dev/download.flutter.io"))
        maven(url = uri("https://download.shorebird.dev/flutter_infra_release"))
        maven(url = uri("https://storage.googleapis.com/download.flutter.io"))
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "8.9.1" apply false
    id("org.jetbrains.kotlin.android") version "2.1.21" apply false
    id("dev.flutter.flutter-gradle-plugin") version "1.0.0" apply false
}

rootProject.name = "driver_app"
include(":app")
