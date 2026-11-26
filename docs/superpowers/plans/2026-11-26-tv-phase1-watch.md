# Sapoche on TV, phase 1: watch without an account — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On an Android / Google TV, Sapoche opens a TV interface where the owner searches YouTube, opens channels and
watches any public video full screen, ad-free, in HDR and smooth 4K, with the remote; phones and tablets are unchanged.

**Architecture:** Pure Kotlin in `native/core/.../tv/` talks to YouTube as its TV client (`TVHTML5`) and turns the answers
into plain models. A new Android channel `app.sapoche/tv` (`TvBridge.kt`) exposes it to a new Flutter interface in
`app/lib/tv/`, which `main.dart` starts instead of the music app when the device is a TV. Video plays in a native
`TvPlayerActivity` (ExoPlayer on a `SurfaceView`, native overlay controls) that reuses the app's stream resolving,
`StreamCache` and DASH manifest, with HDR allowed.

**Tech Stack:** Kotlin + kotlinx.serialization + OkHttp (native/core), Media3 1.11.1 ExoPlayer + UI (Android), Flutter
3.47 / Dart 3.13.

**Spec:** `docs/superpowers/specs/2026-11-26-tv-video-design.md` (phase 1 of 3: sign-in and the account's rows are phase 2,
write-back is phase 3, each with its own plan).

## Global Constraints

