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
    namespace = "com.passenger.caplog"
    compileSdk = 36
    compileSdkVersion(36)

    ndkVersion = "27.0.12077973"

    defaultConfig {
        applicationId = "com.passenger.caplog"
        minSdk = 26
        targetSdk = 36
        versionCode = flutterVersionCode
        versionName = flutterVersionName
        manifestPlaceholders["googleMapsApiKey"] = googleMapsApiKey
        // Keep ABI filters empty when using splits to avoid conflicts.
        ndk {
            abiFilters.clear()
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

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
        // Required for flutter_local_notifications on older Android APIs.
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = "1.8"
    }

    buildFeatures {
        viewBinding = true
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
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

flutter {
    source = "../.."
}

// Force all transitive kotlin-stdlib deps to a known version compatible with KGP 2.1.21.
// Without this, android-maps-utils:4.1.0 pulls kotlin-stdlib:2.3.10 (metadata 2.3.0)
// which cannot be read by the 2.1.x compiler.
configurations.all {
    resolutionStrategy {
        force("org.jetbrains.kotlin:kotlin-stdlib:2.1.21")
        force("org.jetbrains.kotlin:kotlin-stdlib-jdk7:2.1.21")
        force("org.jetbrains.kotlin:kotlin-stdlib-jdk8:2.1.21")
        force("org.jetbrains.kotlin:kotlin-stdlib-common:2.1.21")
    }
}

dependencies {
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.window:window:1.3.0")
    implementation("androidx.window:window-java:1.3.0")
    implementation(platform("com.google.firebase:firebase-bom:33.3.0"))
    implementation("com.google.firebase:firebase-messaging-ktx:24.0.1")
    implementation("org.slf4j:slf4j-simple:1.7.36")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
