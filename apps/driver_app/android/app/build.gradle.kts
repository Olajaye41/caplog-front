import java.util.Properties
import java.io.FileInputStream
import java.util.regex.Pattern

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services") apply false
}

val googleServicesFiles = listOf(
    file("google-services.json"),
    file("src/debug/google-services.json"),
    file("src/release/google-services.json"),
)
if (googleServicesFiles.any { it.exists() }) {
    apply(plugin = "com.google.gms.google-services")
} else {
    logger.warn("google-services.json not found; skipping Google Services Gradle plugin.")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    localPropertiesFile.inputStream().use { localProperties.load(it) }
}

val flutterVersionCode = localProperties.getProperty("flutter.versionCode")?.toInt() ?: 1
val flutterVersionName = localProperties.getProperty("flutter.versionName") ?: "1.0.0"
fun loadEnvValue(name: String): String? {
    val envFile = rootProject.file("../.env")
    if (!envFile.exists()) return null
    val pattern = Pattern.compile("^${Pattern.quote(name)}\\s*=\\s*(.*)$")
    for (rawLine in envFile.readLines()) {
        val line = rawLine.trim()
        if (line.isEmpty() || line.startsWith("#")) continue
        val match = pattern.matcher(line)
        if (match.matches()) {
            return match.group(1).trim().trim('"')
        }
    }
    return null
}

val googleMapsApiKey = localProperties.getProperty("GOOGLE_MAPS_API_KEY")
    ?: System.getenv("GOOGLE_MAPS_API_KEY")
    ?: loadEnvValue("GOOGLE_MAPS_API_KEY")
    ?: ""

android {
    namespace = "com.driver.caplog"
    compileSdk = 36
    compileSdkVersion(36)

    ndkVersion = "27.0.12077973"

    defaultConfig {
        applicationId = "com.driver.caplog"
        minSdk = 27
        targetSdk = 36
        versionCode = flutterVersionCode
        versionName = flutterVersionName
        manifestPlaceholders["googleMapsApiKey"] = googleMapsApiKey
        
        // ABI splits handle per-ABI filtering; avoid ndk abiFilters conflicts.
        // ndk {
        //     abiFilters.clear()
        // }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
        // Required for flutter_local_notifications on older Android APIs.
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = "1.8"
    }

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
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    /*
    splits {
        abi {
            isEnable = true
            reset()
            include("arm64-v8a", "armeabi-v7a", "x86_64")
            isUniversalApk = false
        }
    }
    */
}

flutter {
    source = "../.."
}

configurations.all {
    resolutionStrategy {
        force("androidx.activity:activity:1.9.0")
        force("androidx.activity:activity-ktx:1.9.0")
    }
}

dependencies {
    implementation(platform("com.google.firebase:firebase-bom:33.3.0"))
    implementation("com.google.firebase:firebase-messaging-ktx:24.0.1")
    implementation("org.slf4j:slf4j-simple:1.7.36")
    // Incompatible monolithic library removed
    implementation("com.google.android.play:feature-delivery:2.1.0")
    implementation("com.google.android.play:review:2.0.1")
    implementation("com.google.android.play:app-update:2.1.0")
    implementation("com.google.android.play:asset-delivery:2.2.2")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
