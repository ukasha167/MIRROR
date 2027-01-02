plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Mirror on the phone: what the user sees of the Mac (`app`), and the parts that the helper needs: Mirror Home, the
// keyboard, drags, notifications and the announcement. The Mac grants WRITE_SECURE_SETTINGS over USB.
android {
    namespace = "dev.mirror.companion"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    buildToolsVersion = "37.0.0"

    defaultConfig {
        applicationId = "dev.mirror.companion"
        minSdk = 31
        targetSdk = 37
        versionCode = 2
        versionName = "0.2.0"
    }

    signingConfigs {
        getByName("debug") {
            storeFile = file("${rootDir}/debug.keystore")
            storePassword = "androiddebugkey"
            keyAlias = "androiddebugkey"
            keyPassword = "androiddebugkey"
        }
        // The key of published builds, which is not in the repository. scripts/release-android.sh sets these.
        System.getenv("MIRROR_KEYSTORE")?.let { path ->
            create("published") {
                storeFile = file(path)
                storePassword = System.getenv("MIRROR_KEYSTORE_PASSWORD")
                keyAlias = "mirror"
                keyPassword = System.getenv("MIRROR_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        debug { signingConfig = signingConfigs.getByName("debug") }
        release {
            // The debug key is public, so a build with it is for the developer's own phone only.
            signingConfig = signingConfigs.findByName("published") ?: signingConfigs.getByName("debug")
            // R8: strip unused code and resources, optimize bytecode.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            // 64-bit ARM phones only.
            ndk { abiFilters += listOf("arm64-v8a") }
        }
    }

    // The codec of the link, which the helper shares.
    sourceSets.getByName("main").java.srcDir("../../protocol/java")

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions { jvmTarget = "17" }

    buildFeatures { compose = true }

    // The user can choose the app's language in Android's settings.
    androidResources { generateLocaleConfig = true }

    // Lint for a release needs files that a build without a network does not have.
    lint { checkReleaseBuilds = false }

    testOptions { unitTests.isReturnDefaultValues = true }
}

dependencies {
    implementation("androidx.core:core-ktx:1.20.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.1")
    implementation("androidx.activity:activity-compose:1.13.1")
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material3:material3-adaptive-navigation-suite")
    // The scan screen: the camera, and ZXing (Apache-2.0), which reads QR codes on the phone itself.
    implementation("androidx.camera:camera-camera2:1.6.0")
    implementation("androidx.camera:camera-lifecycle:1.6.0")
    implementation("androidx.camera:camera-view:1.6.0")
    implementation("com.google.zxing:core:3.5.4")

    testImplementation("junit:junit:4.13.2")
}
