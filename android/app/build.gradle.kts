import java.io.FileInputStream
import java.util.Properties

// Release signing: values come from android/key.properties (local) or from
// environment variables set by GitHub Actions secrets (CI). The keystore and
// passwords are NEVER committed to the repo.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
fun signingValue(propKey: String, envKey: String): String? =
    (keystoreProperties.getProperty(propKey) ?: System.getenv(envKey))?.takeIf { it.isNotBlank() }

val releaseStoreFile = signingValue("storeFile", "FAJR_KEYSTORE_PATH")
val hasReleaseSigning = releaseStoreFile != null && file(releaseStoreFile).exists()

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.fajrcall.fajr_call"
    compileSdk = 37 // flutter_local_notifications needs 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true // flutter_local_notifications
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Do not change: changing the applicationId makes Android treat it as a different app.
        applicationId = "com.fajrcall.fajr_call"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24 // alarm + geolocator need 24+
        targetSdk = 36 // Google Play: new apps/updates must target API 36 (since 31 Aug 2026)
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(releaseStoreFile!!)
                storePassword = signingValue("storePassword", "FAJR_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "FAJR_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "FAJR_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Always sign release builds with the SAME release key so new APKs
            // install over old ones (keeps the user's Fajr Streak data).
            // Falls back to debug keys only for local `flutter run --release`
            // when no key is configured; CI refuses to build without the key.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    // Release lint crashes on the CI JDK while analysing plugin code
    // (NoSuchMethodError List.removeLast); it is not needed to build the APK.
    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
