package app.squared.squared

import android.app.Application

/** Sets up Firebase (for push) before anything else runs. */
class SquareUpApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        PushPlugin.setUp(this)
    }
}
