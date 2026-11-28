import java.net.URI
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Room server and shared secret come from sapoche.properties, which is not committed. Not
// local.properties: the Flutter tool rewrites that file on every build and drops unknown keys.
val localProperties = Properties().apply {
    rootProject.file("sapoche.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}

val serverUrl = localProperties.getProperty("sapoche.serverUrl", "https://your-worker.example.workers.dev")

android {
    namespace = "app.sapoche"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // NewPipeExtractor uses java.time and other APIs missing on older Android
        isCoreLibraryDesugaringEnabled = true
    }

    buildFeatures {
        buildConfig = true
    }

    // minSdk is below what some calls need (`readNBytes`, `getLongVersionCode`): a crash only older phones show
    lint {
        checkOnly += "NewApi"
        abortOnError = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.sapoche"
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
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        buildConfigField("String", "SERVER_URL", "\"$serverUrl\"")
        // Where in-app updates come from: the GitHub Releases of this repository (owner/name)
        buildConfigField("String", "GITHUB_REPO", "\"${localProperties.getProperty("sapoche.githubRepo", "ducky94tb/Sapoche")}\"")
        // Invitation links (https://<server>/join/CODE) open the app directly once Android has verified the server
        manifestPlaceholders["serverHost"] = URI(serverUrl).host
        // SAPOCHE_NO_KEY=1 builds the app for the public (a GitHub release): no key inside, it is given one by a setup link
        val noKey = System.getenv("SAPOCHE_NO_KEY") == "1"
        buildConfigField("String", "ROOM_KEY", "\"${if (noKey) "" else localProperties.getProperty("sapoche.roomKey", "")}\"")
        buildConfigField("boolean", "NEEDS_SETUP", noKey.toString())
        // One APK per kind of phone (release.sh builds the 64-bit and the 32-bit one): a library that ships the code of every
        // ABI would let a 32-bit phone install the 64-bit APK, and the app would crash at launch (libflutter.so is not there)
        // instead of the installer saying it does not fit. Without a --target-platform (an IDE build) nothing is left out.
        (findProperty("target-platform") as String?)?.split(",")?.singleOrNull()?.let { platform ->
            mapOf("android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64")[platform]?.let {
                // Flutter's plugin has put every ABI it knows in the list: it is replaced, not added to
                ndk { abiFilters.clear(); abiFilters += it }
            }
        }
    }

    // The release key is never committed. On CI it comes from the RELEASE_* environment (GitHub secrets); here from
    // ~/.sapoche/keystore.properties (made by the release-signing script), or the older sapoche.keystore entries. Every
    // published APK must carry this one key: an APK signed with another cannot update the installed app. Without a key
    // the release build falls back to the debug key, which installs but never updates; CI refuses to publish that.
    val homeSigning = Properties().apply {
        File(System.getProperty("user.home"), ".sapoche/keystore.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
    }
    fun signing(env: String, home: String, legacy: String): String? =
        System.getenv(env)?.takeIf { it.isNotEmpty() } ?: homeSigning.getProperty(home) ?: localProperties.getProperty(legacy)
    val releaseKey = (System.getenv("RELEASE_KEYSTORE_FILE")?.takeIf { it.isNotEmpty() }?.let(::File)
        ?: homeSigning.getProperty("storeFile")?.let(::File)
        ?: localProperties.getProperty("sapoche.keystore")?.let { rootProject.file(it) })?.takeIf { it.exists() }
    signingConfigs {
        if (releaseKey != null) {
            create("release") {
                storeFile = releaseKey
                storePassword = signing("RELEASE_KEYSTORE_PASSWORD", "storePassword", "sapoche.keystorePassword")
                keyAlias = signing("RELEASE_KEY_ALIAS", "keyAlias", "sapoche.keyAlias")
                keyPassword = signing("RELEASE_KEY_PASSWORD", "keyPassword", "sapoche.keystorePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            // NewPipeExtractor and Rhino reach parts of themselves by name: proguard-rules.pro keeps them whole, and shrinks the rest
            isMinifyEnabled = true
            isShrinkResources = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation(project(":core"))
    implementation(project(":sync"))
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")

    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-exoplayer-dash:1.11.1")
    implementation("androidx.media3:media3-session:1.11.1")
    // The TV's player draws the picture on a SurfaceView of its own, with captions above it
    implementation("androidx.media3:media3-ui:1.11.1")
    // Streams are fetched with the same OkHttp as the resolver, so both reach YouTube from the same address
    implementation("androidx.media3:media3-datasource-okhttp:1.11.1")
    // Squeezes the videos sent in the chat, on the phone's own encoders
    implementation("androidx.media3:media3-transformer:1.11.1")
    implementation("androidx.media3:media3-effect:1.11.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    // Downloads run as jobs so that they go on, with the network, while the app is in the background
    implementation("androidx.work:work-runtime-ktx:2.10.1")

    // Database tests need the phone's own SQLite; they run with `./gradlew connectedDebugAndroidTest`
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
    androidTestImplementation("com.squareup.okhttp3:mockwebserver3:5.5.0")
    androidTestImplementation("com.squareup.okhttp3:okhttp-tls:5.5.0")
}

flutter {
    source = "../.."
}