- Phones and tablets do not change: with interface mode `auto` on a non-TV device, `main.dart` runs exactly today's path.
  `flutter analyze` stays clean; `flutter test` and `cd app/android && ./gradlew :core:test :sync:test` keep passing
  (`StreamHostsTest`'s 127.0.0.2 case fails on macOS without the loopback alias; that is known and not this work).
- The iOS and web builds keep compiling: nothing in `app/lib/tv/` runs unless the TV channel says it is a TV; no
  `dart:io` use outside code paths already guarded the way the app guards them.
- Kotlin with no Android imports goes in `native/core/src/main/kotlin/app/sapoche/core/tv/`; Android code in
  `app/android/app/src/main/kotlin/app/sapoche/tv/`.
- Every text a person sees: Dart in `S` (`app/lib/strings.dart`, `_t(en, vi)`), Kotlin in `TvTexts.t(en, vi)` using
  `SapocheApp.language.value == "vi"`. English and Vietnamese both, always.
- Sapoche's name, logo, dark theme and the owner's accent colour; never YouTube's name or logo as the app's own.
- No ads, ad placements or tracking addresses are fetched or followed. Phase 1 sends no reports to YouTube at all.
- The TV client is `clientName = "TVHTML5"`, `X-YouTube-Client-Name: 7`, `clientVersion = "7.20251119.10.00"`, held in
  one constant (`TvClient.CLIENT_VERSION`); requests go to `https://www.youtube.com/youtubei/v1/<endpoint>?prettyPrint=false`.
- Committed fixtures hold no IP address, no `googlevideo.com` address, no email address, no token. A test enforces it.
- New Media3 artifacts use version 1.11.1, like the existing ones.
- Signed out, YouTube's TV home has no rows (it answers with a `feedNudgeRenderer`: "Make YouTube your own… Sign in… or
  search"); phase 1's Home shows that message and a way to Search, not made-up rows.

## Review Focus

1. **Focus after an async load.** Rows arrive after the screen is built; the remote must land on the first card, never on
   nothing. → Task 10 test `focus moves to the first card when rows arrive after the first frame`.
2. **Back from the player returns to the same card** the video was opened from, not the top of the page. → Task 10 test
   `coming back from the player keeps focus on the card that opened it`.
3. **YouTube answers something the parser does not know** (a renamed renderer, an empty `{}`, an error object): the screen
   shows an empty state with a message, never a crash. → Task 3 test `an answer with nothing known in it gives no shelves`,
   Task 11 test `a search that fails shows the message and keeps the keyboard`.
4. **A video that cannot play** (age-restricted, members-only, private, Premium: `InnertubeRefused`; or live): the player
   says so in the owner's language and Back leaves it. → Task 7 test `a refused video gives the cannot-play-here message`
   (pure part in `TvPlayback`), and `a live card opens the not-yet message without resolving`.
5. **HDR on a display without HDR:** an HDR stream must never be chosen. → Task 1 test
   `hdr streams are not picked when the display has no hdr`.

---

### Task 1: Allow HDR streams where the display shows them

**Files:**
- Modify: `native/core/src/main/kotlin/app/sapoche/core/VideoPicker.kt` (`pick`, `playable`)
- Modify: `app/android/app/src/main/kotlin/app/sapoche/StreamCache.kt:105` (`videoManifest`)
- Test: `native/core/src/test/kotlin/app/sapoche/core/VideoPickerTest.kt`

**Interfaces:**
- Produces: `VideoPicker.pick(sources, maxHeight, budgetKbps = 0, decodable = { true }, hdr: Boolean = false): VideoSource?`;
  `VideoPicker.playable(sources, decodable, hdr: Boolean = false): List<VideoSource>`;
  `StreamCache.videoManifest(videoId, maxHeight, budgetKbps, decodable, hdr: Boolean = false): String`.
  Defaults keep every existing caller (the phone) exactly as it is.

- [ ] **Step 1: Write the failing tests** in `VideoPickerTest`:
  - `hdr streams are not picked when the display has no hdr`: sources = 2160p VP9 HDR (the `isHdr` shape the existing
    tests use) + 2160p VP9 SDR; `pick(sources, 2160)` returns the SDR one.
  - `with hdr allowed the hdr stream of the same height is picked`: same sources, `pick(sources, 2160, hdr = true)` returns
    the HDR one (at equal height prefer HDR, then higher bitrate).
  - `playable keeps hdr streams only when asked`: `playable(sources, { true })` has 1, `playable(sources, { true }, hdr = true)` has 2.
- [ ] **Step 2: Run** `cd app/android && ./gradlew :core:test --tests '*VideoPickerTest*'` — expect the two new hdr=true tests to fail to compile.
- [ ] **Step 3: Add the `hdr` parameter** to `pick` and `playable` (filter `!it.isHdr` only when `!hdr`; in `pick`, among
  streams of the chosen height prefer `isHdr` when `hdr`), and pass it through `StreamCache.videoManifest` to both calls.
  Update the `pick` KDoc sentence about HDR.
- [ ] **Step 4: Run** the same command — PASS, and `./gradlew :core:test` all green apart from the known macOS case.
- [ ] **Step 5: Commit** `git commit -m "Video: HDR streams can be chosen where the display shows them"`

### Task 2: Recorded TV answers, scrubbed, and a test that keeps them clean

**Files:**
- Create: `app/tool/tv_fixture.py` (records and scrubs one answer)
- Create: `native/core/src/test/resources/tv/{home_signed_out,search,channel,next}.json`
- Create: `native/core/src/test/kotlin/app/sapoche/core/tv/TvFixturesTest.kt`

**Interfaces:**
- Produces: fixtures under `/tv/<name>.json` on the test classpath, read with
  `checkNotNull(javaClass.getResource("/tv/$name.json")).readText()` (the `MusicParserTest` pattern).

- [ ] **Step 1: Write `tv_fixture.py`** `python3 app/tool/tv_fixture.py <endpoint> '<json fields>' <out.json>`: posts to the TV
  endpoint with the Global Constraints client, then scrubs: deletes every `reelPlayerOverlayRenderer` and every key whose
  value is a URL containing `googlevideo.com`; replaces `ip=<anything>` in any string with `ip=0.0.0.0`; deletes
  `trackingParams`, `clickTrackingParams`, `visitorData`, `responseContext`; keeps at most 3 shelves and 4 items per row.
  Run it with `-I` and only stdlib.
- [ ] **Step 2: Record the four fixtures:** home `browse {"browseId":"default"}`; search `search {"query":"lofi"}`;
  channel `browse {"browseId":"UCiC2wfbkgr8DU5uOQFz9OrQ"}`; next `next {"videoId":"bYxIv2ArzHY"}`. Check each opens in
  a JSON viewer and is under 150 KB.
- [ ] **Step 3: Write `TvFixturesTest`** — `no fixture holds an ip address, a stream address, an email or a token`: for every
  file in `/tv/`, assert it matches none of `ip=(?!0\.0\.0\.0)`, `googlevideo\.com`, `[\w.+-]+@[\w-]+\.[\w.]+`, `ya29\.`,
  `"1//`. Read the folder via `javaClass.getResource("/tv")!!.toURI()` and list files.
- [ ] **Step 4: Run** `./gradlew :core:test --tests '*TvFixturesTest*'` — PASS. Temporarily add `ip=1.2.3.4` to one file, see it FAIL, undo.
- [ ] **Step 5: Commit** `git commit -m "TV: recorded answers of YouTube's TV client, scrubbed"`

### Task 3: TV models and the parser

**Files:**
- Create: `native/core/src/main/kotlin/app/sapoche/core/tv/TvModels.kt`, `TvParser.kt`
- Test: `native/core/src/test/kotlin/app/sapoche/core/tv/TvParserTest.kt`

**Interfaces:**
- Produces:
  ```kotlin
  enum class TvKind { VIDEO, SHORT, LIVE, PLAYLIST, CHANNEL }
  data class TvCard(val kind: TvKind, val id: String, val title: String, val channel: String? = null,
      val channelId: String? = null, val thumbUrl: String? = null, val duration: String? = null,
      val views: String? = null, val age: String? = null, val resumePercent: Int? = null, val badges: List<String> = emptyList())
  data class TvShelf(val title: String, val cards: List<TvCard>, val more: String? = null)
  data class TvNudge(val title: String, val text: String)
  data class TvPage(val shelves: List<TvShelf>, val nudge: TvNudge? = null)
  data class TvChannel(val id: String, val title: String, val handle: String?, val avatarUrl: String?,
      val bannerUrl: String?, val shelves: List<TvShelf>)
  data class TvWatch(val videoId: String, val title: String, val channel: String?, val channelId: String?,
      val date: String?, val related: List<TvShelf>)
  object TvParser {
      fun page(root: JsonElement): TvPage
      fun more(root: JsonElement): List<TvShelf>  // a continuation answer: shelves; an untitled one extends the asking row (R6)
      fun channel(id: String, root: JsonElement): TvChannel
      fun watch(videoId: String, root: JsonElement): TvWatch
      fun card(item: JsonElement): TvCard?          // a lockupViewModel or a tileRenderer, else null
  }
  ```
  Reuse the JSON helpers `MusicParser` uses (`at(...)`, `string()`, `elements()`), moving them to a shared file only if
  they are private today.

The two card shapes the parser reads (facts of YouTube's answers, paths relative to the card):

| | `lockupViewModel` (search) | `tileRenderer` (channel, next) |
|---|---|---|
| id | `contentId` | `contentId` |
| kind | `contentType`: `LOCKUP_CONTENT_TYPE_VIDEO`/`_MUSIC` → VIDEO, `_SHORT` → SHORT, `_PLAYLIST`, `_CHANNEL` | `contentType`: `TILE_CONTENT_TYPE_VIDEO`, `_SHORTS`, `_PLAYLIST`, `_CHANNEL` |
| live | an overlay badge with `badgeStyle == "THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE"` | `thumbnailOverlayTimeStatusRenderer.style == "LIVE"` |
| title | `metadata.lockupMetadataViewModel.title.content` | `metadata.tileMetadataRenderer.title.simpleText` (or `runs`) |
| channel | first `metadataRows[0].metadataParts[0].text.content` | first line's first run `text` |
| channelId | `rendererContext.commandContext.onLongPress…menuNavigationItemRenderer` whose text is "Go to channel" → `navigationEndpoint.browseEndpoint.browseId` | first line's first run `navigationEndpoint.browseEndpoint.browseId` |
| views / age | `metadataRows[1].metadataParts[0/1].text.content` | second line's `lineItemRenderer.text.simpleText` items |
| duration | `contentImage.thumbnailViewModel.overlays[*].thumbnailBottomOverlayViewModel.badges[0].thumbnailBadgeViewModel.text` | `header.tileHeaderRenderer.thumbnailOverlays[*].thumbnailOverlayTimeStatusRenderer.text.simpleText` |
| resume | — | `thumbnailOverlayResumePlaybackRenderer.percentDurationWatched` |
| badges ("4K", "New") | `metadataRows[*].badges[*].badgeViewModel.badgeText` | `lineItemRenderer.badge.metadataBadgeRenderer.label` |
| thumb | largest of `contentImage.thumbnailViewModel.image.sources` (playlist: `collectionThumbnailViewModel.primaryThumbnail…`) | largest of `header.tileHeaderRenderer.thumbnail.thumbnails` |

A shelf is a `shelfRenderer`: title = `headerRenderer.shelfHeaderRenderer.avatarLockup.avatarLockupRenderer.title`
(`simpleText` or joined `runs`), cards = `content.horizontalListRenderer.items`, more =
`content.horizontalListRenderer.continuations[0].nextContinuationData.continuation`. Shelves with no readable card are
dropped. Channel header: `channelHeaderRenderer.title.simpleText`, handle = first `subtitle` line item text starting with
`@`. Watch: `videoMetadataRenderer.title`, `.dateText.simpleText`, `videoOwnerRenderer` title and its browseId; related =
the shelves found anywhere under `singleColumnWatchNextResults`. Nudge: `feedNudgeRenderer.title` / `.subtitle`.

- [ ] **Step 1: Write the failing tests** (small inline JSON built from the table for exact values; fixtures for shape):
  - `a lockup video gives its id, title, channel, channel id, views, age, duration and badges` — inline lockup with the
    values of the table's example: id `bYxIv2ArzHY`, duration `5:01:09`, channel `chill chill journal`, channelId
    `UCiC2wfbkgr8DU5uOQFz9OrQ`, views `10K views`, age `1 day ago`, badges `["New","4K"]`.
  - `a lockup with the live badge is LIVE`, `a lockup short is SHORT`, `a lockup playlist is PLAYLIST`.
  - `a tile video gives the same fields, and its resume percent` — inline tile, `percentDurationWatched = 40` → 40.
  - `a tile with the LIVE time status is LIVE`.
  - `an unknown card gives null`; `an answer with nothing known in it gives no shelves` (`{}` → `TvPage(emptyList(), null)`).
  - `the signed-out home is a nudge and no shelves` (fixture `home_signed_out`): nudge title `Make YouTube your own`.
  - `search gives shelves whose cards all have an id and a title` (fixture `search`), first shelf title
    `Search results for lofi`, and at least one card of kind VIDEO and one of kind SHORT.
  - `a channel gives its title, handle and shelves` (fixture `channel`): title `chill chill journal`, handle
    `@chillchilljournal`, shelf titles include `Videos`.
  - `watch gives the title, the owner and related shelves` (fixture `next`): videoId `bYxIv2ArzHY`, related non-empty.
  - `a row continuation gives its cards and the next token` — inline answer with `continuationContents.horizontalListContinuation.items` and `continuations[0].nextContinuationData.continuation`.
- [ ] **Step 2: Run** `./gradlew :core:test --tests '*TvParserTest*'` — FAIL (unresolved references).
- [ ] **Step 3: Write `TvModels.kt` and `TvParser.kt`** to the Interfaces and the table. Every read is null-safe: a missing
  field drops the field, a card missing id or title is dropped.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "TV: models and a parser for YouTube's TV answers"`

### Task 4: The TV client

**Files:**
- Create: `native/core/src/main/kotlin/app/sapoche/core/tv/TvClient.kt`
- Test: `native/core/src/test/kotlin/app/sapoche/core/tv/TvClientTest.kt`

**Interfaces:**
- Consumes: `TvParser` (Task 3); `InnertubeTransport` shape (`suspend fun post(endpoint, headers, body): String`).
- Produces:
  ```kotlin
  class TvClient(region: () -> String = { "US" }, language: () -> String = { "en" },
      transport: InnertubeTransport = OkHttpTvTransport()) {
      suspend fun home(): TvPage                    // browse "default"
      suspend fun search(query: String): TvPage     // search
      suspend fun more(token: String): List<TvShelf> // search {continuation} (R6)
      suspend fun channel(id: String): TvChannel    // browse {browseId: id}
      suspend fun watch(videoId: String): TvWatch   // next {videoId}
      companion object { const val CLIENT_NAME = "TVHTML5"; const val CLIENT_ID = 7; const val CLIENT_VERSION = "7.20251119.10.00" }
  }
  class OkHttpTvTransport(client: OkHttpClient = OkHttpDownloader.defaultClient()) : InnertubeTransport
  ```
  `OkHttpTvTransport` posts to `https://www.youtube.com/youtubei/v1/$endpoint?prettyPrint=false` with the headers given,
  `Content-Type: application/json`, and a TV user agent constant
  `Mozilla/5.0 (ChromiumStylePlatform) Cobalt/25.lts.30.1034943-gold (unlike Gecko), Unknown_TV_Unknown_0/Unknown (Unknown, Unknown)`;
  a non-2xx answer throws `IOException("YouTube answered <code>")`.

- [ ] **Step 1: Write the failing tests** with a fake transport that records `(endpoint, headers, body)` and answers a fixture:
  - `home asks browse default as the TV client`: endpoint `browse`, body `context.client.clientName == "TVHTML5"`,
    `clientVersion == CLIENT_VERSION`, `hl` and `gl` from the lambdas, `browseId == "default"`; header
    `X-YouTube-Client-Name == "7"`; result has the nudge.
  - `search sends the words`: body `query == "lofi"`, shelves non-empty.
  - `channel and watch send their ids`; `more sends the continuation token`.
  - `the language follows the app`: `language = { "vi" }` → `hl == "vi"`.
- [ ] **Step 2: Run** `./gradlew :core:test --tests '*TvClientTest*'` — FAIL.
- [ ] **Step 3: Write `TvClient`** following `MusicClient.ask` (build `context.client`, `fields()`, parse JSON, hand to `TvParser`).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "TV: a client that asks YouTube as its TV app"`

### Task 5: Captions in the resolved streams

**Files:**
- Modify: `native/core/src/main/kotlin/app/sapoche/core/StreamResolver.kt` (`Resolved`), `InnertubePlayer.kt` (`parse`)
- Test: `native/core/src/test/kotlin/app/sapoche/core/InnertubePlayerTest.kt`, fixture `native/core/src/test/resources/<existing player fixture folder>/player_captions.json`

**Interfaces:**
- Produces: `data class CaptionTrack(val language: String, val name: String, val url: String, val auto: Boolean)`;
  `Resolved.captions: List<CaptionTrack> = emptyList()`.

- [ ] **Step 1: Check the source.** Record a `player` answer through the app's own `InnertubePlayer` (it adds the visitor
  data a bare request lacks; a bare curl answers `LOGIN_REQUIRED`) for a video with captions, e.g. a TED talk, and look
  for `captions.playerCaptionsTracklistRenderer.captionTracks`. **If the anonymous visionOS answer has none, stop this
  task**, note it in the plan's log, and leave captions to phase 2 (they come with the signed-in TV player answer); the
  player's captions menu in Task 7 is then left out.
- [ ] **Step 2: Scrub and save** the answer as `player_captions.json` (same rules as Task 2) and write the failing test
  `captions are read with their language, name and whether they are automatic`: `languageCode` → language,
  `name.simpleText` (or `runs`) → name, `baseUrl` → url (with `&fmt=vtt` appended), `kind == "asr"` → auto.
- [ ] **Step 3: Run** `./gradlew :core:test --tests '*InnertubePlayerTest*'` — FAIL.
- [ ] **Step 4: Parse them** in `InnertubePlayer.parse` into `Resolved.captions`. NewPipe's path leaves them empty.
- [ ] **Step 5: Run** — PASS; then `./gradlew :core:test` — no other test changed.
- [ ] **Step 6: Commit** `git commit -m "Streams: captions of a video are read with it"`

### Task 6: What the remote's keys do in the player (pure logic)

**Files:**
- Create: `native/core/src/main/kotlin/app/sapoche/core/tv/TvRemote.kt`
- Test: `native/core/src/test/kotlin/app/sapoche/core/tv/TvRemoteTest.kt`

**Interfaces:**
- Produces:
  ```kotlin
  enum class TvKey { OK, LEFT, RIGHT, UP, DOWN, BACK, PLAY_PAUSE, PLAY, PAUSE, FAST_FORWARD, REWIND, NEXT }
  enum class TvLayer { PICTURE, CONTROLS, MENU }  // what is on screen above the video
  sealed interface TvAction {
      data object TogglePlay : TvAction; data object Play : TvAction; data object Pause : TvAction
      data class SeekBy(val ms: Long) : TvAction; data class Show(val layer: TvLayer) : TvAction
      data object Leave : TvAction; data object PlayNext : TvAction; data object PassToControls : TvAction
  }
  object TvRemote {
      const val SEEK_MS = 10_000L
      fun action(key: TvKey, layer: TvLayer, repeatCount: Int): TvAction
      fun seekStep(repeatCount: Int): Long   // 10 s, growing while held: 10, 10, 10, 20, 30, 60 s from the 0th..5th+ repeat
  }
  ```
- [ ] **Step 1: Write the failing tests** — one per row:
  | layer | key | action |
  |---|---|---|
  | PICTURE | OK / PLAY_PAUSE | TogglePlay |
  | PICTURE | LEFT, repeat 0 | SeekBy(-10_000) |
  | PICTURE | RIGHT, repeat 5 | SeekBy(60_000) |
  | PICTURE | DOWN or UP | Show(CONTROLS) |
  | PICTURE | BACK | Leave |
  | CONTROLS | BACK | Show(PICTURE) |
  | CONTROLS | any other key | PassToControls |
  | MENU | BACK | Show(CONTROLS) |
  | any | FAST_FORWARD / REWIND | SeekBy(±seekStep(repeat)) |
  | any | NEXT | PlayNext |
- [ ] **Step 2: Run** `./gradlew :core:test --tests '*TvRemoteTest*'` — FAIL.
- [ ] **Step 3: Write `TvRemote`.**
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "TV: what each key of the remote does in the player"`

### Task 7: The native TV player

**Files:**
- Modify: `app/android/app/build.gradle.kts` (add `androidx.media3:media3-ui:1.11.1`)
- Modify: `app/android/app/src/main/AndroidManifest.xml` (declare `.tv.TvPlayerActivity`: `screenOrientation="landscape"`,
  theme fullscreen black, `configChanges` like `MainActivity`, not exported)
- Create: `app/android/app/src/main/kotlin/app/sapoche/tv/TvPlayerActivity.kt`, `TvTexts.kt`
- Modify: `app/android/app/src/main/kotlin/app/sapoche/SapocheApp.kt` (`lateinit var tv: TvClient`, made in `onCreate`
  with `region = ::phoneRegion`, `language = { language.value }`)
- Create: `app/android/app/src/main/res/layout/tv_player.xml`
- Create (pure logic, tested): `native/core/src/main/kotlin/app/sapoche/core/tv/TvPlayback.kt`
- Test: `native/core/src/test/kotlin/app/sapoche/core/tv/TvPlaybackTest.kt`

**Interfaces:**
- Consumes: `TvRemote` (Task 6), `TvClient.watch` (Task 4) through `SapocheApp.tv`, `Resolved.captions` (Task 5, if kept),
  `StreamCache.videoManifest(…, hdr)` (Task 1), `SapocheApp.mediaData.playerFactory(http)`, `SapocheMediaSourceFactory`,
  `SapocheMediaSourceFactory.uri(videoId, withVideo = true)`.
- Produces: `TvPlayerActivity.start(context: Context, card: TvCardArgs)` where
  `data class TvCardArgs(val videoId: String, val kind: String, val title: String, val channel: String?)` (Intent extras);
  the activity finishes with result extra `"videoId"` of the last video played (for focus return, Task 10).
  Pure: `object TvPlayback { fun refusal(kind: TvKind, error: Throwable?): TvRefusal? }` with
  `enum class TvRefusal { LIVE_NOT_YET, CANNOT_PLAY_HERE, NO_NETWORK }`.

- [ ] **Step 1: Write the failing pure tests** in `TvPlaybackTest`:
  - `a live card opens the not-yet message without resolving`: `refusal(TvKind.LIVE, null) == LIVE_NOT_YET`.
  - `a refused video gives the cannot-play-here message`: `refusal(VIDEO, InnertubeRefused("Sign in to confirm your age", "LOGIN_REQUIRED")) == CANNOT_PLAY_HERE`; same for status `UNPLAYABLE` and `ERROR`.
  - `the fallback library's refusals count too`: NewPipe's `ContentNotAvailableException` (and its subclasses for
    age-restricted, private, paid) → `CANNOT_PLAY_HERE`, also when it is the cause of the thrown error.
  - `no network is told apart`: an `UnknownHostException` (or one in the cause chain) → `NO_NETWORK`.
  - `a playable video has no refusal`: `refusal(VIDEO, null) == null`.
- [ ] **Step 2: Run** `./gradlew :core:test --tests '*TvPlaybackTest*'` — FAIL; **Step 3:** write `TvPlayback`; **Step 4:** PASS.
- [ ] **Step 5: Build the activity** (`TvPlayerActivity`, Android only, checked by hand):
  - Its own `ExoPlayer` built like `PlaybackService` (same `dataSourceFactory`, `SapocheMediaSourceFactory`,
    `PatientLoadErrorPolicy`; audio attributes `USAGE_MEDIA` / `AUDIO_CONTENT_TYPE_MOVIE`; no equalizer, no
    `ListenHistory`, no media session in phase 1), drawn in a `PlayerView` with `surface_type="surface_view"`,
    `use_controller="false"`. It does not touch `PlaybackService` or the music queue; if music is playing, pause it first
    through the existing pause path.
  - HDR: `hdr = display.hdrCapabilities?.supportedHdrTypes?.isNotEmpty() == true`; max height = the display mode's height
    (`display.mode.physicalHeight`), passed to the manifest call; decodable = the existing decoder check `StreamCache` uses.
  - The overlay (`tv_player.xml`): title and channel at the top; at the bottom a progress bar with time / duration and a
    row of buttons: Play/Pause, Captions (only if `captions` is non-empty), Quality (heights from `VideoPicker.heights`),
    Speed (0.5, 0.75, 1, 1.25, 1.5, 2), Start over. Shown by `TvLayer.CONTROLS`, hidden after 4 s without a key.
    Keys go through `TvRemote.action`; `PassToControls` lets Android's focus move between the buttons.
  - Refusals: on `TvPlayback.refusal(…) != null` show a centred message from `TvTexts`
    (LIVE_NOT_YET: "Live streams can't be played yet." / "Chưa phát được video trực tiếp.";
    CANNOT_PLAY_HERE: "This video can't be played here." / "Video này không phát được ở đây.";
    NO_NETWORK: "No connection. Check the network and try again." / "Không có kết nối. Hãy kiểm tra mạng rồi thử lại.")
    and Back leaves.
  - Up next: at the end, `TvClient.watch(videoId).related` first VIDEO card plays after a 10 s countdown card
    ("Up next in 10" / "Tiếp theo sau 10"), OK plays now, Back cancels and stays on the end frame.
  - Keep the screen on while playing; release the player in `onStop`.
  - Hours-long videos: `StreamCache`, `ChunkedDataSource` and the load control were sized for songs. Play a 3-hour video,
    seek to 2:50:00 and to the start; if either stalls or the buffer grows past the load control's byte target, fix the
    size assumption the log points at (`EventLog` tags `resolve`, `stream`) without changing the phone's values.
- [ ] **Step 6: Check by hand** on the Android TV emulator (Task 14 has the full list): a 4K video starts and changes
  quality; seeking with ←→ works; a live card and an age-restricted video show their messages.
- [ ] **Step 7: Commit** `git commit -m "TV: a full-screen native player with HDR and remote controls"`

### Task 8: The TV channel between Kotlin and Dart

**Files:**
- Create: `app/android/app/src/main/kotlin/app/sapoche/tv/TvBridge.kt`, `TvJson.kt`
- Modify: `app/android/app/src/main/kotlin/app/sapoche/MainActivity.kt` (`configureFlutterEngine`: register `TvBridge`)
- Create: `app/lib/tv/tv_models.dart`, `app/lib/tv/tv_backend.dart`
- Create: `app/test/tv/fake_tv_backend.dart`, `app/test/tv/tv_models_test.dart`

**Interfaces:**
- Consumes: `SapocheApp.tv` (Task 7),
  `TvPlayerActivity.start` (Task 7).
- Produces — channel `app.sapoche/tv`, methods and answers (maps as `TvJson` writes them, keys = the Kotlin field names):
  `isTv() → bool`, `home() → page`, `search({query}) → page`, `more({token}) → List<shelf>`, `channel({id}) → channel`,
  `suggest({query}) → List<String>` (existing `SapocheApp.resolver.suggest`), `voiceSearch() → String?`
  (`RecognizerIntent.ACTION_RECOGNIZE_SPEECH` with the app language; null when none or cancelled),
  `play({videoId, kind, title, channel}) → String` (the videoId of the last video played, when the player closes).
  Errors: `PlatformException(code: "network" | "youtube", message)`.
  Dart:
  ```dart
  enum TvKind { video, short, live, playlist, channel }
  class TvCard { /* fields of Kotlin TvCard */ factory TvCard.fromMap(Map<Object?, Object?> m); }
  class TvShelf { final String title; final List<TvCard> cards; final String? more; }
  class TvNudge { final String title; final String text; }
  class TvPage { final List<TvShelf> shelves; final TvNudge? nudge; }
  class TvChannelPage { final String id, title; final String? handle, avatarUrl, bannerUrl; final List<TvShelf> shelves; }
  abstract class TvBackend {
    Future<bool> isTv(); Future<TvPage> home(); Future<TvPage> search(String query);
    Future<List<TvShelf>> more(String token); Future<TvChannelPage> channel(String id);
    Future<List<String>> suggest(String query); Future<String?> voiceSearch();
    Future<String> play(TvCard card);
  }
  class ChannelTvBackend implements TvBackend { /* MethodChannel('app.sapoche/tv') */ }
  ```
  `FakeTvBackend` (test): settable answers per method, records calls, can throw.

- [ ] **Step 1: Write the failing Dart test** `tv_models_test.dart`: `a card map from Kotlin becomes a TvCard` (all fields,
  kind `"LIVE"` → `TvKind.live`), `an unknown kind is dropped from a shelf`, `a page without nudge has null nudge`.
- [ ] **Step 2: Run** `cd app && flutter test test/tv/tv_models_test.dart` — FAIL.
- [ ] **Step 3: Write `tv_models.dart`, `tv_backend.dart`, `fake_tv_backend.dart`.** `isTv` on non-Android platforms returns
  false without calling the channel.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Write `TvBridge` and `TvJson`** (Kotlin): calls run on `Dispatchers.IO` like `SapocheBridge`'s music calls;
  `isTv` = `UiModeManager.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
  packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)`; `play` starts `TvPlayerActivity` for a result and
  answers when it finishes.
- [ ] **Step 6: Run** `flutter build apk --debug` — builds.
- [ ] **Step 7: Commit** `git commit -m "TV: a channel between the TV screens and the native side"`

### Task 9: Start the TV interface on a TV

**Files:**
- Modify: `app/lib/data/app_settings.dart` (interface mode), `app/lib/main.dart`, `app/lib/strings.dart`
- Modify: `app/lib/ui/settings_page.dart` (Advanced page: one row "Interface")
- Create: `app/lib/tv/tv_app.dart`
- Test: `app/test/tv/tv_start_test.dart`

**Interfaces:**
- Consumes: `TvBackend` (Task 8).
- Produces: `enum InterfaceMode { auto, tv, phone }`, `AppSettings.interfaceMode` (+ setter, stored under
  `interface_mode`), `bool useTvInterface({required InterfaceMode mode, required bool isTv})`
  (`tv` → true, `phone` → false, `auto` → isTv), `class TvApp extends StatelessWidget { TvApp({required TvBackend tv, required Backend backend, required AppSettings settings, required UpdateController update}); }`.

- [ ] **Step 1: Write the failing tests**: `useTvInterface follows the mode and the device` (all six combinations);
  `the interface mode is remembered` (set `tv`, reload `AppSettings`, read `tv`).
- [ ] **Step 2: Run** `flutter test test/tv/tv_start_test.dart` — FAIL.
- [ ] **Step 3: Implement.** In `main.dart`, right after `final settings = await AppSettings.load();`, if
  `useTvInterface(mode: settings.interfaceMode, isTv: await ChannelTvBackend().isTv())`, run `TvApp` and return before
  the room, library, stickers and sync set-up. Everything above that line (backend, error log, cover cache, frames) runs
  for both. The settings row: "Interface" / "Giao diện" with "Automatic" / "TV" / "Phone and tablet"
  ("Tự động" / "TV" / "Điện thoại và máy tính bảng"), help "Takes effect the next time the app opens." / "Có hiệu lực từ
  lần mở app sau.". `TvApp` for now shows an empty `TvShell` placeholder (Task 10 fills it) with Sapoche's dark theme and
  the owner's accent colour.
- [ ] **Step 4: Run** the test — PASS; `flutter test` — all pass; `flutter analyze` — no issues.
- [ ] **Step 5: Commit** `git commit -m "TV: the TV interface starts on a TV, or when chosen in Settings"`

### Task 10: The TV shell: side menu, rows, cards and focus

**Files:**
- Create: `app/lib/tv/tv_shell.dart`, `app/lib/tv/tv_row.dart`, `app/lib/tv/tv_card_view.dart`, `app/lib/tv/tv_focus.dart`
- Test: `app/test/tv/tv_shell_test.dart`

**Interfaces:**
- Consumes: `TvBackend`, `TvShelf`, `TvCard` (Task 8).
- Produces:
  `class TvShell` (menu: Home, Search, Settings; phase 2 adds Subscriptions and Library), `enum TvSection { home, search, settings }`;
  `class TvRows extends StatefulWidget { TvRows({required List<TvShelf> shelves, required TvBackend tv, required void Function(TvCard) onOpen, Widget? header}); }`
  (vertical list of `TvRow`; when focus is within 2 rows of the last row, loads the first not-yet-used `more` token from
  the top: an untitled returned shelf adds its cards to the row whose token it was, titled shelves are added at the
  bottom; each token is used once (R6));
  `class TvCardView` (16:9 thumbnail with duration badge, red resume bar at `resumePercent`, LIVE badge, title in 2 lines,
  channel · views · age in 1 line; focused = scale 1.08 and a 3 px outline in the accent colour, 120 ms);
  `Future<void> openCard(BuildContext, TvBackend, TvCard)` — VIDEO/SHORT/LIVE → `tv.play`, CHANNEL → channel page
  (Task 12). PLAYLIST cards are left out of rows in phase 1 (their ids include YouTube's mixes, `RD…`, which need the
  playlist pages of phase 2); a row left with no card is dropped.
- Focus rules: `←` from a row's first card focuses the menu (which widens to show labels); `→` from the menu returns to
  the card that had focus; ↑↓ move between rows keeping the horizontal position as close as possible; the focused row
  scrolls so the card is fully visible. Back: in a page → focus the menu; on the menu (not Home) → Home; on Home's menu →
  a dialog "Leave Sapoche?" / "Thoát Sapoche?" with Leave / Stay.

- [ ] **Step 1: Write the failing widget tests** (`FakeTvBackend`, `tester.sendKeyEvent(LogicalKeyboardKey.arrowRight)` etc.):
  - `focus moves to the first card when rows arrive after the first frame`.
  - `right and down move along and between rows`.
  - `left from the first card opens the menu, right comes back to the same card`.
  - `coming back from the player keeps focus on the card that opened it` (fake `play` completes; the same card is focused).
  - `back on Home's menu asks before leaving`.
  - `playlist cards are not shown and an emptied row is dropped`.
  - `more rows load when focus nears the bottom, once per token` (fake `more` called once with the first shelf's token;
    its titled shelves appear below, an untitled one extends that row).
- [ ] **Step 2: Run** `flutter test test/tv/tv_shell_test.dart` — FAIL.
- [ ] **Step 3: Implement** with `Focus`/`FocusTraversalGroup` and `Shortcuts`/`Actions` for `LogicalKeyboardKey.select`,
  `enter`, `gameButtonA` (OK) and `goBack`/`escape` (Back). Thumbnails through the app's existing cached image path,
  decoded at card size.
- [ ] **Step 4: Run** — PASS; `flutter analyze` — clean.
- [ ] **Step 5: Commit** `git commit -m "TV: side menu, rows and cards moved through with the remote"`

### Task 11: Home and Search

**Files:**
- Create: `app/lib/tv/tv_home.dart`, `app/lib/tv/tv_search.dart`, `app/lib/tv/tv_keyboard.dart`; modify `app/lib/strings.dart`
- Test: `app/test/tv/tv_home_search_test.dart`

**Interfaces:**
- Consumes: `TvRows`, `openCard` (Task 10), `TvBackend.home/search/suggest/voiceSearch` (Task 8), `RecentSearches`
  (existing, for the last searches).
- Produces: `class TvHome`, `class TvSearch`, `class TvKeyboard extends StatelessWidget { TvKeyboard({required ValueChanged<String> onChanged, required VoidCallback onSearch, required String text}); }`.

- [ ] **Step 1: Write the failing tests**:
  - `signed out, home shows the nudge and a search button`: fake home = nudge only → title and text shown, a focused
    button "Search" / "Tìm kiếm" opens Search. (Phase 2 adds the sign-in button.)
  - `home with shelves shows rows` (for phase 2 readiness): fake home with 2 shelves → 2 rows.
  - `typing on the keyboard asks for suggestions and OK on one searches it`.
  - `a search shows its rows and the first card takes focus`.
  - `a search that fails shows the message and keeps the keyboard` (fake throws `network`: "No connection…" text, keyboard still focusable).
  - `the microphone fills the words and searches` (fake `voiceSearch` → "lofi").
- [ ] **Step 2: Run** `flutter test test/tv/tv_home_search_test.dart` — FAIL.
- [ ] **Step 3: Implement.** Keyboard: a grid a–z, 0–9, space, delete, clear, and (when `S.current == 'vi'`) a row of
  Vietnamese letters ă â đ ê ô ơ ư with the five tone marks applied to the last vowel; suggestions in a column on the
  right; results below as `TvRows`. Recent searches shown when the field is empty. Microphone button only when
  `voiceSearch` is supported (first call returning null without a recognizer hides it).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "TV: Home and Search"`

### Task 12: Channel page

**Files:**
- Create: `app/lib/tv/tv_channel.dart`; modify `app/lib/strings.dart`
- Test: `app/test/tv/tv_channel_test.dart`

**Interfaces:**
- Consumes: `TvBackend.channel`, `TvRows`, `openCard`.
- Produces: `class TvChannelScreen extends StatefulWidget { TvChannelScreen({required TvBackend tv, required String channelId}); }`,
  opened by `openCard` for CHANNEL cards and from the player's channel name (phase 3).

- [ ] **Step 1: Write the failing tests**: `a channel shows its banner, name, handle and rows`; `back leaves the channel to the card that opened it`;
  `a channel that fails to load says so and Back still leaves`.
- [ ] **Step 2: Run** `flutter test test/tv/tv_channel_test.dart` — FAIL.
- [ ] **Step 3: Implement**: header (banner faded into the background, avatar, name, handle; Subscribe is phase 3), then `TvRows`.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "TV: channel pages"`

### Task 13: TV settings and updates

**Files:**
- Create: `app/lib/tv/tv_settings.dart`; modify `app/lib/strings.dart`
- Test: `app/test/tv/tv_settings_test.dart`

**Interfaces:**
- Consumes: `AppSettings` (language, accent colour, interface mode), `UpdateController` (existing: what is available, install).
- Produces: `class TvSettings` — rows: Language, Accent colour (the existing accent choices as a row of swatches),
  Interface (Task 9's three choices), Video quality ceiling (Auto, 2160p, 1440p, 1080p, 720p; stored in the existing
  `video_height` preference), Updates (current version; when one is available: version, notes in the app language,
  "Install" / "Cài đặt"), About (version, a line that this is a personal project not made by YouTube).

- [ ] **Step 1: Write the failing tests**: `an available update shows its version and notes, and Install starts it`
  (fake update controller state); `changing the accent colour changes the focus outline colour`; `every row is reachable
  with up and down`.
- [ ] **Step 2: Run** `flutter test test/tv/tv_settings_test.dart` — FAIL.
- [ ] **Step 3: Implement**, reusing `UpdateController` and its install path; Android's "install unknown apps" prompt is
  the system's own and is reachable with the remote.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "TV: settings and updates"`

### Task 14: Whole check

- [ ] **Step 1:** `cd app && flutter analyze` — "No issues found!".
- [ ] **Step 2:** `cd app && flutter test` — all pass (the existing 1,953 and the new TV tests).
- [ ] **Step 3:** `cd app/android && JAVA_HOME=$(/usr/libexec/java_home -v 17) ./gradlew :core:test :sync:test` — all pass apart from the known macOS `StreamHostsTest` case.
- [ ] **Step 4:** `cd app && flutter build apk --debug` and `flutter build ios --release --no-codesign` — both build.
- [ ] **Step 5: By hand on an Android TV emulator** (API 34, 1080p; create with `avdmanager` from the `android-tv` system image) and, if possible, the owner's TV:
  1. The app opens on Home with the nudge; Search, type "lofi", results appear; OK on a video plays it full screen.
  2. A 4K video reaches 2160p on a 4K display (Quality menu shows it); on the 1080p emulator 1080p is the top.
  3. ←→ seek 10 s, held seeks faster; ↓ shows controls; Back hides them, Back again returns to the same card.
  4. A live card shows "Live streams can't be played yet."; an age-restricted video shows "This video can't be played here."
  5. A channel card opens the channel; its rows play.
  6. At the end of a video, Up next counts down; Back cancels.
  7. A 3-hour video seeks to near its end and back without stalling.
  8. Settings: switch language to Vietnamese, every TV text changes.
  9. On a phone emulator, the music app opens exactly as before; Settings > Advanced > Interface = TV switches after restart.
- [ ] **Step 6: Commit** any fixes found, each with its own message.
