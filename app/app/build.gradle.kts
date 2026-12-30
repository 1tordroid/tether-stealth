import java.util.Properties

plugins { id("com.android.application") }

// The key and its passwords stay in ../../keys, outside the source folder and every zip
val ksDir = rootProject.file("../../keys/tether-stealth")
val ks = Properties().apply { File(ksDir, "keystore.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) } }

android {
    namespace = "com.tordroid.tetherstealth"
    compileSdk = 37
    defaultConfig {
        applicationId = "com.tordroid.tetherstealth"
        minSdk = 30
        targetSdk = 37
        versionCode = (findProperty("testCode") as String?)?.toInt() ?: 14100
        versionName = "1.4.1"
        // Only a test build passes another address
        buildConfigField("String", "UPDATE_URL", "\"${findProperty("updateUrl") ?: "https://github.com/1tordroid/tether-stealth/releases/latest/download/update.json"}\"")
        buildConfigField("String", "CERT_SHA256", "\"${ks.getProperty("certSha256") ?: ""}\"")
    }
    signingConfigs {
        create("release") {
            if (ks.isNotEmpty()) {
                storeFile = File(ksDir, ks.getProperty("storeFile"))
                storePassword = ks.getProperty("storePassword")
                keyAlias = ks.getProperty("keyAlias")
                keyPassword = ks.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            if (ks.isNotEmpty()) signingConfig = signingConfigs.getByName("release")
        }
    }
    buildFeatures { buildConfig = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    dependenciesInfo { includeInApk = false }
}

dependencies { testImplementation("junit:junit:4.13.2") }
