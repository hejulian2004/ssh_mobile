pluginManagement {
    val versionsFile = generateSequence(settingsDir) { it.parentFile }
        .map { it.resolve("gradle/android-versions.properties") }
        .first { it.isFile }
    val versions = java.util.Properties().apply {
        versionsFile.inputStream().use { load(it) }
    }
    require(gradle.gradleVersion == versions.getProperty("gradle")) {
        "Run the repository Gradle wrapper for the version in ${versionsFile.name}."
    }
    plugins {
        id("com.android.application") version versions.getProperty("agp")
        id("com.android.library") version versions.getProperty("agp")
        id("org.jetbrains.kotlin.android") version versions.getProperty("kotlin")
        id("org.jetbrains.kotlin.plugin.compose") version versions.getProperty("kotlin")
    }

    val flutterSdkPath = run {
        val properties = java.util.Properties()
        file("local.properties").inputStream().use { properties.load(it) }
        val flutterSdkPath = properties.getProperty("flutter.sdk")
        require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
        flutterSdkPath
    }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    val useAliyunMaven =
        providers.gradleProperty("useAliyunMaven").orNull?.equals("true", ignoreCase = true) == true ||
            System.getenv("USE_ALIYUN_MAVEN")?.equals("true", ignoreCase = true) == true

    repositories {
        // Keep third-party mirrors out of CI unless explicitly requested.
        if (useAliyunMaven) {
            maven { url = uri("https://maven.aliyun.com/repository/google") }
            maven { url = uri("https://maven.aliyun.com/repository/central") }
            maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
        }

        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") apply false
    id("org.jetbrains.kotlin.android") apply false
}

include(":app")
