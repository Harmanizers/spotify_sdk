import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotify_sdk_platform_interface/spotify_sdk_platform_interface.dart';

/// The payloads the iOS serializer is held to by
/// `spotify_sdk_ios/tool/player_state_harness/run.sh`. Reading the same files
/// here is what ties the Swift payload to the Dart models.
const _payloads = '../spotify_sdk_ios/tool/player_state_harness/payloads';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('spotify_sdk');
  const contextChannel = EventChannel('player_context_subscription');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger
      ..setMockMethodCallHandler(channel, null)
      ..setMockStreamHandler(contextChannel, null);
  });

  Future<(PlayerState, PlayerContext)> decode(String name) async {
    final payload = jsonDecode(
      File('$_payloads/$name.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    messenger
      ..setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'getPlayerState'
            ? jsonEncode(payload['player_state'])
            : null,
      )
      ..setMockStreamHandler(
        contextChannel,
        MockStreamHandler.inline(
          onListen: (_, events) =>
              events.success(jsonEncode(payload['player_context'])),
        ),
      );
    final platform = MethodChannelSpotifySdk();
    return (
      (await platform.getPlayerState())!,
      await platform.subscribePlayerContext().first,
    );
  }

  test('decodes a complete player state', () async {
    final (state, context) = await decode('playlistURI');

    expect(state.isPaused, isTrue);
    expect(state.playbackSpeed, 1.0);
    expect(state.playbackPosition, 42000);
    expect(state.playbackOptions.isShuffling, isTrue);
    expect(state.playbackOptions.repeatMode, SpotifyRepeatMode.context);
    expect(state.playbackRestrictions.canSeek, isTrue);
    expect(state.track?.uri, 'spotify:track:t');
    expect(state.track?.artist.name, 'Artist');
    expect(state.track?.album.name, 'Album');
    expect(state.track?.imageUri.raw, 'spotify:image:i');
    expect(context.title, 'Context');
    expect(context.type, 'playlist');
    expect(context.uri, 'spotify:playlist:abc');
  });

  test('a missing track decodes as null', () async {
    final (state, _) = await decode('nilTrack');

    expect(state.track, isNull);
    expect(state.playbackPosition, 42000);
  });

  for (final (name, uri) in [
    ('noColonURI', 'remote-session'),
    ('emptyURI', ''),
    ('nilURI', ''),
  ]) {
    test('$name decodes as a context with an empty type', () async {
      final (state, context) = await decode(name);

      expect(context.type, '');
      expect(context.uri, uri);
      expect(state.track?.uri, 'spotify:track:t');
    });
  }

  test('missing playback options and restrictions decode as off', () async {
    final (state, _) = await decode('nilOptionsAndRestrictions');

    expect(state.playbackOptions.isShuffling, isFalse);
    expect(state.playbackOptions.repeatMode, SpotifyRepeatMode.off);
    expect(state.playbackRestrictions.canSkipNext, isFalse);
    expect(state.playbackRestrictions.canSkipPrevious, isFalse);
    expect(state.playbackRestrictions.canRepeatTrack, isFalse);
    expect(state.playbackRestrictions.canRepeatContext, isFalse);
    expect(state.playbackRestrictions.canToggleShuffle, isFalse);
    expect(state.playbackRestrictions.canSeek, isFalse);
  });

  test(
    'a missing artist, album and image decode as empty strings',
    () async {
      final (state, _) = await decode('trackMissingParts');

      expect(state.track?.uri, 'spotify:track:t');
      expect(state.track?.artist.name, '');
      expect(state.track?.artist.uri, '');
      expect(state.track?.artists.single.name, '');
      expect(state.track?.album.name, '');
      expect(state.track?.album.uri, '');
      expect(state.track?.imageUri.raw, '');
    },
  );

  test('missing artist and album names keep their uris', () async {
    final (state, _) = await decode('trackMissingStrings');

    expect(state.track?.artist.name, '');
    expect(state.track?.artist.uri, 'spotify:artist:a');
    expect(state.track?.album.name, '');
    expect(state.track?.album.uri, 'spotify:album:b');
  });
}
