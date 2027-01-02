package com.olcayaksoy01.olcstream.core

/** Sayfalardaki hava ve saat satırının yeri. `phone`: iPhone yedeğindeki adı. */
enum class PageSpot(val phone: String, val title: String) {
    AboveBar("aboveBar", "En üstte"), Top("top", "Üst düğmelerin altında"), Bottom("bottom", "En altta"), Hidden("hidden", "Kapalı")
}

/** İzlerken hava ve saatin görüntüdeki yeri. */
enum class PlayerSpot(val phone: String, val title: String) {
    Automatic("automatic", "Kendiliğinden"), TopStart("topLeading", "Sol üst"), Top("top", "Üst orta"), TopEnd("topTrailing", "Sağ üst"),
    BottomStart("bottomLeading", "Sol alt"), Bottom("bottom", "Alt orta"), BottomEnd("bottomTrailing", "Sağ alt"), Hidden("hidden", "Kapalı")
}

/** İzlerken hesabın bağlantı sayısının durduğu köşe. */
enum class ConnectionSpot(val phone: String, val title: String) { TopStart("solUst", "Sol üst"), TopEnd("sagUst", "Sağ üst"), BottomStart("solAlt", "Sol alt"), BottomEnd("sagAlt", "Sağ alt") }
