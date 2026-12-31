/// "Film ve Dizi" listesinin bölümleri, görünme sırasıyla.
enum FilmPart: CaseIterable {
    case cinema
    case films
    case actors
    case series

    /// `films` hesaplardaki film ve dizilerin, `series` yalnızca dizilerin adlarıdır.
    init(channel: String, category: String, films: Set<String>, series: Set<String>) {
        if LiveGroup.isShowChannel(channel) {
            self = .series
        } else if LiveGroup.isFilmSeriesChannel(channel) {
            self = .films
        } else if LiveGroup.isActorChannel(channel) || ActorPhotos.isActorCategory(category) {
            self = .actors
        } else if LiveGroup.mentionsShows(channel) {
            self = .series
        } else {
            let keys = channel.filmKeys
            if keys.contains(where: series.contains) {
                self = .series
            } else if keys.contains(where: films.contains) {
                self = .films
            } else if LiveGroup.mentionsShows(category), !LiveGroup.mentionsFilms(category), !LiveGroup.mentionsFilms(channel) {
                self = .series
            } else {
                self = LiveGroup.isMadeByProvider(channel) || OwnFilmChannel.isAllDay(channel) ? .films : .cinema
            }
        }
    }
}
