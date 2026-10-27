plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.spiritual.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    signingConfigs {
        create("release") {
            // Keystore file placed at android/app/sks-release-key.jks
            storeFile = file("sks-release-key.jks")
            storePassword = "jaigurudev"   // ← replace with your actual password
            keyAlias = "sks"
            keyPassword = "jaigurudev"     // ← same password (you pressed Enter)
        }
    }

    defaultConfig {
        applicationId = "com.spiritual.app"
        // minSdk is pinned to 26 (not flutter.minSdkVersion, which defaults to 24)
        // because cometchat_calls_sdk — pulled in transitively, unconditionally,
        // by cometchat_chat_uikit even though no calling UI is used — hardcodes
        // minSdkVersion 26 across its entire v5 release line. This drops
        // Android 7.0/7.1 (API 24-25) install/update support app-wide.
        // See .agents/tasks/cometchat-messaging/COMETCHAT_SETUP.md for details;
        // this tradeoff is user-accepted (sign-off item 1).
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
    // FCM is required by OneSignal for push notifications on Android
    implementation("com.google.firebase:firebase-messaging")
}
