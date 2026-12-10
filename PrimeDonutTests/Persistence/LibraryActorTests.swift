import Testing
import Foundation
import SwiftData
#if canImport(PrimeDonutCore)
@testable import PrimeDonutCore
#else
@testable import PrimeDonut
#endif

struct LibraryActorTests {
    private func makeInMemoryContainer() throws -> ModelContainer {
        try PersistenceContainer.makeContainer(inMemoryOnly: true)
    }

    @Test func syncMirrorPlaylistCreatesAndReplacesEntriesPreservingSharedTrackInMixedPlaylist() async throws {
        let container = try makeInMemoryContainer()
        let actor = LibraryActor(modelContainer: container)

        let sharedDTO = RemoteTrackDTO(
            platform: .netease,
            externalTrackID: "nc-100",
            title: "晴天",
            artist: "周杰倫",
            album: "葉惠美",
            durationSeconds: 269,
            isrc: "TWK230301001"
        )
        let removedDTO = RemoteTrackDTO(
            platform: .netease,
            externalTrackID: "nc-200",
            title: "七里香",
            artist: "周杰倫",
            album: "七里香",
            durationSeconds: 299
        )
        let mirrorDTO = RemotePlaylistDTO(
            platform: .netease,
            externalPlaylistID: "pl-netease-1",
            name: "華語精選"
        )

        let mirrorID = try await actor.syncMirrorPlaylist(mirrorDTO, tracks: [sharedDTO, removedDTO])
        let initialTracks = try await actor.fetchAllTrackSnapshots()
        let sharedTrack = try #require(initialTracks.first(where: { $0.bindings.first?.externalTrackID == "nc-100" }))

        let mixedID = try await actor.createCustomPlaylist(name: "跨平台混編", initialTrackIDs: [sharedTrack.id])

        // Re-sync mirror playlist with only removedDTO (sharedDTO removed from mirror)
        _ = try await actor.syncMirrorPlaylist(mirrorDTO, tracks: [removedDTO])

        let mirrorTracksAfter = try await actor.fetchPlaylistTrackSnapshots(playlistID: mirrorID)
        #expect(mirrorTracksAfter.count == 1)
        #expect(mirrorTracksAfter.first?.title == "七里香")

        // Critical invariant (Review Focus #3): sharedTrack & mixed playlist entry survive!
        let mixedTracksAfter = try await actor.fetchPlaylistTrackSnapshots(playlistID: mixedID)
        #expect(mixedTracksAfter.count == 1)
        #expect(mixedTracksAfter.first?.id == sharedTrack.id)
        #expect(mixedTracksAfter.first?.title == "晴天")
    }

