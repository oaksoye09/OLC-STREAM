package com.olcayaksoy01.olcstream.data

import kotlin.concurrent.thread

/**
 * Eski Android bazı sınıfları kurulumda doğrulayamaz, ilk kullanıldıkları anda doğrular. Zayıf televizyonda bu, açılışın ilk karesini
 * 0,4 saniye bekletiyordu. Aynı iş burada, ekran kurulmadan önce arka planda yapılır. Bulunamayan sınıf atlanır.
 */
object Preload {
    fun start() {
        thread(name = "hazirlik", priority = Thread.NORM_PRIORITY) {
            // Sıra, açılışta gerekme sırasıdır. Adlar tek tek yazılır: küçültme ancak böyle yeni adlarını koyar.
            load { Class.forName("androidx.activity.ComponentActivity") }
            load { Class.forName("com.olcayaksoy01.olcstream.MainActivity") }
            load { Class.forName("androidx.compose.ui.platform.AndroidComposeView") }
            load { Class.forName("com.olcayaksoy01.olcstream.data.Notifier") }
            load { Class.forName("androidx.compose.ui.graphics.AndroidBlendMode_androidKt") }
            load { Class.forName("com.olcayaksoy01.olcstream.ui.LookScreensKt") }
            load { Class.forName("androidx.compose.ui.graphics.layer.GraphicsLayerV23") }
            load { Class.forName("androidx.compose.ui.graphics.BlendModeColorFilter") }
            load { Class.forName("androidx.compose.ui.input.pointer.MotionEventAdapter") }
            load { Class.forName("androidx.core.graphics.TypefaceCompat") }
            load { Class.forName("okhttp3.internal.platform.Android10Platform") }
            // İlk video açılırken gerekenler.
            load { Class.forName("androidx.media3.common.util.Util") }
            load { Class.forName("androidx.media3.exoplayer.mediacodec.MediaCodecUtil") }
            load { Class.forName("androidx.media3.exoplayer.audio.DefaultAudioSink") }
            load { Class.forName("androidx.media3.exoplayer.audio.AudioTrackAudioOutputProvider") }
            load { Class.forName("androidx.media3.exoplayer.audio.AudioTrackAudioOutput") }
        }
    }

    private inline fun load(one: () -> Unit) { try { one() } catch (_: ReflectiveOperationException) {} catch (_: LinkageError) {} }
}
