import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
  id("com.android.application")
  id("org.jetbrains.kotlin.android")
  id("org.jetbrains.kotlin.plugin.compose")
}

// 正式版的后端地址必须是 https：./gradlew assembleRelease -PjiangServer=https://…
val server = (findProperty("jiangServer") as String?).orEmpty()

android {
  namespace = "app.jiang"
  compileSdk = 36
  defaultConfig {
    applicationId = "app.jiang"
    minSdk = 31
    targetSdk = 36
    versionCode = 1
    versionName = "1.0"
  }
  buildTypes {
    debug {
      // 手机上的 localhost 用 adb reverse tcp:8000 tcp:8000 接到电脑
      buildConfigField("String", "SERVER", "\"${server.ifEmpty { "http://localhost:8000" }}\"")
    }
    release {
      require(server.isEmpty() || server.startsWith("https://")) { "正式版的后端地址必须是 https" }
      buildConfigField("String", "SERVER", "\"$server\"")
    }
  }
  buildFeatures {
    compose = true
    buildConfig = true
  }
  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }
  androidResources { noCompress += "ttf" }
}

kotlin { compilerOptions { jvmTarget.set(JvmTarget.JVM_17) } }

dependencies {
  val compose = platform("androidx.compose:compose-bom:2025.10.01")
  implementation(compose)
  implementation("androidx.compose.ui:ui")
  implementation("androidx.compose.foundation:foundation")
  implementation("androidx.compose.animation:animation")
  implementation("androidx.activity:activity-compose:1.11.0")
  implementation("androidx.core:core-ktx:1.17.0")
  implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.9.4")
  implementation("com.squareup.okhttp3:okhttp:5.3.0")
  implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
  testImplementation("junit:junit:4.13.2")
  testImplementation("org.json:json:20250517")
}
