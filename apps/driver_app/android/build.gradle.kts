plugins {
    id("com.android.application") version "8.9.1" apply false
    kotlin("android") version "2.1.21" apply false
    id("com.google.gms.google-services") version "4.4.2" apply false
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
    plugins.withId("com.android.application") {
        extensions.configure<com.android.build.gradle.BaseExtension>("android") {
            ndkVersion = "27.0.12077973"
        }
    }
    plugins.withId("com.android.library") {
        extensions.configure<com.android.build.gradle.BaseExtension>("android") {
            ndkVersion = "27.0.12077973"
        }
    }
    // Force kotlin-stdlib to a single version across all subprojects.
    // android-maps-utils:4.1.0 (pulled by google_maps_flutter_android) ships kotlin-stdlib:2.3.10
    // which is incompatible with the KGP 2.1.x compiler. Pinning to 2.1.21 fixes this.
    configurations.all {
        resolutionStrategy {
            force("org.jetbrains.kotlin:kotlin-stdlib:2.1.21")
            force("org.jetbrains.kotlin:kotlin-stdlib-jdk7:2.1.21")
            force("org.jetbrains.kotlin:kotlin-stdlib-jdk8:2.1.21")
            force("org.jetbrains.kotlin:kotlin-stdlib-common:2.1.21")
        }
    }
    
    // Bypass metadata version check for dependencies compiled with newer Kotlin versions
    tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
        kotlinOptions.freeCompilerArgs += listOf("-Xskip-metadata-version-check")
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
