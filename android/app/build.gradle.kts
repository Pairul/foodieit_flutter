import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ── Google Maps API key ───────────────────────────────────────────────────
// The manifest references ${GOOGLE_MAPS_API_KEY_PLACEHOLDER}. Put the real key
// in android/secrets.properties (git-ignored, same folder as local.properties):
//     GOOGLE_MAPS_API_KEY=AIza...
// Without that file the placeholder is left in place, the map shows its
// friendly "map preview unavailable" fallback, and nothing crashes.
val secretsFile = rootProject.file("secrets.properties")
val secrets = Properties()
if (secretsFile.exists()) {
    secretsFile.inputStream().use { stream -> secrets.load(stream) }
}
val googleMapsApiKey: String = (secrets["GOOGLE_MAPS_API_KEY"] as String?)
    ?.trim()
    ?.takeIf { it.isNotEmpty() }
    ?: "YOUR_API_KEY_HERE"

android {
    namespace = "com.foodieit.university.foodieit"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.foodieit.university.foodieit"
        // Android 7.0. Flutter's current default is already 24, but this is
        // pinned explicitly because google_maps_flutter / geolocator and the
        // Play Services location APIs require >= 21 and change behaviour on
        // very old devices.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        manifestPlaceholders["GOOGLE_MAPS_API_KEY_PLACEHOLDER"] = googleMapsApiKey
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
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
