import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing. CI writes android/key.properties from GitHub secrets (see
// docs/RELEASING.md); without it, release builds fall back to the debug key so
// `flutter run --release` still works locally.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// Android push (Firebase Cloud Messaging). The Firebase config comes from
// the google-services.json file Firebase gives you: CI passes its contents
// in the GOOGLE_SERVICES_JSON variable; locally, drop the file next to this
// one (it is git-ignored). Without it the app builds and runs as before,
// just with no push on Android. We read the four values ourselves instead
// of using the google-services Gradle plugin, so a missing file never
// breaks the build.
@Suppress("UNCHECKED_CAST")
val firebaseConfig: Map<String, String> = run {
    val text = System.getenv("GOOGLE_SERVICES_JSON")?.takeIf { it.isNotBlank() }
        ?: file("google-services.json").takeIf { it.exists() }?.readText()
        ?: return@run emptyMap()
    val json = groovy.json.JsonSlurper().parseText(text) as Map<String, Any?>
    val project = json["project_info"] as Map<String, Any?>
    val clients = json["client"] as List<Map<String, Any?>>
    val client = clients.firstOrNull {
        val info = it["client_info"] as Map<String, Any?>
        val android = info["android_client_info"] as Map<String, Any?>
        android["package_name"] == "app.squareup.split"
    } ?: error("google-services.json has no Android app app.squareup.split")
    val info = client["client_info"] as Map<String, Any?>
    val keys = client["api_key"] as List<Map<String, Any?>>
    mapOf(
        "firebaseAppId" to info["mobilesdk_app_id"].toString(),
        "firebaseApiKey" to keys.first()["current_key"].toString(),
        "firebaseProjectId" to project["project_id"].toString(),
        "firebaseSenderId" to project["project_number"].toString(),
    )
}

android {
    namespace = "app.squared.squared"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.squareup.split"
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
        // Invite links (https://<host>/join/...) open the app. Must match the
        // app's INVITE_HOST dart-define; CI sets both from the INVITE_HOST var.
        // squareup.pages.dev is a stranger's site and is never used.
        manifestPlaceholders["inviteHost"] =
            System.getenv("INVITE_HOST")
                ?.takeIf { it.isNotBlank() && it != "squareup.pages.dev" }
                ?: "squareup365.com"
        for (k in listOf("firebaseAppId", "firebaseApiKey", "firebaseProjectId", "firebaseSenderId")) {
            manifestPlaceholders[k] = firebaseConfig[k] ?: ""
        }
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = rootProject.file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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
    implementation(platform("com.google.firebase:firebase-bom:35.1.0"))
    implementation("com.google.firebase:firebase-messaging")
    implementation("androidx.core:core-ktx:1.13.1")
}
