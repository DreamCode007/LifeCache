package ai.lifecache.app

import ai.lifecache.app.platform.PlatformChannelHandler
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {

    private lateinit var platformHandler: PlatformChannelHandler

    override fun onCreate(savedInstanceState: Bundle?) {
        platformHandler = PlatformChannelHandler(this)
        platformHandler.registerLaunchers()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        platformHandler.attach(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onDestroy() {
        if (::platformHandler.isInitialized) {
            platformHandler.dispose()
        }
        super.onDestroy()
    }
}
