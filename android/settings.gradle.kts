pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")

// Gradle and AGP relativize library paths when the IDE loads the task model.
// Keep Pub-hosted Android libraries on the project drive on Windows.
val projectDrive = settingsDir.toPath().root
for (plugin in rootProject.children) {
    val androidDir = plugin.projectDir
    val packageDir = androidDir.parentFile ?: continue
    val hostedDir = packageDir.parentFile?.parentFile
    if (androidDir.name != "android" || hostedDir?.name != "hosted" ||
        androidDir.toPath().root == projectDrive
    ) continue

    val localPackage = settingsDir.resolve(".gradle/flutter-plugin-sources")
        .resolve(packageDir.parentFile.name)
        .resolve(packageDir.name)
    val generatedDirectories = setOf("build", ".gradle", ".cxx", ".dart_tool", ".kotlin")
    packageDir.walkTopDown().onEnter { it == packageDir || it.name !in generatedDirectories }
        .filter { it.isFile }
        .forEach { source ->
            val target = localPackage.resolve(source.relativeTo(packageDir))
            if (!target.exists() || target.length() != source.length() ||
                target.lastModified() != source.lastModified()
            ) {
                source.copyTo(target, overwrite = true)
                target.setLastModified(source.lastModified())
            }
        }
    plugin.projectDir = localPackage.resolve("android")
}
