package com.playsir.playsir

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

// AudioServiceActivity shares one FlutterEngine between the UI and the
// background audio service, so playback survives the activity being destroyed.
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The engine outlives the activity; register PlaySir's plugin only once.
        if (!flutterEngine.plugins.has(PlaySirNativePlugin::class.java)) {
            flutterEngine.plugins.add(PlaySirNativePlugin())
        }
    }
}
