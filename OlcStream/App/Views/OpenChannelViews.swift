import SwiftUI

/// YouTube'suz ücretsiz televizyon satırları.
struct OpenChannelRows: View {
    var body: some View {
        ForEach(OpenChannelGroup.allCases) { GroupRow(title: $0.rawValue, count: $0.channels.count, value: $0) }
    }
}

struct OpenChannelList: View {
    let group: OpenChannelGroup

    var body: some View {
        List {
            FreeMixRow(title: "Kanallarda ne var?", cards: group.channels.map { FreeCard($0, facts: group.rawValue) }, isLive: true)
            ForEach(group.channels) { channel in
                NavigationLink(channel.name, value: PlayRequest(title: channel.name, video: .direct(channel.stream)))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Ücretsiz TV: \(group.rawValue)")
        .navigationBarTitleDisplayMode(.inline)
    }
}
