package app.jiang

import android.app.Application
import app.jiang.core.Catalog

class JiangApp : Application() {
  override fun onCreate() {
    super.onCreate()
    Catalog.shared = Catalog(::art)
  }
  fun art(name: String) = assets.open("$name.json").bufferedReader().use { it.readText() }
}
