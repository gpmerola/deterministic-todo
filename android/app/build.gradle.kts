plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val todoValidation = providers.gradleProperty("todoValidation").orNull == "true"

android {
    namespace = "app.deterministic.todo.deterministic_todo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        resValues = true
    }

    flavorDimensions += "distribution"
    productFlavors {
        create("direct") {
            dimension = "distribution"
            resValue("string", "app_name", "Deterministic Todo")
        }
        create("play") {
            dimension = "distribution"
            resValue("string", "app_name", "Deterministic Todo")
        }
        create("dev") {
            dimension = "distribution"
            applicationIdSuffix = if (todoValidation) ".dev.validation" else ".dev"
            versionNameSuffix = "-dev"
            resValue("string", "app_name", if (todoValidation) "Todo Validation" else "Todo Test")
        }
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.deterministic.todo.deterministic_todo"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Health Connect 1.1.0 supports Android 8 (API 26) and later.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            storeFile = file(System.getenv("ANDROID_KEYSTORE_PATH") ?: "release-key.jks")
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS") ?: "deterministic-todo"
            keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }

    // With --split-per-abi Flutter turns the universal APK off; turning it
    // back on gives the per-ABI APKs and the universal fallback from one
    // build instead of two (build 354). Without the flag nothing changes.
    if (providers.gradleProperty("split-per-abi").orNull == "true") {
        splits {
            abi {
                isUniversalApk = true
            }
        }
        // Flutter ships no 32-bit x86 engine: like the former separate
        // universal build (abiFilters), keep dependency x86 libraries out so
        // an x86 device is never offered an APK that cannot start.
        packaging {
            jniLibs {
                excludes += "lib/x86/**"
            }
        }
    }
}

dependencies {
    implementation(project(":runtracker"))
    implementation(project(":h96remote"))
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    "playImplementation"("com.google.android.play:app-update:2.1.0")

    testImplementation("junit:junit:4.13.2")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
