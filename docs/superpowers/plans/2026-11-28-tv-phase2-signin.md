# Sapoche on TV, phase 2: sign in by code, and the account's rows — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On the TV, the owner signs in with a code entered on their phone, and Home, Subscriptions and Library show
their real YouTube account (home rows, subscriptions feed, history, Watch later, liked videos, their playlists).

**Architecture:** A pure-Kotlin `TvAuth` (native/core) does YouTube TV's device-code sign-in and token refresh;
Android keeps the refresh token encrypted with an Android Keystore key (`TvAccountStore`) and hands an access token to
`TvClient`, which adds `Authorization: Bearer …` to its TV-client requests. The Flutter TV screens gain a sign-in
screen, Subscriptions and Library sections, and a playlist page. Streams stay anonymous (phase 1's resolver).
Nothing is written back to the account (phase 3).

**Tech Stack:** Kotlin + kotlinx.serialization + OkHttp, Android Keystore (AES/GCM), Flutter 3.47 / Dart 3.13, the
app's existing `qr` package.

**Spec:** `docs/superpowers/specs/2026-11-26-tv-video-design.md` (phase 2; sections "The account", "YouTube TV data").
Phase 1's plan, for the code it built: `docs/superpowers/plans/2026-11-26-tv-phase1-watch.md`.

## Global Constraints

- Phones and tablets do not change; `flutter analyze` clean; `flutter test` and `./gradlew :core:test :sync:test` pass
  (StreamHostsTest's 127.0.0.2 case fails on macOS — known).
- Sign-in endpoints (checked 2026-11-27: a device code was issued):
  - client id and secret are read at run time from `https://www.youtube.com/tv` (TV user agent): the first match of
    `clientId:"([^"]+)",u:"([^"]+)"`; the last good pair is cached and used when the page cannot be read.
  - device code: `POST https://www.youtube.com/o/oauth2/device/code`, JSON `{client_id, scope:"http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content", device_id:<a UUID kept per install>, device_model:"ytlr::"}` → `{device_code, user_code, verification_url, expires_in, interval}`; the verification URL is `https://www.google.com/device`.
  - poll: `POST https://www.youtube.com/o/oauth2/token`, JSON `{client_id, client_secret, code:<device_code>, grant_type:"http://oauth.net/grant_type/device/1.0"}`; answers `{access_token, refresh_token, expires_in}` or `{error: authorization_pending | slow_down | expired_token | access_denied}`.
  - refresh: same URL, `{client_id, client_secret, refresh_token, grant_type:"refresh_token"}`.
  - sign out: `POST https://oauth2.googleapis.com/revoke?token=<refresh_token>`, then forget everything.
- The refresh token and access token never appear in logs (`EventLog`, `CrashLog`, debug detail lines), in the app's own
  backup (`LibraryBackup`), in SharedPreferences unencrypted, or on the channel to Dart. The manifest's
  `allowBackup="false"` stays.
- The owner's own data never enters the repository: signed-in fixtures are recorded by the owner running a tool, and
  scrubbed (every text, id, avatar and thumbnail replaced by placeholders) before they are written.
- Every text a person sees in EN and VI (`S` in Dart, `TvTexts` in Kotlin). Sapoche's look, never YouTube's logo.
- No write-back in this phase: no watch-history reports, likes or subscribes.

## Review Focus

1. **The access token expires mid-session** (after ~1 h): a 401 refreshes once and retries the request; a refresh that
   fails signs out quietly and Home shows the nudge with Sign in — never an error screen loop. → Task 4 test
   `a 401 refreshes once and retries`, `a refused refresh signs out`.
2. **The code expires on screen** (30 min) or the person refuses on the phone: the sign-in screen says so and offers a
   new code; Back returns to Home signed out. → Task 6 tests.
3. **The network drops while waiting for approval:** polling goes on (with the server's interval, +5 s on
   `slow_down`) and does not fail the sign-in. → Task 1 test `slow_down lengthens the interval`, Task 5 test.
4. **Sign out** revokes, forgets the tokens and returns every screen to its signed-out state. → Task 5, Task 6 tests.
5. **A signed-in answer with a shape the parser does not know** (YouTube changes): empty rows with a message, never a
   crash. → Task 3 test `an unknown signed-in answer gives no shelves`.

---

### Task 1: YouTube TV device sign-in (pure Kotlin)

**Files:**
- Create: `native/core/src/main/kotlin/app/sapoche/core/tv/TvAuth.kt`
- Test: `native/core/src/test/kotlin/app/sapoche/core/tv/TvAuthTest.kt`, fixture `native/core/src/test/resources/tv/tv_page_snippet.html` (a few lines with a made-up `clientId:"test-id.apps.googleusercontent.com",u:"test-secret"`)

**Interfaces:**
- Produces:
  ```kotlin
  data class TvClientCredentials(val id: String, val secret: String)
  data class TvDeviceCode(val deviceCode: String, val userCode: String, val verificationUrl: String,
      val expiresInSec: Int, val intervalSec: Int)
  data class TvTokens(val accessToken: String, val refreshToken: String, val expiresAtMs: Long)
  sealed interface TvPoll {
      data object Pending : TvPoll; data class SlowDown(val intervalSec: Int) : TvPoll
      data class Approved(val tokens: TvTokens) : TvPoll
      data object Expired : TvPoll; data object Denied : TvPoll
  }
  fun interface TvAuthTransport { suspend fun post(url: String, json: String): Pair<Int, String> }  // status, body
  class TvAuth(transport: TvAuthTransport, page: suspend () -> String, cached: TvClientCredentials?, now: () -> Long) {
      suspend fun credentials(): TvClientCredentials      // from the page, else cached, else IOException
      suspend fun deviceCode(deviceId: String): TvDeviceCode
      suspend fun poll(code: TvDeviceCode): TvPoll
      suspend fun refresh(refreshToken: String): TvTokens   // throws TvSignedOut on 400/401 invalid_grant
      suspend fun revoke(refreshToken: String)
      companion object { fun parseCredentials(page: String): TvClientCredentials? }
  }
  class TvSignedOut(message: String) : Exception(message)
  ```
  `expiresAtMs = now() + expires_in * 1000`. A refresh answer without `refresh_token` keeps the old one.

- [ ] **Step 1: Write the failing tests** (fake transport recording `(url, json)`):
  `credentials are read from the TV page` (snippet → test-id/test-secret); `the cached pair is used when the page has none`;
  `a device code request sends the client id, scope, device id and model` (exact JSON values from Global Constraints) and parses the answer;
  `pending, slow_down, expired and denied are told apart` (slow_down → `SlowDown(interval + 5)`);
  `approval gives tokens with their expiry`; `a refresh keeps the old refresh token when none comes back`;
  `a refused refresh is TvSignedOut`; `revoke posts the token to the revoke URL`.
- [ ] **Step 2: Run** `./gradlew :core:test --tests '*TvAuthTest*'` (JAVA_HOME 17, from app/android) — FAIL (unresolved).
- [ ] **Step 3: Implement** `TvAuth.kt`; no logging of any token or code value.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "TV: sign in to YouTube with a code, as its TV app does"`

### Task 2: A tool the owner runs to record signed-in answers, scrubbed

**Files:**
- Create: `app/tool/tv_signin_fixture.py`, `app/tool/test_tv_scrub.py`
- Modify: `native/core/src/test/kotlin/app/sapoche/core/tv/TvFixturesTest.kt` (the new fixtures are scanned too)

**Interfaces:**
- Produces fixtures (written by the owner's run, then committed): `native/core/src/test/resources/tv/signed_in/{home,subscriptions,history,library,watch_later,liked,playlist}.json`
  and `signed_in/browse_ids.txt` (which browse id gave which answer).

- [ ] **Step 1: Write `tv_signin_fixture.py`** (stdlib only, run with `python3 -I`): does Task 1's device flow (prints
  the code and URL, polls), keeps the tokens in memory only, then asks the TV client (`TVHTML5`, Phase 1's version and
  user agent) with `Authorization: Bearer`: `browse` for `default` (home), `FEsubscriptions`, `FEhistory`,
  `FElibrary`, `VLWL`, `VLLL`, and the first playlist id found in the library answer; records `browse_ids.txt`; revokes
  the token at the end (also on Ctrl-C).
- [ ] **Step 2: Write the scrubber** (`scrub(answer) -> answer`, in the same file) and its test `test_tv_scrub.py` on a
  synthetic answer: every string under keys `text`, `simpleText`, `content`, `label`, `accessibilityData`, `title`
  becomes `"Text <n>"` (stable per original string); every `videoId`, `contentId`, `playlistId`, `browseId`,
  `channelId` becomes a stable fake (`v0000000001`, `PL0000000001`, `UC0000000000000000000001`); every URL becomes
  `https://example.invalid/<n>`; tracking/ads/`responseContext`/`frameworkUpdates` keys are dropped; Phase 1's rules
  (no `ip=`, googlevideo, email, `ya29.`, `"1//`) hold. Rows are trimmed like Phase 1's tool.
- [ ] **Step 3: Run** `python3 -I app/tool/test_tv_scrub.py` — PASS; extend `TvFixturesTest` so it scans
  `/tv/signed_in/` too (and fails on any 11-character id that is not a fake).
- [ ] **Step 4: Commit the tool** `git commit -m "TV: a tool to record signed-in answers, scrubbed"`.
- [ ] **Step 5: STOP for the owner:** the controller asks the owner to run
  `python3 -I app/tool/tv_signin_fixture.py` and approve the code on their phone. Then check the fixtures pass
  `TvFixturesTest` and commit them `git commit -m "TV: scrubbed signed-in answers"`.

### Task 3: Read the signed-in answers

**Files:**
- Modify: `native/core/src/main/kotlin/app/sapoche/core/tv/TvParser.kt`, `TvModels.kt`
- Test: `native/core/src/test/kotlin/app/sapoche/core/tv/TvParserSignedInTest.kt`

**Interfaces:**
- Consumes: Task 2's fixtures and `browse_ids.txt`.
- Produces: `data class TvPlaylist(val id: String, val title: String, val cards: List<TvCard>, val more: String?)`;
  `TvParser.playlist(id: String, root: JsonElement): TvPlaylist`. Home, subscriptions, history, library, Watch later and
  liked are `TvParser.page(root)` (adapt `page` to the shapes the fixtures show; PLAYLIST cards in library rows keep
  their playlist id in `TvCard.id`).
- [ ] **Step 1: Write the failing tests** against the fixtures: for home, subscriptions, history, library, watch_later,
  liked: `gives shelves whose cards all have an id and a title` and at least one VIDEO card (library: at least one
  PLAYLIST card); playlist: id, a title, cards; `an unknown signed-in answer gives no shelves` (`{"contents":{}}`).
- [ ] **Step 2–4:** run (FAIL), adapt the parser to the recorded shapes (no network), run (PASS); Phase 1's parser tests still pass.
- [ ] **Step 5: Commit** `git commit -m "TV: read the account's home, subscriptions, history and library"`

### Task 4: The TV client signed in

**Files:**
- Modify: `native/core/src/main/kotlin/app/sapoche/core/tv/TvClient.kt`
- Test: `native/core/src/test/kotlin/app/sapoche/core/tv/TvClientTest.kt`

**Interfaces:**
- Consumes: `TvAuth`, `TvTokens`, `TvSignedOut` (Task 1), parser (Task 3).
- Produces: `TvClient(…, session: TvSession? = null)` with
  `interface TvSession { suspend fun accessToken(): String?; suspend fun refreshed(): String?; fun signedOut() }`
  (null token = signed out); new methods `subscriptions(): TvPage`, `history(): TvPage`, `library(): TvPage`,
  `watchLater(): TvPage`, `liked(): TvPage`, `playlist(id: String): TvPlaylist` (browse ids from Task 2's `browse_ids.txt`).
- [ ] **Step 1: Write the failing tests**: `signed in, requests carry the bearer token`; `signed out, no Authorization header`;
  `a 401 refreshes once and retries` (fake transport answers 401 then 200); `a refused refresh signs out` (session's
  `signedOut()` called, result is the signed-out answer); each new method asks its browse id.
- [ ] **Step 2–4:** run (FAIL), implement (`InnertubeTransport` gains the HTTP status — or a `TvHttpException(status)` thrown by `OkHttpTvTransport` on non-2xx), run (PASS).
- [ ] **Step 5: Commit** `git commit -m "TV: the client asks as the signed-in account"`

### Task 5: Keep the sign-in on the TV, and the channel to Dart

**Files:**
- Create: `app/android/app/src/main/kotlin/app/sapoche/tv/TvAccountStore.kt` (Keystore AES/GCM, prefs file `tv_account`), `TvAccount.kt` (implements `TvSession`: refreshes when `expiresAtMs` is within 60 s, single-flight)
- Modify: `SapocheApp.kt` (`tv` gets the session), `tv/TvBridge.kt`, `LibraryBackup.kt` (assert `tv_account` is never included)
- Test: `native/core` pure parts (single-flight refresh rule) in `TvAccountRulesTest.kt`; Dart contract tests in `app/test/tv/tv_models_test.dart`

**Interfaces:**
- Produces channel methods: `signInStart() → {userCode, verificationUrl, expiresIn, interval}`;
  `signInWait() → "approved" | "expired" | "denied"` (polls in Kotlin until one of those; cancelled by `signInCancel()`);
  `account() → {signedIn: bool}`; `signOut()`; `subscriptions()`, `history()`, `library()`, `watchLater()`,
  `liked()` → page; `playlist({id})` → `{id, title, cards, more}`. Dart: `TvBackend` gains the same methods
  (`TvSignInCode`, `TvSignInResult { approved, expired, denied }`, `TvPlaylistPage`), `FakeTvBackend` settable.
- [ ] **Step 1: Write the failing tests**: Kotlin rule `two callers needing a refresh at once make one refresh`; Dart
  `a sign-in code map becomes TvSignInCode`, `a playlist map becomes TvPlaylistPage`.
- [ ] **Step 2–4:** run (FAIL), implement, run (PASS); `./gradlew :app:compileDebugKotlin` builds. A network failure
  during `signInWait` keeps polling (log the failure kind, never a token).
- [ ] **Step 5: Commit** `git commit -m "TV: the sign-in is kept on the TV, encrypted"`

### Task 6: Sign-in screen, and signed-in Home

**Files:**
- Create: `app/lib/tv/tv_sign_in.dart`; modify `tv_home.dart`, `tv_settings.dart`, `tv_shell.dart`, `strings.dart`
- Test: `app/test/tv/tv_sign_in_test.dart`

**Interfaces:**
- Consumes: Task 5's `TvBackend` methods.
- Produces: `TvSignInScreen(tv:)` pushed by route `TvRoutes.signIn` ('/tv/sign-in'); pops `true` when signed in.
- [ ] **Step 1: Write the failing tests**: `the code and the address show in large type with a QR code of the address`;
  `approval returns to Home, which reloads with the account's rows`; `an expired code says so and New code asks again`;
  `a refusal says so and Back returns to Home signed out`; `Back while waiting cancels the wait`;
  `signed out, Home's nudge has Sign in and Search`; `Settings shows Sign out when signed in, and Sign out returns Home to the nudge`.
- [ ] **Step 2–4:** run (FAIL), implement, run (PASS). Texts (EN/VI): "Sign in" / "Đăng nhập"; "On your phone or
  computer, go to" / "Trên điện thoại hoặc máy tính, mở"; "and enter" / "và nhập mã"; "The code has expired." / "Mã đã hết hạn.";
  "New code" / "Mã mới"; "Sign-in was refused." / "Đăng nhập đã bị từ chối."; "Sign out" / "Đăng xuất"; "Signed in" / "Đã đăng nhập".
- [ ] **Step 5: Commit** `git commit -m "TV: sign in with a code on the TV"`

### Task 7: Subscriptions, Library and playlists

**Files:**
- Create: `app/lib/tv/tv_subscriptions.dart`, `app/lib/tv/tv_library.dart`, `app/lib/tv/tv_playlist.dart`; modify
  `tv_shell.dart` (menu: Home, Search, Subscriptions, Library, Settings), `tv_card_view.dart` (PLAYLIST cards open
  `TvRoutes.playlist`), `tv_row.dart` (`tvPlayable` keeps PLAYLIST cards now), `strings.dart`
- Test: `app/test/tv/tv_library_test.dart`

- [ ] **Step 1: Write the failing tests**: `signed out, Subscriptions and Library show the sign-in message with Sign in`;
  `Subscriptions shows the feed as rows`; `Library shows History, Watch later, Liked and Playlists rows`;
  `a playlist card opens the playlist page and its first video plays from OK`; Phase 1's tests updated where
  `playlist cards are not shown` changes to `playlist cards open their page`.
- [ ] **Step 2–4:** run (FAIL), implement, run (PASS); `flutter analyze` clean.
- [ ] **Step 5: Commit** `git commit -m "TV: Subscriptions, Library and playlists"`

### Task 8: Whole check

- [ ] `flutter analyze`; `flutter test`; `./gradlew :core:test :sync:test`; `flutter build apk --release` (universal).
- [ ] By hand on the emulator (TV interface): sign in with the owner's account (the owner enters the code), Home shows
  their rows, Subscriptions and Library fill, a playlist plays, Sign out returns to the nudge; a code left to expire
  offers a new one. Then the owner on their TV.
