plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.msgproyect2" // Asegúrate que coincida con tu applicationId
    compileSdk = 35 // O la última versión estable (e.g., 34)
    ndkVersion = "27.0.12077973" // Asegúrate que coincida con la versión del error si aparece

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.example.msgproyect2" // Cambia esto a tu ID de aplicación
        minSdk = 34
        targetSdk = 35 // O la misma que compileSdk
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4") // Última versión recomendada
    
}