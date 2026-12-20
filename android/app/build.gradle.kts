import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
}

// Release signing: android/key.properties (git-ignored) holds storeFile,
// storePassword, keyAlias, keyPassword. Without it a release build FAILS —
// it is never signed with the debug key. Debug/profile builds don't need it.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

// Fail up front (before compiling) when a release APK/AAB is requested
// without the upload key.
gradle.taskGraph.whenReady {
    val wantsRelease = allTasks.any { t ->
        t.project == project &&
            t.name.endsWith("Release", ignoreCase = true) &&
            (t.name.startsWith("assemble") || t.name.startsWith("bundle") ||
                t.name.startsWith("package"))
    }
    if (wantsRelease && !hasReleaseKeystore) {
        throw GradleException(
            "android/key.properties not found: release builds must be signed " +
                "with the Riden upload key (never the debug key). Add " +
                "key.properties (storeFile, storePassword, keyAlias, keyPassword)."
        )
    }
}

// `flutter build apk --target-platform android-arm64` only trims Flutter's own
// libraries; Agora and Mapbox still ship every ABI (and the Flutter plugin
// re-adds all ABIs to abiFilters). The packaging step below drops the native
// libraries of every ABI not asked for, so a per-phone-type APK carries one
// ABI and keeps its versionCode (unlike --split-per-abi). No --target-platform
// keeps all three, as before.
val abiForPlatform = mapOf(
    "android-arm" to "armeabi-v7a",
    "android-arm64" to "arm64-v8a",
    "android-x64" to "x86_64",
)
val requestedAbis = (project.findProperty("target-platform") as String?)
    ?.split(",")?.mapNotNull { abiForPlatform[it.trim()] }.orEmpty()
val droppedAbis = if (requestedAbis.isEmpty()) emptyList()
    else abiForPlatform.values.filter { it !in requestedAbis } + "x86"

android {
    namespace = "com.riden.driver"
    compileSdk = flutter.compileSdkVersion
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
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.riden.driver"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    // Riden Driver is installed straight from riden.ca (no Play Store yet), so
    // the APK is what drivers download, often on mobile data.
    packaging {
        jniLibs {
            // Compress native libraries inside the APK. Uncompressed (the
            // default) they make most of the file: today's universal APK was
            // 361 MB. The phone unpacks them once at install.
            useLegacyPackaging = true
            // Agora is used for voice calls only (CallAudioService). These are
            // its optional video / face / AI-vision / spatial-audio plugins,
            // loaded only when an app turns that feature on (~30 MB per ABI).
            // Echo cancellation and noise suppression are kept for calls.
            excludes += listOf(
                "**/libagora_lip_sync_extension.so",
                "**/libagora_spatial_audio_extension.so",
                "**/libagora_clear_vision_extension.so",
                "**/libagora_face_capture_extension.so",
                "**/libagora_face_detection_extension.so",
                "**/libagora_segmentation_extension.so",
                "**/libagora_audio_beauty_extension.so",
                "**/libagora_content_inspect_extension.so",
                "**/libagora_video_av1_encoder_extension.so",
                "**/libagora_video_av1_decoder_extension.so",
                "**/libagora_video_quality_analyzer_extension.so",
                "**/libagora_video_encoder_extension.so",
                "**/libagora_video_decoder_extension.so",
                "**/libagora_screen_capture_extension.so",
            )
            excludes += droppedAbis.map { "lib/$it/**" }
        }
    }

    buildTypes {
        release {
            // Only ever the upload key; without key.properties the task-graph
            // check above stops the build.
            if (hasReleaseKeystore) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Android for Cars App Library — Android Auto (projected) templates.
    implementation("androidx.car.app:app:1.4.0")
}
