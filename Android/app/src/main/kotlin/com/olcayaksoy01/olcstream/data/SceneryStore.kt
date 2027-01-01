package com.olcayaksoy01.olcstream.data

import android.content.Context
import com.olcayaksoy01.olcstream.core.Http
import com.olcayaksoy01.olcstream.core.Scene
import com.olcayaksoy01.olcstream.core.ScenerySource
import com.olcayaksoy01.olcstream.core.lenientJson
import com.olcayaksoy01.olcstream.core.quietly
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.serialization.builtins.ListSerializer

/** Ekran koruyucunun seçili kaynakları ve günün resimleri. */
class SceneryStore(context: Context) {
    private val preferences = context.getSharedPreferences("ekranKoruyucu", Context.MODE_PRIVATE)
    private val mutableSources = MutableStateFlow(ScenerySource.entries.filter { preferences.getBoolean(it.name, true) })
    val sources: StateFlow<List<ScenerySource>> = mutableSources

    fun set(source: ScenerySource, isOn: Boolean) {
        preferences.edit().putBoolean(source.name, isOn).apply()
        mutableSources.value = ScenerySource.entries.filter { if (it == source) isOn else it in mutableSources.value }
    }

    /** Kaynak yanıt vermezse eldeki son resimleri kullanılır. */
    suspend fun scenes(): List<Scene> {
        val day = System.currentTimeMillis() / 86_400_000
        return sources.value.flatMap { source ->
            val saved = preferences.getString("resimler-$source", null)?.let { lenientJson.decodeFromString(ListSerializer(Scene.serializer()), it) }.orEmpty()
            if (saved.isNotEmpty() && preferences.getLong("gun-$source", 0) == day) return@flatMap saved
            val new = quietly { source.scenes(Http, day) }.orEmpty()
            if (new.isNotEmpty()) preferences.edit().putLong("gun-$source", day).putString("resimler-$source", lenientJson.encodeToString(ListSerializer(Scene.serializer()), new)).apply()
            new.ifEmpty { saved }
        }.shuffled()
    }
}
