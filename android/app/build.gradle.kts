plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "id.sela.sela"
    compileSdk = 36
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "id.kilas.app"
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}

tasks.configureEach {
    if (name == "assembleRelease" || name == "assembleDebug") {
        val isRelease = name == "assembleRelease"
        doLast {
            val outDir = rootProject.projectDir.parentFile.resolve("build/app/outputs/flutter-apk")
            outDir.mkdirs()
            val variantName = if (isRelease) "release" else "debug"
            val flutterApk = outDir.resolve("app-$variantName.apk")
            val gradleApk = layout.buildDirectory
                .file("outputs/apk/$variantName/app-$variantName.apk")
                .get()
                .asFile
            val src = when {
                gradleApk.exists() -> gradleApk
                flutterApk.exists() -> flutterApk
                else -> null
            }
            val ver = android.defaultConfig.versionName ?: "1.0.0"
            val targetName = if (isRelease) "Kilas-v$ver.apk" else "Kilas-v$ver-debug.apk"
            src?.copyTo(outDir.resolve(targetName), overwrite = true)
        }
    }
}
