import java.util.Base64

group = "dev.anttila.anttila_updater"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.0"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

// The store the app is being built for, from its --dart-define=APP_STORE=...
// (Flutter hands every define to Gradle, base64 encoded, in "dart-defines").
// Empty for the builds on anttila.dev.
val appStore: String =
    (findProperty("dart-defines") as String?)
        ?.split(",")
        ?.mapNotNull { runCatching { String(Base64.getDecoder().decode(it)) }.getOrNull() }
        ?.lastOrNull { it.startsWith("APP_STORE=") }
        ?.substringAfter("=")
        ?.trim()
        ?.lowercase()
        ?: ""

android {
    namespace = "dev.anttila.anttila_updater"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
            // Google Play updates the app itself: its build leaves out the
            // permission to install packages, which Play doesn't allow for
            // self-updates.
            if (appStore == "play") {
                manifest.srcFile("src/play/AndroidManifest.xml")
            }
        }
    }

    defaultConfig {
        minSdk = 24
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // FileProvider, which shares the downloaded APK with the install screen.
    implementation("androidx.core:core:1.13.1")
}
