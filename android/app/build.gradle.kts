import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.example.control_asistencia"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // ID de la aplicación que coincide con Google Cloud Console
        applicationId = "pe.gob.iiap.attendance"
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
                val storeFilePath = keystoreProperties.getProperty("storeFile")
                    ?: throw GradleException("Falta 'storeFile' en android/key.properties")
                val resolvedStoreFile = file(storeFilePath)
                if (!resolvedStoreFile.exists()) {
                    throw GradleException(
                        "No se encontró el keystore de producción en: ${resolvedStoreFile.absolutePath}"
                    )
                }
                keyAlias = keystoreProperties.getProperty("keyAlias")
                    ?: throw GradleException("Falta 'keyAlias' en android/key.properties")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                    ?: throw GradleException("Falta 'keyPassword' en android/key.properties")
                storeFile = resolvedStoreFile
                storePassword = keystoreProperties.getProperty("storePassword")
                    ?: throw GradleException("Falta 'storePassword' en android/key.properties")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                println("ADVERTENCIA [IIAP]: android/key.properties no encontrado; usando firma debug temporal.")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

tasks.register("renameReleaseApk") {
    doLast {
        val apkDir = file("${layout.buildDirectory.get()}/outputs/flutter-apk")
        val defaultApk = file("$apkDir/app-release.apk")
        val arm64Apk = file("$apkDir/app-arm64-v8a-release.apk")
        val namedApk = file("$apkDir/Control Asistencia.apk")
        val rootApk = file("${rootDir}/../Control Asistencia.apk")

        if (arm64Apk.exists()) {
            val rootArm64Apk = file("${rootDir}/../Control Asistencia - arm64.apk")
            arm64Apk.copyTo(namedApk, overwrite = true)
            arm64Apk.copyTo(rootApk, overwrite = true)
            arm64Apk.copyTo(rootArm64Apk, overwrite = true)
            println("=== APK arm64 optimizado copiado exitosamente como 'Control Asistencia.apk' ===")
            println("Ubicación 1: ${namedApk.absolutePath}")
            println("Ubicación 2: ${rootApk.absolutePath}")
        } else if (defaultApk.exists()) {
            defaultApk.copyTo(namedApk, overwrite = true)
            defaultApk.copyTo(rootApk, overwrite = true)
            println("=== APK renombrado exitosamente como 'Control Asistencia.apk' ===")
            println("Ubicación 1: ${namedApk.absolutePath}")
            println("Ubicación 2: ${rootApk.absolutePath}")
        }
    }
}

tasks.matching { it.name == "assembleRelease" }.configureEach {
    finalizedBy("renameReleaseApk")
}
