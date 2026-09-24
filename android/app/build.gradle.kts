import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing — reads credentials from android/key.properties (git-ignored).
// If the file is absent (e.g. a dev machine without the keystore) we fall back
// to debug signing so `flutter run --release` still works locally. A Play Store
// build REQUIRES key.properties + the keystore to be present.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.veltrionnexus.core"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.veltrionnexus.core"
        // Android 12 and up. Was 28 (Android 9, 2018).
        //
        // This is a DISTRIBUTION decision, not a technical one — nothing in
        // the app needed 31. It keeps the build off hardware old enough that
        // the camera analysis, the ML Kit pose detection and the health sync
        // all behave unpredictably on it, and those are the three features
        // hardest to support remotely when a gym owner reports "it doesn't
        // work".
        //
        // 31 covers roughly nine in ten Android phones in use. 34 was the
        // alternative and was rejected: it would refuse to install on a phone
        // bought in 2022, which is an ordinary phone for a gym member here.
        minSdk = 31
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (hasReleaseKeystore) {
                keyAlias = keystoreProperties["keyAlias"] as String?
                keyPassword = keystoreProperties["keyPassword"] as String?
                storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
                storePassword = keystoreProperties["storePassword"] as String?
            }
        }
    }

    buildTypes {
        release {
            // Real release keystore when available; debug fallback only for
            // local `flutter run --release` on machines without key.properties.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // NOTE: R8/resource shrinking intentionally OFF. Enable
            // (isMinifyEnabled + isShrinkResources + proguard-rules.pro) only
            // after testing a full --release build, since Firebase/reflection
            // usually needs keep rules.
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
