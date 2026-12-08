package ai.lifecache.app.ocr

import android.content.ContentResolver
import android.net.Uri

/**
 * Hook for on-device text recognition of screenshots. The default does nothing, so screenshots are
 * reported as ordinary photos. To enable OCR, add ML Kit's on-device text recognition to the app and
 * implement this interface (it must read the image from [uri] on the calling background thread and
 * must not upload it), then pass the implementation to `PlatformChannelHandler`.
 */
interface OcrEngine {
    /** Recognised text, or null when nothing was found or OCR is unavailable. */
    fun recognize(resolver: ContentResolver, uri: Uri): String?
}

/** Default: no OCR. */
object NoOcr : OcrEngine {
    override fun recognize(resolver: ContentResolver, uri: Uri): String? = null
}
