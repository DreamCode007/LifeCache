package ai.lifecache.app.ocr

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.util.concurrent.TimeUnit

/**
 * On-device ML Kit text recognition for screenshots. Runs synchronously on the caller's background
 * thread and never sends image pixels or text off the device.
 */
class MlKitOcrEngine(context: Context) : OcrEngine {

    private val appContext = context.applicationContext
    private val recognizer: TextRecognizer by lazy {
        TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    }

    override fun recognize(resolver: ContentResolver, uri: Uri): String? {
        return try {
            val image = InputImage.fromFilePath(appContext, uri)
            val result = Tasks.await(recognizer.process(image), TIMEOUT_S, TimeUnit.SECONDS)
            result.text.trim().takeIf { it.isNotEmpty() }
        } catch (_: Throwable) {
            null
        }
    }

    fun close() {
        try {
            recognizer.close()
        } catch (_: Throwable) {
            // Safe to ignore on teardown.
        }
    }

    companion object {
        private const val TIMEOUT_S = 5L
    }
}
