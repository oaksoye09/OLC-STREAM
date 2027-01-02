import StreamCore
import SwiftUI

/// YouTube'suz ücretsiz televizyon satırları.
struct OpenChannelRows: View {
    var body: some View {
        ForEach(OpenChannelGroup.allCases) { GroupRow(title: $0.shownValue, count: $0.channels.count, value: $0) }
    }
}

struct OpenChannelList: View {
    let group: OpenChannelGroup

    var body: some View {
        List {
            FreeMixRow(title: tr("Kanallarda ne var?"), cards: group.channels.map { FreeCard($0, facts: group.shownValue) }, isLive: true)
            ForEach(group.channels) { channel in
                NavigationLink(channel.name, value: PlayRequest(title: channel.name, video: .direct(channel.stream)))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(tr("Ücretsiz TV: \(group.shownValue)"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
