import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// -----------------------------------------------------------------------------
// Release signing with the Google Play upload key
//
// The upload keystore is never stored in this repo. It comes from one of:
//   1. Codemagic: the keystore uploaded as "hicoach_upload_key" is exposed to the
//      build as CM_KEYSTORE_PATH, CM_KEYSTORE_PASSWORD, CM_KEY_ALIAS and
//      CM_KEY_PASSWORD (see android_signing in codemagic.yaml).
//   2. A developer's machine (optional): android/key.properties, which is
//      git-ignored, with storeFile, storePassword, keyAlias and keyPassword.
// With neither (normal local development), release builds use the debug key so
// `flutter run --release` still works. Those builds cannot go to Google Play.
// On a CI machine without a keystore the build fails, so an unsigned or
// debug-signed app is never uploaded by mistake.
// -----------------------------------------------------------------------------
val isCi = System.getenv("CI") == "true"
val codemagicKeystorePath: String? = System.getenv("CM_KEYSTORE_PATH")

val localKeyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val hasLocalUploadKey = localKeyProperties.getProperty("storeFile") != null
val hasUploadKey = codemagicKeystorePath != null || hasLocalUploadKey

if (isCi && codemagicKeystorePath == null) {
    throw GradleException(
        "CI build without an upload keystore: check android_signing in codemagic.yaml " +
            "and the 'hicoach_upload_key' keystore in Codemagic."
    )
}

android {
    namespace = "com.app.hi_coach"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications (Android's notice channels, slice 8)
        // needs core library desugaring.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.app.hiCoach"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("upload") {
            if (codemagicKeystorePath != null) {
                storeFile = file(codemagicKeystorePath)
                storePassword = System.getenv("CM_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("CM_KEY_ALIAS")
                keyPassword = System.getenv("CM_KEY_PASSWORD")
            } else if (hasLocalUploadKey) {
                storeFile = file(localKeyProperties.getProperty("storeFile"))
                storePassword = localKeyProperties.getProperty("storePassword")
                keyAlias = localKeyProperties.getProperty("keyAlias")
                keyPassword = localKeyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Upload key when available (see the comment at the top of this file),
            // otherwise the debug key for local `flutter run --release`.
            signingConfig =
                if (hasUploadKey) signingConfigs.getByName("upload")
                else signingConfigs.getByName("debug")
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

dependencies {
    // The version flutter_local_notifications' own build uses.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
