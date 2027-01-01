package com.olcayaksoy01.olcstream
import android.app.Application
import android.content.Context
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import com.olcayaksoy01.olcstream.core.FreeContent
import com.olcayaksoy01.olcstream.core.Http
import com.olcayaksoy01.olcstream.core.Plex
import com.olcayaksoy01.olcstream.data.Downloads
import com.olcayaksoy01.olcstream.data.Extras
import com.olcayaksoy01.olcstream.data.Library
import com.olcayaksoy01.olcstream.data.Notifier
import com.olcayaksoy01.olcstream.data.SportsStore
import com.olcayaksoy01.olcstream.data.WeatherStore
import com.olcayaksoy01.olcstream.player.Playback
import com.olcayaksoy01.olcstream.player.Radio
import com.olcayaksoy01.olcstream.widget.PlayingWidget
import com.olcayaksoy01.olcstream.widget.RadioWidget
import com.olcayaksoy01.olcstream.widget.Widget
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch

class OlcStreamApp : Application(), SingletonImageLoader.Factory {
    val library by lazy { Library.get(this) }
    val radio by lazy { Radio(this) }
    val free by lazy {
        fun read(name: String) = assets.open("$name.json").use { it.reader().readText() }
        FreeContent(read("ucretsiz-filmler"), read("ucretsiz-canli"), read("resmi-kanallar"))
    }
    val weather by lazy { WeatherStore(this, MainScope()) }
    val sports by lazy { SportsStore(this, library, MainScope()) }
    val extras by lazy { Extras(this, library) }
    val notifier by lazy { Notifier(this) }
    val downloads by lazy { Downloads(this, library) }
    val playback by lazy {
        Playback(this, library) { extras.titles.value.info(it) }.also { playback ->
            playback.onStart = { radio.stop() }
            playback.onWatch = extras::watching
            playback.onStop = extras::stopped
            playback.onSleep = { radio.stop() }
            radio.onStart = { playback.stop() }
        }
    }

    override fun onCreate() {
        super.onCreate()
        library.onRefreshed = { Widget.refreshSoon(this); library.scope.launch { notifier.check() } }
        library.scope.launch { radio.state.map { Triple(it.station?.id, it.isPlaying, it.song) }.distinctUntilChanged().drop(1).collect { Widget.refresh(this@OlcStreamApp, RadioWidget(), PlayingWidget()) } }
        library.scope.launch { merge(library.favorites.drop(1), library.recentChannels.drop(1), library.progress.drop(1), library.favoriteStations.drop(1)).collect { Widget.refreshSoon(this@OlcStreamApp) } }
    }

    /** Plex afişleri anahtar ister, anahtar yalnızca o sunucuya gider. */
    private val images by lazy {
        Http.client.newBuilder().addInterceptor { chain ->
            val request = chain.request()
            val token = Plex.artworkTokens["${request.url.host}:${request.url.port}"]
            chain.proceed(if (token == null) request else request.newBuilder().header("X-Plex-Token", token).build())
        }.build()
    }

    override fun newImageLoader(context: PlatformContext) = ImageLoader.Builder(context)
        .components { add(OkHttpNetworkFetcherFactory(callFactory = { images })) }.crossfade(true).build()
}

val Context.app get() = applicationContext as OlcStreamApp
