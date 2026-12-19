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
    namespace = "pe.gob.iiap.attendance"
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

    val envStoreFile = System.getenv("IIAP_KEYSTORE_PATH")
    val envStorePassword = System.getenv("IIAP_KEYSTORE_PASSWORD")
    val envKeyAlias = System.getenv("IIAP_KEY_ALIAS")
    val envKeyPassword = System.getenv("IIAP_KEY_PASSWORD")
    val hasEnvKeystore = !envStoreFile.isNullOrBlank() &&
        !envStorePassword.isNullOrBlank() &&
        !envKeyAlias.isNullOrBlank() &&
        !envKeyPassword.isNullOrBlank()
    val allowDebugReleaseSigning =
        (project.findProperty("allowDebugReleaseSigning")?.toString() == "true")

    signingConfigs {
        if (hasReleaseKeystore || hasEnvKeystore) {
            create("release") {
                val storeFilePath = if (hasReleaseKeystore) {
                    keystoreProperties.getProperty("storeFile")
                        ?: throw GradleException("Falta 'storeFile' en android/key.properties")
                } else {
                    envStoreFile!!
                }
                val resolvedStoreFile = file(storeFilePath)
                if (!resolvedStoreFile.exists()) {
                    throw GradleException(
                        "No se encontró el keystore de producción en: ${resolvedStoreFile.absolutePath}"
                    )
                }
                keyAlias = if (hasReleaseKeystore) {
                    keystoreProperties.getProperty("keyAlias")
                        ?: throw GradleException("Falta 'keyAlias' en android/key.properties")
                } else {
                    envKeyAlias!!
                }
                keyPassword = if (hasReleaseKeystore) {
                    keystoreProperties.getProperty("keyPassword")
                        ?: throw GradleException("Falta 'keyPassword' en android/key.properties")
                } else {
                    envKeyPassword!!
                }
                storeFile = resolvedStoreFile
                storePassword = if (hasReleaseKeystore) {
                    keystoreProperties.getProperty("storePassword")
                        ?: throw GradleException("Falta 'storePassword' en android/key.properties")
                } else {
                    envStorePassword!!
                }
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            if (hasReleaseKeystore || hasEnvKeystore) {
                signingConfig = signingConfigs.getByName("release")
            } else if (allowDebugReleaseSigning) {
                println("ADVERTENCIA [IIAP]: Usando firma debug explícita (-PallowDebugReleaseSigning=true).")
                signingConfig = signingConfigs.getByName("debug")
            } else {
                val isReleaseTask = gradle.startParameter.taskNames.any {
                    it.contains("Release", ignoreCase = true)
                }
                if (isReleaseTask) {
                    throw GradleException(
                        "Falta firma de producción: configura android/key.properties (ver android/key.properties.example) " +
                            "o variables IIAP_KEYSTORE_PATH / IIAP_KEYSTORE_PASSWORD / IIAP_KEY_ALIAS / IIAP_KEY_PASSWORD."
                    )
                }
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

        val useArm64 = arm64Apk.exists() &&
            (!defaultApk.exists() || arm64Apk.lastModified() >= defaultApk.lastModified())

        if (useArm64) {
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
