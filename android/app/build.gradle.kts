import java.security.KeyStore
import java.security.MessageDigest

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.budget_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.budget_app"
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
    }

    buildTypes {
        release {
            // The published APKs use this key. A different signer needs an upgrade plan.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

val tallyReleaseSigner = android.signingConfigs.getByName("debug")
val verifyTallyReleaseSigning by tasks.registering {
    doLast {
        val keystore = tallyReleaseSigner.storeFile
        check(keystore?.isFile == true) {
            "Restore the original Tally signing keystore before building a release."
        }
        val certificate = KeyStore.getInstance(
            keystore,
            tallyReleaseSigner.storePassword!!.toCharArray(),
        ).getCertificate(tallyReleaseSigner.keyAlias)
        check(certificate != null) { "The Tally signing certificate is missing." }
        val fingerprint = MessageDigest.getInstance("SHA-256")
            .digest(certificate.encoded)
            .joinToString("") { "%02x".format(it) }
        check(fingerprint == "8aa425fa8d6c72c264fa34dfd389676a55f97d26d30c561f85a37c699017bf04") {
            "This signing key does not match published Tally releases."
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(verifyTallyReleaseSigning)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
