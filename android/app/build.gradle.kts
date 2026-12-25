plugins {
  id("com.android.application")
  id("org.jetbrains.kotlin.android")
  id("com.margelo.nitroui")
}

android {
  namespace = "com.example.pocketgo"
  compileSdk = 36
  ndkVersion = "29.0.14206865"
  defaultConfig {
    applicationId = "com.example.pocketgo"
    minSdk = 26
    targetSdk = 36
    versionCode = 1
    versionName = "1.0"
  }
  buildTypes {
    getByName("release") {
      isMinifyEnabled = true
      isShrinkResources = true
      proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
    }
  }
}

dependencies {
  val runtime = project(":runtime")
  implementation(runtime)
  debugImplementation("androidx.camera:camera-camera2:1.7.0")
  debugImplementation("androidx.camera:camera-lifecycle:1.7.0")
  debugImplementation("androidx.camera:camera-view:1.7.0")
  debugImplementation("com.google.zxing:core:3.6.0")
}
