import Foundation
import SpotifyiOS

// A trap ends the process before stdout would flush.
setvbuf(stdout, nil, _IONBF, 0)

func fullTrack() -> FakeTrack {
    let artist = FakeArtist()
    artist.nameValue = "Artist"
    artist.uriValue = "spotify:artist:a"
    let album = FakeAlbum()
    album.nameValue = "Album"
    album.uriValue = "spotify:album:b"
    let track = FakeTrack()
    track.nameValue = "Song"
    track.uriValue = "spotify:track:t"
    track.artistValue = artist
    track.albumValue = album
    track.imageIdentifierValue = "spotify:image:i"
    track.durationValue = 1000
    return track
}

func state(contextURI: NSURL?, track: FakeTrack? = fullTrack()) -> FakePlayerState {
    let state = FakePlayerState()
    state.contextTitleValue = "Context"
    // KVC keeps the NSURL as is; a Swift assignment would round-trip it through URL.
    state.setValue(contextURI, forKey: "contextURIValue")
    state.trackValue = track
    state.optionsValue = FakeOptions()
    state.restrictionsValue = FakeRestrictions()
    return state
}

let playlist = "spotify:playlist:abc"

let cases: [String: () -> FakePlayerState] = [
    "playlistURI": { state(contextURI: NSURL(string: playlist)) },
    "noColonURI": { state(contextURI: NSURL(string: "remote-session")) },
    "emptyURI": { state(contextURI: NSURL(string: "")) },
    "nilURI": { state(contextURI: nil) },
    "trackMissingParts": {
        let track = fullTrack()
        track.artistValue = nil
        track.albumValue = nil
        track.imageIdentifierValue = nil
        return state(contextURI: NSURL(string: playlist), track: track)
    },
    "trackMissingStrings": {
        let track = fullTrack()
        track.artistValue?.nameValue = nil
        track.albumValue?.nameValue = nil
        return state(contextURI: NSURL(string: playlist), track: track)
    },
    "nilOptionsAndRestrictions": {
        let s = state(contextURI: NSURL(string: playlist))
        s.optionsValue = nil
        s.restrictionsValue = nil
        return s
    },
    "nilTrack": { state(contextURI: NSURL(string: playlist), track: nil) },
]

func fail(_ message: String) -> Never {
    print(message)
    exit(1)
}

if CommandLine.arguments.count < 2 {
    print(cases.keys.sorted().joined(separator: "\n"))
    exit(0)
}

guard CommandLine.arguments.count == 3 else { fail("usage: <case> <payload file>") }
let name = CommandLine.arguments[1]
let payloadPath = CommandLine.arguments[2]
guard let makeState = cases[name] else { fail("unknown case \(name)") }

// Text, not a dictionary comparison: NSNumber calls true and 1 equal, and Dart
// hard-casts each of these to bool or num.
func canonical(_ object: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted]),
          let text = String(data: data, encoding: .utf8) else { fail("cannot serialize \(object)") }
    return text
}

// Through the JSON string the plugin sends, so a value that does not serialize fails here too.
func sent(_ label: String, _ dictionary: [String : Any]) -> Any {
    let json = dictionary.json
    guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) else { fail("\(label) is not JSON: \(json)") }
    return object
}

guard let payload = FileManager.default.contents(atPath: payloadPath),
      let expected = try? JSONSerialization.jsonObject(with: payload) else { fail("cannot read \(payloadPath)") }

let playerState = makeState()
let actual: [String : Any] = [
    "player_state": sent("player_state", State.playerStateDictionary(playerState)),
    "player_context": sent("player_context", State.playerContextDictionary(playerState)),
]

if canonical(actual) != canonical(expected) {
    fail("emitted \(canonical(actual))\nexpected \(canonical(expected))")
}
print("matches \(name).json")
