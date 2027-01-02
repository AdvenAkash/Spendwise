import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyFile = rootProject.file("key.properties")
val releaseKeys = Properties().apply {
    if (keyFile.isFile) keyFile.inputStream().use { load(it) }
}
val preview = providers.gradleProperty("spendwisePreview").orNull == "true" || System.getenv("SPENDWISE_PREVIEW") == "1"
val largeLedger = providers.gradleProperty("target").orNull
    ?.replace('\\', '/')?.endsWith("test_driver/large_ledger.dart") == true

android {
    namespace = "app.spendwise.spendwise"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.spendwise.spendwise"
        manifestPlaceholders["appLabel"] = "Spendwise"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keyFile.isFile) {
                storeFile = rootProject.file(releaseKeys.getProperty("storeFile"))
                storePassword = releaseKeys.getProperty("storePassword")
                keyAlias = releaseKeys.getProperty("keyAlias")
                keyPassword = releaseKeys.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            if (largeLedger) {
                applicationIdSuffix = ".qa"
                manifestPlaceholders["appLabel"] = "Spendwise QA"
            } else if (preview) {
                applicationIdSuffix = ".preview"
                manifestPlaceholders["appLabel"] = "Spendwise Preview"
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    implementation("androidx.biometric:biometric:1.1.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}