    @Test func rejectsDirectMutationOnReadOnlyMirrorPlaylist() async throws {
        let container = try makeInMemoryContainer()
        let actor = LibraryActor(modelContainer: container)

        let trackDTO = RemoteTrackDTO(
            platform: .spotify,
            externalTrackID: "sp-1",
            title: "Night Drive",
            artist: "Donut",
            album: "LP",
            durationSeconds: 180
        )
        let mirrorDTO = RemotePlaylistDTO(
            platform: .spotify,
            externalPlaylistID: "sp-pl-1",
            name: "Spotify Mirror"
        )
        let mirrorID = try await actor.syncMirrorPlaylist(mirrorDTO, tracks: [trackDTO])
        let track = try #require(try await actor.fetchAllTrackSnapshots().first)

        await #expect(throws: LibraryError.readOnlyMirrorPlaylist) {
            try await actor.addTracks([track.id], toCustomPlaylist: mirrorID)
        }
        let entryID = try #require(try await actor.fetchPlaylistEntryIDs(playlistID: mirrorID).first)
        await #expect(throws: LibraryError.readOnlyMirrorPlaylist) {
            try await actor.removeEntry(entryID, fromCustomPlaylist: mirrorID)
        }
    }

    @Test func duplicateAsCustomPlaylistCreatesEditableCopy() async throws {
        let container = try makeInMemoryContainer()
        let actor = LibraryActor(modelContainer: container)

        let tracks = [
            RemoteTrackDTO(platform: .youtubeMusic, externalTrackID: "yt-1", title: "One", artist: "A", album: "", durationSeconds: 120),
            RemoteTrackDTO(platform: .youtubeMusic, externalTrackID: "yt-2", title: "Two", artist: "B", album: "", durationSeconds: 140)
        ]
        let mirrorDTO = RemotePlaylistDTO(platform: .youtubeMusic, externalPlaylistID: "yt-pl-1", name: "YT List")
        let mirrorID = try await actor.syncMirrorPlaylist(mirrorDTO, tracks: tracks)

        let copyID = try await actor.duplicateAsCustomPlaylist(mirrorPlaylistID: mirrorID, newName: "My Mix")
        let isMirror = try await actor.isMirrorPlaylist(playlistID: copyID)
        let copyTracks = try await actor.fetchPlaylistTrackSnapshots(playlistID: copyID)

        #expect(isMirror == false)
        #expect(copyTracks.map(\.title) == ["One", "Two"])

        let firstEntryID = try #require(try await actor.fetchPlaylistEntryIDs(playlistID: copyID).first)
        try await actor.removeEntry(firstEntryID, fromCustomPlaylist: copyID)
        let remaining = try await actor.fetchPlaylistTrackSnapshots(playlistID: copyID)
        #expect(remaining.map(\.title) == ["Two"])
    }

    @Test func toggleFavoriteAttachBindingAndRecordPlayback() async throws {
        let container = try makeInMemoryContainer()
        let actor = LibraryActor(modelContainer: container)

        let trackID = try await actor.upsertTracks([
            RemoteTrackDTO(platform: .local, externalTrackID: "loc-1", title: "Demo", artist: "Artist", album: "Album", durationSeconds: 90)
        ]).first!

        let fav1 = try await actor.toggleFavorite(trackID: trackID)
        #expect(fav1 == true)
        let fav2 = try await actor.toggleFavorite(trackID: trackID)
        #expect(fav2 == false)

        let altBinding = TrackSourceBinding(platform: .appleMusic, externalTrackID: "am-999", durationSeconds: 90, confidence: 0.96)
        try await actor.attachBinding(altBinding, toTrack: trackID, setOverride: true)
        let snapshot = try #require(try await actor.fetchTrackSnapshot(trackID: trackID))
        #expect(snapshot.preferredOverrideSource == .appleMusic)
        #expect(snapshot.bindings.contains(where: { $0.platform == .appleMusic && $0.externalTrackID == "am-999" }))

        try await actor.recordPlayback(trackID: trackID, playedSource: .appleMusic)
        let history = try await actor.fetchRecentHistory(limit: 10)
        #expect(history.count == 1)
        #expect(history.first?.playedSource == .appleMusic)
        let updatedSnapshot = try #require(try await actor.fetchTrackSnapshot(trackID: trackID))
        #expect(updatedSnapshot.playCount == 1)
    }

    @Test func deleteCustomPlaylistAndReorderEntries() async throws {
        let container = try makeInMemoryContainer()
        let actor = LibraryActor(modelContainer: container)

        let ids = try await actor.upsertTracks([
            RemoteTrackDTO(platform: .local, externalTrackID: "a", title: "First", artist: "X", durationSeconds: 60),
            RemoteTrackDTO(platform: .local, externalTrackID: "b", title: "Second", artist: "X", durationSeconds: 60)
        ])
        let customID = try await actor.createCustomPlaylist(name: "Mix", initialTrackIDs: ids)

        try await actor.moveEntry(fromOffsets: IndexSet(integer: 0), toOffset: 2, inCustomPlaylist: customID)
        let reordered = try await actor.fetchPlaylistTrackSnapshots(playlistID: customID)
        #expect(reordered.map(\.title) == ["Second", "First"])

        try await actor.deleteCustomPlaylist(playlistID: customID)
        await #expect(throws: LibraryError.playlistNotFound) {
            _ = try await actor.fetchPlaylistTrackSnapshots(playlistID: customID)
        }
    }
}
