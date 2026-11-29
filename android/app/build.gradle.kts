import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseProperties = Properties().apply {
    val path = System.getenv("SCHOOLHUB_ANDROID_SIGNING_PROPERTIES")
    if (path != null) file(path).inputStream().use { load(it) }
}


android {
    namespace = "io.github.t3ns4ki.schoolhub"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.t3ns4ki.schoolhub"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        testInstrumentationRunner = "io.github.t3ns4ki.schoolhub.PlatformChecks"
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        getByName("debug") {
            System.getenv("SCHOOLHUB_ANDROID_DEBUG_KEYSTORE")?.let { path ->
                storeFile = file(path)
                storePassword = "android"
                keyAlias = "androiddebugkey"
                keyPassword = "android"
            }
        }
        create("schoolhub") {
            val path = releaseProperties.getProperty("storeFile")
            if (path != null) {
                storeFile = file(path)
                storePassword = releaseProperties.getProperty("storePassword")
                keyAlias = releaseProperties.getProperty("keyAlias")
                keyPassword = releaseProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            signingConfig = signingConfigs.getByName("debug")
        }

        release {
            // CI can build an explicitly unsigned release. Signing stays local.
            signingConfig = if (providers.gradleProperty("schoolhubUnsigned").orNull == "true") null
                else signingConfigs.getByName("schoolhub")
        }
    }
}

flutter {
    source = "../.."
}
