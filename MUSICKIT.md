# MusicKit: playing songs that aren't in your library

When you ask your pet to play something, Code Cat tries these in order:

1. **Your library**, in the Music app (AppleScript). Works today.
2. **Apple Music's catalog**, with MusicKit (`Sources/AppleMusic.swift`). Needs the setup below and an Apple Music subscription.
   It plays from Code Cat itself, because on the Mac MusicKit only has `ApplicationMusicPlayer`
   (`SystemMusicPlayer`, which drives the Music app, is iPhone and iPad only). Pause and skip work on whichever is playing.
3. **The exact song opened in Music**, found with Apple's free iTunes Search API, for you to press play. This is what happens
   until the setup below is done, or if you say no to Apple Music access or don't subscribe.
4. A search in Music, only if all of the above fail.

The Mac asks for Apple Music access the first time step 2 is needed, never before, and only with
**Do things on your Mac** on in Settings > Advanced.

## What you need to do in your developer account

MusicKit needs no key in the app. Apple makes the token itself for an app whose bundle ID has the MusicKit App Service
turned on ([Apple's steps](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api)).

1. Go to developer.apple.com > Account > Certificates, Identifiers & Profiles > **Identifiers**, and press **+**.
2. Choose **App IDs** > **App**. Platform: macOS. Pick **Explicit** and enter a bundle ID, such as
   `com.cgnomazoid.codecat`. (The iPhone app's `com.cgnomazoid.codecat-app` belongs to that app.)
3. Open the **App Services** tab, tick **MusicKit**, and save.

That's all on Apple's side. There's no MusicKit entitlement to add to `CodeCat.entitlements`.
`build.sh` already adds the `NSAppleMusicUsageDescription` text that the Mac shows when it asks.

## Trying it

The app's bundle ID today is `local.codecat`, which isn't registered, so MusicKit can't get a token. To try it
without changing anything for anyone else:

```
cd ~/Claude/code-cat && git pull origin nightly && BUNDLE_ID=com.cgnomazoid.codecat ./build.sh
```

Then turn on Do things on your Mac, Talk to Aster, and ask "play My Only Vice". A build with a different bundle ID
starts with fresh settings and asks for permissions again. That's expected.

`"Code Cat.app/Contents/MacOS/CodeCat" --check-actions` shows whether Apple Music access is allowed and which song step 3
would open, without asking or playing anything.

## Not known yet

- **Developer ID builds.** Apple's docs don't say whether automatic tokens work for a Mac app outside the Mac App Store,
  and the Apple forums question about it has no answer. Notarized Developer ID builds carry the team ID and bundle ID
  Apple checks, so it should work, but only a test will tell. If it doesn't, step 3 still opens the song.
- **Switching the real bundle ID.** If the test works and you want MusicKit for everyone, the app's bundle ID has to change
  from `local.codecat`. That resets settings and permissions for people who already have it, unless the app copies its
  old settings across on first launch. That's a change for later, and your call.
