# Changelog

All notable changes to this project are documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- A workout carries `active_duration_seconds`, the workout time Apple Health shows, without the
  pauses. `duration_seconds` stays as it was, with the pauses in it. Asked for by @torben-j in
  [#316](https://github.com/owen282000/life-dashboard-companion-app/issues/316). See
  [webhook.md](docs/webhook.md)

## [1.16.2] - 2026-12-30

### Fixed

- A sync sent while Home Assistant was starting could be lost without a word. Its web server is
  up before the Life Dashboard integration is, and it answers an empty 200 for a webhook it does
  not know yet, which the app took as delivered. Once the integration has answered at an address
  with its signed answer, an empty answer there now counts as a failed delivery: the payload
  stays in the queue and is sent again, and the Logs tab says that the integration did not
  answer. The same goes for an integration that is off or removed. Other receivers keep working
  as before, also with an empty 200. An address through Home Assistant Cloud is learned when you
  pair it or use **Send test**. See
  [webhook.md](docs/webhook.md#an-empty-answer-from-home-assistant).

## [1.16.1] - 2026-12-15

### Fixed

- Sleep written to Apple Health hours after the night, as the TAG Heuer app does, could stop
  reaching the webhook through the regular sync, while **Send history** still brought the nights
  in. A data type that could not be read was skipped without a word: the sync counted as
  delivered with the other types, and the type failed again at every sync. Three changes:
  - A type that cannot be read twice in a row now gets a row in the Logs tab under Apple Health,
    with the type and the reason, such as "timed out" or "too many sleep stages in one window",
    and again once a day while it lasts.
  - The read around new sleep stages covers the night and a day on each side of it, and gave up
    past 2000 samples, which a dense source or several apps writing the same nights can reach.
    It now reads such a window in parts, so each night with new stages goes out whole, under the
    same id as before. Menstruation periods are read the same way.
  - The first read of a type looks for the end of its history in Apple Health. When that took
    too long it started over at the next sync, so a long history could keep a type from ever
    being sent. It now goes on from where it stopped.

  Reported by @Maximo1970 in [owen282000/life-dashboard-ha#111](https://github.com/owen282000/life-dashboard-ha/issues/111).

## [1.16.0] - 2026-12-05

### Added

- **Body Mass Index and Waist Circumference** under **What to send > Body**, requested on the
  feedback board. They send what a scale, an app or you saved in Apple Health, one record per
  measurement, under the payload keys `body_mass_index`, with the index in
  `kilograms_per_square_meter` to 1 decimal, and `waist_circumference`, in `meters` to 3
  decimals, each with its `time`, as [Life Dashboard Protocol](https://github.com/owen282000/life-dashboard-protocol)
  1.1.0 defines them. Both are iPhone only, since Health Connect has no such record. Like every
  type they follow deletions, wake the app in the background and can be backfilled, and MQTT
  gets a Body Mass Index and a Waist Circumference sensor with the latest value. Body no longer
  has a **Not available yet** list. The app now has 40 types that read 88 Apple Health types.
  The Life Dashboard integration shows both as sensors from 1.9.0. See
  [webhook.md](docs/webhook.md#per-type-notes).

### Changed

- [webhook-schema.json](docs/webhook-schema.json) is the schema of the
  [Life Dashboard Protocol](https://github.com/owen282000/life-dashboard-protocol), where the
  webhook format is written down, copied unchanged from its release 1.1.0. CI checks the copy
  against the release named in its `$id`, and a new test builds every payload the app sends,
  from every Apple Health type through the app's own mapping, and fails on any key the schema
  does not declare. A payload change now starts in the protocol. The copy itself changes
  nothing in what the app sends.

## [1.15.0] - 2026-11-29

### Added

- **Energy and distance per workout.** An `exercise` record now carries `kcal`, the active energy
  the workout recorded, and `meters`, its distance: walking and running distance for a run or a
  hike, cycling distance for a ride, swimming distance for a swim, and so on per activity. Both
  are optional, and a workout without one, such as a strength session without a distance, has no
  such field rather than a 0. The switches under **What to send** count here too: `kcal` is only
  sent while Active Calories is on, and `meters` only while Distance is on. A receiver that does
  not know the fields can ignore them. See
  [webhook.md](docs/webhook.md#per-type-notes).
- **Activity rings.** A new type under **What to send > Activity** sends the Move, Exercise and
  Stand rings of each day with their goals, as the Fitness app shows them, under the payload key
  `activity_rings`: one record per day, sent again whenever the day changed. MQTT gets Move Ring
  Today, Exercise Ring Today and Stand Ring Today, each with its goal as an attribute.
- **Eight more data types**, each with its own switch and its own Health access: Flights Climbed
  (`floors_climbed`, the Android app's key), Time in Daylight, Walking Speed, Walking Step
  Length, Walking Asymmetry, Double Support Time, Walking Steadiness and Wrist Temperature
  During Sleep. Like every type they follow deletions, wake the app in the background and can
  be backfilled.
- **Daily totals** carry `floors_climbed` and `time_in_daylight_minutes`, and MQTT gets Floors
  Climbed Today and Time in Daylight Today, and a sensor with the latest value of each walking
  type and of the sleeping wrist temperature.
- **Breathing Disturbances.** A new type under **What to send > Sleep and mind** sends the
  breathing disturbances an Apple Watch estimates per night, under the payload key
  `breathing_disturbances`, with the figure in `count` as Apple Health stores it: a rate in
  events per hour of sleep, with two decimals. It needs iOS 18 and an Apple Watch Series 9
  or later, Ultra 2 or later, or SE 3; on iOS 17 the type is not offered. It follows deletions, wakes the app in
  the background, can be backfilled, and MQTT gets a Breathing Disturbances sensor with the
  latest night. The app now has 38 types that read 86 Apple Health types. See
  [webhook.md](docs/webhook.md#per-type-notes).

### Changed

- The types above left the **Not available yet** lists.

## [1.14.0] - 2026-11-25

### Added

- **Background chances** in the Logs tab: every time iOS let the app sync on its own, what woke
  it and what came of it, such as synced, not due yet, the iPhone locked so Health data could
  not be read, or out of time before the sync was done. Until now a chance that sent nothing left
  no trace, so a day without automatic syncs could not be told apart from a day iOS never woke
  the app. Chances that repeat are one line with a count, and the list keeps the last 50.

### Changed

- **When to send** says what to expect: Health data can't be read while the iPhone is locked, so
  most syncs come when you unlock it or open the app, and the schedule is the earliest a sync may
  come, not an exact time.

### Fixed

- A sync that read Health data but could not reach the server, while the iPhone was locked again
  by the time the delivery failed, showed in Background chances as locked. It shows as failed now,
  and counts as a run, so the payload waits in the retry queue and the schedule moves on.

## [1.13.0] - 2026-11-22

### Added

- Pairing through Home Assistant Cloud is checked properly. The cloud passes on only the body of
  Home Assistant's answer, not the header its signature was in, so the app could not check who
  answered the test ping. The test ping now asks for the signature inside the answer, which the
  Life Dashboard integration gives from 1.3.0, and the app checks it there. With an older
  integration behind Home Assistant Cloud pairing works as before, and the sheet asks you to
  update the integration. Nothing changes for other receivers: the test ping has one more field,
  `writeback.answer`, which they can ignore.

### Changed

- The app is called Life Dashboard everywhere now: on the About and privacy pages and in the test
  ping, where it still said Life Dashboard Companion. The name in the App Store stays as it is,
  and so does the name of the MQTT device in Home Assistant.

### Fixed

- In Japanese and Chinese, the MQTT broker row on the setup page said the broker was set up when
  it was not. It now says "set up" as something to do, as in the other languages.

## [1.12.0] - 2026-11-19

### Changed

- The app asks for a rating at a better moment. It syncs in the background and is rarely opened,
  so the question now comes when a backfill you started has finished, or, from the second day,
  when you open the app or sync from the screen and everything arrived, with no failed delivery
  in the last day. It waits a moment first instead of meeting you at the door. After a prompt the
  app waits four months and it stops after three, where it used to ask once per version.

## [1.11.1] - 2026-11-07

### Fixed

- A backfill could leave a type out of a window without saying so: Apple Health sometimes answered
  with nothing for steps, distance or calories while it had them, and the window went out without
  them. Each window now checks its records against its day totals and is read again, up to three
  times, when they disagree. A window that still disagrees goes out as read and leaves a line under
  Logs that names the type and the period, so you can send that period again. During a backfill the
  day totals are asked for one at a time, and a type whose totals come back empty for a whole window
  is asked again one day at a time.
- After a backfill only the first webhook showed it: the home screen said "No deliveries yet" for
  the others and the Logs tab listed the run under the first address only, as if nothing else got
  it. Every webhook now gets its own row for the run, and one that missed part of it says so.

### Changed

- **Report a problem** under **About > Help** opens the feedback board, which needs no GitHub account, instead of a new GitHub issue.

## [1.11.0] - 2026-11-04

### Added

- The app in French, Spanish, Italian, Portuguese (Brazil), Japanese, Arabic, Hindi and Simplified
  Chinese, so it speaks eleven languages, like the Android app. Each uses the names the Health app
  and iOS itself use in that language, and the same words as the Android app. Arabic runs right to
  left, with code and addresses left to right. The translation check in CI now asks for every
  language, with the plural forms each one has.
- What to send names the Apple Health types the app can't send yet, per category and on a page of their own for symptoms and for sound, daylight and habits, and asks which one you want next.
- A guide under About for anyone who wants to add a pairing code to their own receiver.

### Changed

- A new design. The home screen shows whether your data arrives, per destination, with today's figures and a seven-day line for each, and only for what you send. The settings moved to their own screens: What to send, When to send, Notifications and More, on the same tiles everywhere. Destinations open as their own sheet.
- About is one screen: the heartbeat line splits towards the places your data can go, with help, support, privacy and open source below it. Appearance and backup moved to More.
- Logs is built for scanning: one row per delivery with its status code, destination and time, a filter on failures, and the details and payload one tap further. Send test, export and clear are at the bottom.
- What to send sorts the types into categories, with Essentials, All types and Custom. Trying a preset never loses your own choice. All types now really switches on everything, including cycle tracking.
- A pairing code is for any receiver that shows one, not only Home Assistant and the Life Dashboard stack.
- MQTT changes apply when you tap Save, and removing a destination asks first.
- The widget has the new look, with an amber line when the last sync failed.
- The light appearance has its own deeper green and warm amber, and every text and line in it is measured for contrast. VoiceOver names every field and control and reads a log row or a figure as one sentence, and at the largest text sizes nothing breaks in the middle of a word.

## [1.10.1] - 2026-10-28

### Added

- The App Store page is in Dutch and German too, with the screenshots in each language.

### Changed

- The app icon is made of Liquid Glass on iOS 26 and later. The pulse and the two signal arcs are
  separate glass layers on the dark brand ground, so iOS gives them depth, highlights and a green
  shadow, and draws its own dark, clear and tinted versions. It is an Icon Composer document,
  `LifeDashboardCompanion/AppIcon.icon`, instead of three flat pictures; iOS 17 and 18 get the flat
  icon Xcode renders from it. The README, its diagram and the last App Store screenshot show the
  glass icon too, exported from the document with `ictool`.

### Fixed

- About closes when you switch tabs. Opened from Health or Logs, it stayed on that tab, so going back to it
  showed About again instead of the tab, until a second tap.

## [1.10.0] - 2026-10-22

### Fixed

- The README and the setup guide said a free Apple Account could build the app, with a profile that
  expires after 7 days. It can't: Apple gives the HealthKit capability only to a paid Apple Developer
  Program membership, and Xcode refuses to sign the app for a free personal team. Both now say so: building it
  from source costs nothing extra with a membership of your own.

### Added

- Questions under About, with the email address to write to. The backfill list says
  that Home Assistant takes in about the last year for now, so All history mostly matters for a webhook or
  the stack. The privacy policy names the reminder for syncs that stay away for days among the
  notifications. The README leads with Apple's Download on the App Store badge and the price.
- The app asks for an App Store rating once per version, at a good moment only: a few days after it
  was first used, when the last sync reached every address and nothing is failing or queued, or right
  after a backfill finished. Never next to an error. Apple shows the prompt at most three times a year and
  never in TestFlight. **Rate the app** under About opens the App Store page with the review sheet.
- Backfill reaches back to all history, as in the Android app since 1.28.0. The list offers 30 and 90 days,
  6 months, 1, 2 and 5 years, and All history, each with the number of 3-day chunks it covers. All history
  starts at the oldest record of the enabled types (one read per type, oldest first and one record long,
  ignoring anything before 2000, so a record with a wrong date cannot add decades of empty chunks), and
  the list names the month it starts in. A length that reaches back past the oldest record is left out.
  The Logs row of a run says its length, or `all_history`. The payload is unchanged.
- Every webhook address has its own signing secret and headers, as in the Android app since 1.28.0.
  Pairing a second receiver used to replace the one secret all addresses were signed with, so the first
  receiver started refusing every payload without a word; now pairing sets the secret of the paired
  address only, and the sheet says the other addresses keep theirs. Tap an address under Webhook for
  its secret and headers: Generate a secret, or copy the secret or the headers of another address, while
  the field is empty. They are stored per address in the Keychain. Every send path signs with the
  address's own secret and sends only its headers: syncs, deletions, backfill, the retry queue and Test
  ping. Nothing changes on update: until the first change, every address has the secret and headers it
  had, the headers left out where pairing added the address.
- The settings backup carries a `destinations` block with each address's headers and secret, in the
  Android app's format, so a file moves between the two apps with every address intact. A file without
  secrets keeps each address's own on the iPhone, by id and then by URL. For an older reader the section
  keys are filled in only when every address shares them.
- The Health screen says when iOS holds syncs back, as the Android app's battery card does. While
  Background App Refresh is off for the app, a card says that iOS holds background syncs until the app is
  opened, with Open Settings, Help for your phone and Don't show again; while Low Power Mode is on, one
  line says syncs can wait until it switches off. Both are checked again whenever the app comes to the
  foreground or the setting changes.
- When nothing was delivered for longer than the schedule explains (two days, or a day past the next
  scheduled sync, whichever is later), the Health screen says since when, with the likely cause, and a
  notification says the same. The notification is set ahead after every delivery and moved by the next
  one, so it also comes when iOS no longer wakes the app at all. It follows the failure notifications
  switch.

### Changed

- The first-run setup has Apple Health access as a step of its own, before the summary, and sends a
  first sync right after it, with its result: "Synced 412 records", or what to check. The essentials are
  picked already on the types step; Choose later stays. A setup left halfway comes back at the next start
  instead of counting as done.
- The app is on the App Store, a one-time purchase of EUR 6.99 (USD 5.99). The README, the setup guide and
  features.md say so and link to it, and building it yourself with Xcode stays possible from source. PRIVACY.md no longer
  reads as if TestFlight were the way to get the app.
- The privacy policy under About says the app is on the App Store: what Apple can share through App Store
  Connect for the App Store version, and TestFlight only for whoever tests a beta. It also names the
  iPhone's time zone among what a payload carries, as it has since 1.9.0. PRIVACY.md and the page on
  GitHub Pages already said so.

## [1.9.0] - 2026-10-19

### Added

- A Google Apps Script web app works as a webhook URL, so a Google Sheet can take the payload without a
  server of your own, as in the Android app. Apps Script runs the script on the POST and then
  redirects to script.googleusercontent.com for its answer; the app now follows that one redirect to
  another host, and only that one, with a plain GET that carries no payload, signature or custom
  headers. The delivery counts as soon as the script has run, so the POST is never sent twice. A
  script deployed for signed-in users only gets a log line that says to set its access to Anyone, in
  English, Dutch and German.
- Every sync and backfill payload carries `timezone`, the iPhone's time zone such as
  Europe/Amsterdam, as the Android app sends it: the zone the days of `daily_totals` are cut in.

### Changed

- The privacy policy under About says what PRIVACY.md says. It said a sync sends each record once, while a
  backfill, or a delivery that iOS cut off, can send one again, and that a payload leaves the retry queue
  once a server has turned it down for a week, while a full queue also lets its oldest one go and a payload
  older than 7 days goes at the next delivery a server answers with an error, never while no server can be
  reached. It now lists the permissions, what a payload carries besides the records (the sync time, the app
  version, a counter, daily totals and the ids of deleted records, no device model or identifier), what the
  developer can receive through Apple from TestFlight and the App Store, the samples a data resolution holds,
  and who is responsible for the app, with owen282000@hotmail.com as the address for privacy questions
  instead of the GitHub profile. In English, Dutch and German.
- PRIVACY.md says what the developer can receive through Apple and who is responsible for the app, that a
  full retry queue lets its oldest payload go, and that the deletions still to report stay out of backups.
- The camera permission text and the Privacy & Security card no longer speak only of Home Assistant or
  say that settings stay on the iPhone, which an iPhone backup includes: the camera scans the code your
  receiver shows, and the card says the app has no analytics, ads or trackers.

### Fixed

- App Store Connect turned build 200 away because the description of the Sync Health Data shortcut said
  "Apple Health" (ITMS-90626). It now says Health, in English, Dutch and German.
- After pairing with a receiver other than Home Assistant, such as the Life Dashboard Stack, the sheet said
  the Life Dashboard integration did not answer and to check that the entry for this phone still exists,
  while the receiver had taken the test ping. A receiver that accepts the ping now reads as delivered, with a
  check mark. Only for a Home Assistant address (`/api/webhook/` or a Home Assistant Cloud cloudhook) does an
  unconfirmed ping still point to a deleted entry and offer Try again, since Home Assistant also accepts a
  webhook it no longer knows. A confirmed pairing names the receiver as its code does ("Life Dashboard Stack
  confirmed the pairing."), or says the receiver confirmed it.
- The scanner, the first-run setup and the plain HTTP warning on the pairing sheet spoke only of Home
  Assistant. The scanner asks for the code your receiver shows, the setup offers the scan for Home Assistant
  or the Life Dashboard Stack, and the warning says to make a new code on the receiver, keeping the step in
  Home Assistant for a Home Assistant address.

## [1.8.0] - 2026-10-14

### Added

- **Copy** next to **Share** in the Health Data Preview and in an opened log row, for the whole payload
  instead of the first 12,000 characters on screen, as in the Android app. Copy keeps it on this iPhone
  only, never through Universal Clipboard, and the clipboard clears it after 2 minutes, which the line under
  the buttons says. Above 1 MB it copies nothing and points to Share.
- An appearance choice under About: System, Light or Dark, for the whole app, the first-run setup and every
  sheet included; the widget follows the system. The settings backup carries it as `options.theme`, the same
  key as the Android app, so the choice moves between the two apps. A file without it leaves the choice alone.
- The MQTT password can be shown while you type it, with a button VoiceOver reads as Show password or Hide
  password.
- About links to the project's website, owen282000.com, with the setup guides and the other Life Dashboard
  parts.

### Changed

- **Share** in the Health Data Preview and in a log row hands the share sheet a .json file instead of the
  payload as text. Only the newest file of each kind stays in the temporary folder.

### Fixed

- The app crashed on every launch after a setup that left the data types for later: it asked HealthKit
  about an empty set of types, which HealthKit answers with an exception the app could not catch.
- A custom header whose name has a space or another character HTTP does not allow, or whose value has
  anything but plain ASCII and tabs (a line break, a control character or a letter such as é), is refused
  when you add it, with a line that says why; iOS left such a header out of the request without a word.
  These are the Android app's rules, so a header one app takes the other takes too. One saved earlier sends nothing to that address and the log
  names the header, instead of showing the server's answer to a request without it. A settings import
  leaves such a header out and names it in the preview, never with its value, and imports the rest, as
  the Android app does.
- The MQTT broker host must be a host name or an IPv4 or IPv6 address, and the port 1 to 65535, on the
  Health tab and in the first-run setup, with a line under the field that says what is wrong. A settings
  import whose broker host or port breaks these rules keeps the iPhone's whole broker (host, port, TLS and
  credentials), says in the preview whether the host or the port was the problem, and imports the rest,
  as the Android app does.
- A failed MQTT publish showed iOS's raw error, such as "The operation couldn't be completed.
  (Network.NWError error -65554 - NoSuchRecord)". It now says what went wrong in plain words, in English,
  Dutch or German: host not found, connection refused, not reachable from this network, no answer, a TLS or
  certificate problem, username or password rejected, no MQTT broker on the port, or connection lost. iOS's
  error is kept under Details in the log row and in the log exports.
- A broker that never answered could show "Connection cancelled" instead of the 10-second timeout.

## [1.7.0] - 2026-10-12

### Fixed

- A window of steps, distance or calories that went out a second time held only the samples that had arrived since, for a receiver to add to the window it held. An app that deletes its samples and saves them again then had them counted twice, since the deletion of the old ones never reached the window. Before a sync sends such a window it now reads the window whole from HealthKit and sends that, with `"complete": true`, so a receiver replaces the window instead of adding to it. A window the sync cannot read whole goes out as before, without the field, for a receiver to combine, and so do measured series such as heart rate, where a sample that comes again leaves the average, minimum and maximum alone. A backfill marks its windows of steps, distance and calories complete too: it reads them from window bound to window bound. The same change as in the Android app; see Data resolution in docs/webhook.md.

## [1.6.0] - 2026-10-03

### Added

- Data resolution per type, as in the Android app: under Data Resolution in the Advanced card on the Health tab, heart rate, heart rate variability, oxygen saturation, respiratory rate, steps, distance, active calories and total calories can each be sent as one value per 1, 5 or 15 minutes, or per hour, instead of every record. Measurements are averaged with their `min` and `max`, quantities summed into `total`, every bucket carries `bucket_start`, `bucket_end` and `sample_count`, and `_resolutions` names the window per series, the Android app's shape. A window still filling is held on the iPhone until it closes, saved together with how far the sync has read, so a sync that iOS cuts off sends it neither twice nor without those samples. Sync Now, the automatic syncs and the Sync Health Data action all send a window once, so a receiver that adds buckets up, as the Life Dashboard integration does, counts nothing twice. Backfill sends each window once, whole, with the backfill window it starts in. A type set back to every record sends what it was holding as records. MQTT, deletions and `daily_totals` are unchanged. Everything starts at every record, and the setting travels in the settings backup under Android's `series_resolutions`
- The setup's webhook step has a Test ping, as the Android app's has. It sends the same request as Test ping on the Health tab to the addresses added there and says under the button whether it was delivered, so a wrong address shows before the first sync instead of in the Logs tab later. Both Test pings now count as delivered only when every webhook URL took them, so a second address that does not work no longer hides behind one that does
- Every payload carries `sequence`, the Android app's counter: one higher with every payload the iPhone builds, syncs, deletions-only payloads and backfill chunks alike. A payload waiting in the retry queue keeps its number, so a receiver can tell a retry that arrives after a newer payload: its records still count, but not over a newer deletion of the same `uuid` or newer daily totals. The counter survives restarts and updates; View and Export take no number
- Client certificates (mTLS) for webhooks, as in the Android app, for a Home Assistant or receiver behind a reverse proxy that requires one. iOS has no certificate picker for apps, so you import the certificate as a `.p12` file with its password under Advanced on the Health tab. The certificate and its private key go into this iPhone's Keychain, readable after the first unlock so background syncs can present it, and never into iCloud Keychain or a backup restored onto another iPhone; the password is not kept. Every webhook whose server asks for a certificate gets it, the test ping and the pairing check included. MQTT is unaffected. The row shows the certificate's name and expiry date, with a warning from a month before it expires. The certificate is not part of the settings export. On an iPhone set up from another one's backup, the webhook log says the certificate is unavailable and nothing is sent until you import it again or remove it

### Changed

- Sync Now sends what is new since the last sync, as the Android app does, instead of the last 7 days again. Those 7 days were capped oldest first, so with an Apple Watch it sent the week's oldest 1000 heart rate and step samples and today's only came with the next automatic sync. It now catches up in rounds: as long as a type still has records past its limit, it sends another payload, up to 8, within 2 minutes, and stops at the first one that is not delivered. MQTT still gets the newest value of every type after it. To send the past again, use Backfill
- With more than one webhook URL, a sync counts as delivered once one of them took it, so a URL that failed missed that payload for good, with nothing queued for it and nothing to say so. Delivery stays the same, but now it shows: after Sync Now the result line adds "Delivered to 1 of 2 destinations, see Logs." in red, and when it keeps happening, as many syncs in a row as the failure notification waits for, a notification names the address that misses them, by its host alone, never its path or query. A sync that reaches every URL clears it. Pairing with Home Assistant replaces the signing secret, so the pairing sheet now names the other addresses that get payloads signed with the new secret from then on, so you can give one that checks signatures the new secret too, or remove it
- An opened log row and the Health Data Preview show the first 12,000 characters of a payload, as the Android app does, with a line that says how many there are and where the rest is: Share payload in the row, the share button in the preview. The log row showed 1,500 and the preview 100,000, a length that stalls the screen while it is laid out. A payload the log kept shortened, past 100,000 characters, says so, since sharing it gives that part too. VoiceOver reads "Payload" and the number of characters instead of the whole payload
- Ready for TestFlight. The app is for iPhone only and no longer offers itself for iPad. The Health permission sheet now says plainly that the app never saves anything to Apple Health and only reads the types you switch on, for your own webhook, Home Assistant or MQTT broker. The app and the widget each carry a privacy manifest, and the app declares that it uses only the encryption iOS provides, so an upload asks no export compliance questions
- The privacy policy under About links to a page of its own, owen282000.github.io/life-dashboard-companion/ios/privacy/, instead of the Privacy section of the README on GitHub. App Store Connect gets the same address, and it stays put when the README changes

### Fixed

- A failed MQTT publish was not repeated. With only a broker the sync had already moved on, so a weight sensor kept its old value until the next weigh-in, and a new broker or a new phone name got each sensor only with the next record of its type. The app now keeps the newest value of every sensor, as the Android app does, and every publish sends all of them. A sync with nothing new sends them again when the broker, port, TLS, base topic or phone name changed, or when the last publish failed or was cut off, then at most every 30 minutes, so a broker at home is not dialled by every background wakeup while you are out. A value older than the one kept, such as a weight entered for last year, never replaces it, except from Sync Now, which reads the newest records and so lets a value deleted in Apple Health leave the sensor. A day total from yesterday is not sent as today's. The values sit in one small file next to the retry queue, out of backups and encrypted like it, and go at the next sync after MQTT is switched off; the privacy policy says so. The cache starts empty, so the first sync after the update with something new, or Sync Now, fills it
- Distance could stop arriving after the update to 1.5.0. Distance reads cycling, swimming and the other new kinds of distance since then, and until you answer the Health sheet for them, HealthKit refuses every read of one, which failed the whole type: no `distance` records, no `distance_meters` in `daily_totals` and no Distance Today on MQTT. A kind of distance HealthKit may not read is now left out on its own and the others are sent, in the records, the daily totals and the deletion step, which no longer counts it as a failed read. The Health tab now also asks for Health access once by itself when there is something to ask for the types you have on, as after this update, instead of only showing Grant
- About 20 kinds of workout went out with `type` `other`, among them downhill skiing, snowboarding, cross-country skiing, kickboxing, jump rope, tai chi, pickleball, barre, cardio and social dance, mixed cardio, step training, fitness gaming, disc sports, hand cycling, the triathlon's swim bike run and transition, underwater diving and the two wheelchair paces. Every activity HealthKit has now gets a snake_case name of its own, such as `downhill_skiing`; the names sent before stay as they were
- Numbers in the payload carried float noise: a weight could arrive as 78.199324587999996 kg and a distance as 12.300000000000001 m, because the app wrote every fraction with 17 significant digits, which turned even 78.2 into 78.200000000000003. Each field now goes out with the decimals it needs, 3 for meters and liters, 2 for kilograms, calories and degrees, 1 for percentages, blood pressure, breaths per minute, HRV and VO2 max, in the sync, the deletion-only payload, the backfill, the preview and the export. A NaN or infinity is left out on its own instead of stopping the payload
- MQTT states dropped trailing zeros, so a sensor's precision changed from one publish to the next and differed from the Android app's: oxygen saturation 97 next to 97.4, height 1.8 instead of 1.80, blood pressure 121 instead of 121.0, and the last sleep as 452.05 minutes. Each sensor now has the Android app's fixed decimals, rounded the way it rounds, and sleep is in whole minutes
- An exercise record's `duration_seconds` left the workout's pauses out, where the Android app sends the end minus the start, so the same key meant two things. It is now the end minus the start on iOS too, pauses included, and can be longer than the workout time the Health app shows
- A sync started by a HealthKit wakeup went on after the app let HealthKit go at 25 seconds, so iOS could suspend it mid-post, and when the app came back, maybe hours later, that post failed and counted towards the failure notification. The sync is now cancelled at that moment instead: the post ends as interrupted, its payload is already in the retry queue, and nothing counts as failed
- A retry of the queue posted every payload in one go, however long that took, so after a long outage a HealthKit wakeup or a background task spent its 30 seconds on old payloads and iOS suspended the app before the sync itself ran. A retry now posts for at most 2 minutes, as on Android, and in the background stops while 10 seconds are left for the sync; the rest goes with the next retry
- A payload the receiver refused for what it carries (HTTP 400, 413 or 422) was posted again at every retry for a week, and each try added a failed row to the Logs tab, dozens a day with an Apple Watch. It is now offered again once a day, and Retry Now still sends it at once. After a week of refusals it is dropped as before, with its row and the notification
- A queued payload older than a week was dropped on any failed delivery, also when the iPhone was simply offline, so a week without network lost the oldest syncs as soon as a retry ran. Only a delivery that the receiver answers with an error now drops a payload past the week, as the Android app only gives up on what a receiver keeps refusing; offline, unresolvable or cut-off attempts drop nothing. The queue holds up to 700 payloads instead, the Android app's limit, and past that drops the oldest one, with a row in the Logs tab and the lost-data notification, whose text no longer says "after a week"
- A sync whose payload could not be turned into JSON marked its records as sent and said nothing, so they never went out; a value such as a NaN could also end the app. Such a payload is now checked first, the records stay unsent, and the Logs tab gets a failed row saying the payload could not be built
- A sync in which every type failed or ran out of time reported "No new data", so a HealthKit that stopped answering looked like a quiet day. It now fails, with a row in the Logs tab under Apple Health that says no type answered, as the Android app does. Deleted records it had to send still go out
- Total calories went out at most 200 records per sync, where the Android app sends 1000. It combines active and resting energy, which an Apple Watch writes about once a minute each, so a day of it took a dozen syncs to catch up. It now has the cap of heart rate and steps, as on Android
- A webhook behind a login proxy (Authelia, Authentik, Cloudflare Access) lost payloads without a word. The proxy answers with a redirect to its login page, iOS followed it as a GET without the body, the login page answered 200, and the app counted that as delivered and took the payload out of the queue. iOS followed any redirect that way, so the signature and the custom headers went to the other host as well. A delivery now follows a redirect only on the same host, the same port or `http` on 80 up to `https` on 443, at most 5 in a row, and sends the same POST there with its body, signature and headers, as the Android app does. Any other redirect fails the delivery, keeps the payload queued and names the host it pointed at in the log. The pairing check follows the same rule
- A webhook that did not answer kept a payload waiting 30 seconds per attempt, about a minute and a half over three attempts. An attempt now gives up once the connection stands still for 10 seconds, as on Android
- The error lines of the settings backup (a wrong password, a file that cannot be read) were in the system red, 3.6:1 on white, under the 4.5:1 that small text needs. They now use the darker red the rest of the app uses for error text

## [1.5.0] - 2026-09-30

### Added

- Sync Now outside the app, as the Android app's Quick Settings tile: a button on the home screen widget, and on iOS 18 and later a Sync Now control for Control Center. Both run the Sync Health Data action, which sends what is queued and what is new since the last sync. The widget, the control and the Shortcuts action together sync at most once a minute, like the Android app's sync broadcast; a tap within a minute of the last accepted one does nothing, and the action says so in Shortcuts
- Export on the Health tab, like the Android app's: the data View shows, as a JSON file or as a CSV table with a row per record, a column per field and the daily totals as rows of their own, through the share sheet. The file goes to the app's temporary folder, which is not backed up, and each export replaces the one before
- A phone name for MQTT, as in the Android app, so two iPhones can share one broker. It sits at the bottom of the MQTT card. Without a name nothing changes: the device id, the name and the topics stay exactly as they were, so an iPhone already set up needs to do nothing. With a name this iPhone publishes as a device of its own, `life_dashboard_companion_ios_<name>` with its topics under `lifedashboard-ios/<name>/`, and the first publish after a rename removes the old device's retained topics from the broker. The name goes into the settings backup under Android's key `phone_name`; a file from an Android phone leaves the iPhone's name alone
- Distance covers every activity, as on Android: cycling, swimming, wheelchair and downhill snow sports distance next to walking and running, and from iOS 18 rowing, paddling, cross-country skiing and skating. The `distance` records and `daily_totals`' `distance_meters` include them. Distance asks Health for access to them, so with Distance on, the Health tab shows Grant once after the update, and the first sync after it sends the last 7 days of distance again
- Nutrition records carry the food's name and 34 more nutrients under the Android app's keys, from fibre, sugars and the fat types to sodium, the vitamins and caffeine, as far as the app that logged the food wrote them. Nutrition asks Health for access to them, so with Nutrition on, the Health tab shows Grant once after the update
- Sleep sessions carry a `source`, the app or device that recorded most of the night's sleep stages, as Android's sessions do
- Menstruation periods carry a `uuid`, derived from their first flow day like a sleep session's, and the `source` of that day, so a receiver can replace a period that comes back longer instead of keeping both

### Changed

- MQTT publishes today's steps, distance, active calories and total calories, as the Android app does, instead of the newest record of each, which was a few dozen steps and meant nothing on a dashboard. The sensors are Steps Today, Distance Today, Active Calories Today and Total Calories Today, with the Android app's keys, units and device classes, state class `total_increasing` and the day in a `date` attribute. They come from today's `daily_totals` entry, as the Health app counts it, and are read for MQTT even with Daily totals in payload switched off. Every publish removes the old Steps, Distance, Active Calories and Total Calories "(latest record)" sensors from the broker, so Home Assistant drops them; a dashboard card or automation that used them needs the new sensor. Sensors also carry `suggested_display_precision`, so Home Assistant shows 5921 m instead of 5,921.00 m
- The log keeps one file per row. It was one file of up to about 10 MB, with the payload of each of the last 100 deliveries, that was read and written whole for every row, several times per sync, also in the background. The existing log is split into rows on the first launch

### Fixed

- Blood pressure is read per reading, the systolic and diastolic values saved together, instead of by matching the two by time. Every record now carries `diastolic`, which the Android schema requires; a value without its other half is no longer sent. Two readings within a second no longer share one diastolic value. The uuid stays the systolic sample's, so a receiver deduplicates against what earlier versions sent
- Heart rate and resting heart rate were cut to a whole number instead of rounded, so a Watch reading of 71.9 bpm arrived as 71. They are rounded now, and so are fractional step counts some apps write, and the 7-day steps sparkline on the Health tab
- Nutrition is read per food an app logged, instead of by matching energy, protein, carbohydrates and fat by time. Two foods logged at the same moment no longer get each other's values, and a food or value without energy, such as carbohydrates on their own, is no longer dropped. Values saved outside a food are still grouped by app and time when that is unambiguous
- Records could be lost when iOS suspended or ended the app while a sync's payload was on its way, because the sync had already marked them as sent. A HealthKit wakeup lets go after 25 seconds, one webhook can take over 90 seconds with its retries, and Sync Now had no background time at all once you left the app. A payload now goes into the retry queue before its records are marked as sent, and leaves it when a webhook accepted it, so every record is delivered, still queued, or read again by the next sync. At worst a payload arrives twice, which a receiver deduplicates on `uuid`. Sync Now and the sync that opening the app starts ask iOS for background time, so leaving the app mid-sync lets it finish
- The retry queue sent a payload with the custom headers it was queued with, so after you changed an API key every queued payload got HTTP 401 until it was dropped. A retry now goes to the webhook URLs and with the headers configured at that moment, as in the Android app, with the same rule as a sync for the addresses that pairing added, and the queue files no longer hold the headers. A queued payload whose URL you replaced was deleted; it now goes to the new one
- A payload the receiver refused for what it carries (HTTP 400, 413 or 422) held up everything queued after it. It is now skipped, so the rest goes through, and stays queued in case the receiver gets fixed, as in the Android app
- A queued payload was dropped after 20 attempts, and every sync, app launch and network change is one, so a receiver that was down for an afternoon could lose data. The queue now keeps a payload for 7 days, however many attempts that takes, and one older than that still gets a last try, so an iPhone that could not sync for a week delivers its queue once the receiver is back. A payload dropped after the week no longer disappears silently: it gets a row in the Logs tab with its payload and why it never arrived, and a notification says how many syncs were lost, also when failure notifications are off
- The failure notification never said what went wrong: its "Last error" line was never filled in. It now ends with the error of the last webhook that failed, such as HTTP 401, in the phone's language where the app wrote it
- Sync Now could set an MQTT sensor back by days. It reads the last 7 days oldest first, up to each type's cap per sync, so with an Apple Watch the heart rate, steps and active energy it read ended days ago, and that value was published as the current one, retained. A type with more records in the week than its cap is now read again from its newest end for MQTT, with or without a webhook, and a type that cannot be read is left alone on the broker
- One back-dated sample, such as a weight entered for last year or a history imported from another app, made the next syncs send every record of its type from that date to now again, a few hundred per sync until they caught up. A sync now sends only the samples HealthKit reports as added since the last one. A sleep stage or flow day added to a night or period that already went out sends that night or period again, whole, with the same `uuid` for the night. MQTT gets a type only when its newest sample is in the sync, so a back-dated entry never shows as the current value
- A HealthKit query that never answered held the sync, and Sync Now and every later sync behind it, until iOS ended the app. Every record query now gets 10 seconds, like the deletion step's; a type whose query runs out of time is skipped for that sync and read again by the next one, and the other types go ahead

## [1.4.1] - 2026-09-30

### Fixed

- The pairing sheet's title was cut off in Dutch ("Koppelen met een..."). It is now one word, Pairing, Koppeling or Kopplung, and shrinks a little before it is cut on a small iPhone with large text
- About says "No cloud in between", but the log, whose rows keep the payload they sent, and the payloads queued for retry were part of the iPhone's iCloud and computer backups. Both are now left out of backups, the files 1.4.0 wrote included, as the deletion tracking state already was. A restored or new iPhone starts without them; your settings and the sync progress are still in the backup, so a payload that was still queued when the backup was made is not sent again from the restored iPhone, and Backfill History is the way to resend it. The privacy policy says so
- A delivery cancelled halfway, as when iOS ends a background task, counted as a failure: the sync history showed "cancelled (2 times)" under Recent failures, it lowered the success rate and added to the failure notification's streak. It now shows as Interrupted, in a neutral colour, and counts as neither a success nor a failure; a delivery with an attempt that had already failed stays a failure. Its payload is queued for retry as before; a retry from the queue that is interrupted does not use up one of its 20 attempts, and an interrupted MQTT publish leaves the MQTT status at its last publish. Rows logged by 1.4.0 keep their Failed status until they leave the log

## [1.4.0] - 2026-09-30

### Added

- Six more data types, with the Android app's payload keys and fields: VO2 Max, Basal Body Temperature, Intermenstrual Bleeding, Ovulation Test, Cervical Mucus and Sexual Activity. Each starts off and asks for its own permission
- MQTT sensors for VO2 Max and Basal Body Temperature, named as in the Android app; the cycle tracking types stay webhook-only
- Backfill History on the Health tab sends the last 30, 90 or 365 days of every enabled type to your webhooks, in 3-day windows, oldest first, like the Android app's backfill and with the same payload fields (`backfill`, `window_start`, `window_end`, `window_complete`). The records are the same as a sync sends, uuid included, so a receiver deduplicates the overlap. Each sleep session and menstruation period goes out once and whole, in the window it ends or starts in. Progress is kept per window: Pause stops after the chunk in flight, and Resume continues at the first window that was not delivered in full. It runs while the app is open, and the screen stays on meanwhile; iOS pauses it shortly after you leave the app or lock the iPhone, since Health data can't be read while it is locked, and it continues when you come back within a day. On iOS 26 it runs as a continued processing task instead, which keeps going after you switch apps and shows its progress in the system UI, as long as the iPhone stays unlocked. A failed delivery stops it until you tap Resume; backfill payloads never go into the retry queue or to MQTT. Sync Now is unavailable while a backfill runs. iOS payloads always say `window_complete: false`: HealthKit does not tell an app that it may not read a type, so the app cannot vouch that a window is complete
- Deleting a record in Apple Health now reaches your webhook. The app follows HealthKit's own record of deletions and names the records that are gone in `deleted_records`, in the same shape as the Android app, so a receiver can drop exactly those. HealthKit edits by deleting a record and saving a new one under a new uuid, so until now every edit left the old record on the receiver next to the new one
- A sync whose only change is a deletion, which is what removing a meal without adding one looks like, sends a payload carrying the deletion and no records, and reports it as a delivery of 0 records instead of saying there was no new data. Deletions are kept until a payload carrying them has been delivered or queued for retry
- Types whose deletions a payload cannot vouch for, because HealthKit did not answer in time, could not be read, or was last read more than a week ago, are named in `deletions_unavailable`
- Every health payload with records carries `daily_totals` with the Android app's schema: per local day, for today and the two days before, the steps, distance, active and total calories as the Health app counts them, with overlapping iPhone and Watch samples counted once. A backfill payload carries every whole day of its window. A day or field without data is left out, never sent as 0. On iOS `distance_meters` is walking and running distance, and `total_calories` is resting plus active energy, only sent on days with resting energy (usually an Apple Watch). A switch, **Daily totals in payload**, turns it off; it is on by default
- Pairing with the Life Dashboard integration for Home Assistant (integration 0.7.1 or newer): tap **Scan a pairing code** under Webhook URLs, or point the iPhone camera at the code and follow the page's link to the app. A sheet shows who is asking, at which address and what changes, and nothing is saved until **Pair**; pairing fills in only the address and the signing secret
- After pairing, one test ping goes to the new address, and the sheet says whether Home Assistant confirmed it, which a plain 200 cannot prove
- Sleep sessions carry a `uuid` derived from their first stage, so a receiver can replace a night that comes back longer instead of counting it twice
- Sync schedule, as in the Android app: every X minutes or at fixed times, a weekday filter and quiet hours, stored in the Android app's format. iOS decides when an app runs in the background, so a fixed time means "not before this time": it syncs once, at the first chance iOS gives after it, and a time missed until quiet hours or a day that is off is skipped, not moved. The screen says so, warns when a combination never syncs, and a status line under Sync Now says why automatic syncs are waiting
- "Need an exact time?" explains how a Shortcuts Time of Day automation runs Sync Health Data at a set time
- Settings backup and restore under About: export the webhook URLs, which of them get no custom headers, the headers and signing secret, the sync schedule, every MQTT setting, the data-type toggles and the daily totals switch as a JSON file and import it again, on an iPhone or in the Android app. The file uses the Android app's format, and an export with secrets is encrypted with a password exactly as Android does it (AES-256-GCM, PBKDF2-HMAC-SHA256), so an encrypted Android export opens on the iPhone and the other way round. An export without secrets can be shared without handing over access. Importing shows a preview of the servers and of what is kept, cleared or skipped first; sync progress and logs are left out. Documented in `docs/settings-backup.md`
- Sync history on the Logs tab: success rate, deliveries and records over the entries the log keeps, with the time it starts, the last success, and the three latest failures grouped by receiver and error. A webhook is named by its host only
- MQTT publishes appear in the Logs tab next to webhook deliveries, with the broker, the number of sensors and the error when the broker could not be reached
- A first-run setup for a fresh install, as in the Android app: what the app does, where the data goes (the Home Assistant pairing scanner, a webhook or an MQTT broker), which types (the essentials, all 28 or later) and Apple Health access. Every step can be skipped, and an update from an earlier version never shows it
- A privacy policy in the app, under About, in the Android app's six sections and written for what the iPhone app does
- About links to the documentation, the changelog, a new issue and the licence, like the Android app's About page. Builds run from Xcode also show Buy me a coffee; an archive for TestFlight or the App Store leaves it out, since App Review refuses tip links outside the US
- Dutch and German, in the Android app's wording and with Apple's own names for the Health app, Shortcuts and Settings. The app, the widget, the Sync Health Data action and its Siri phrases, notifications, and the Health, camera and local network permission texts follow the iPhone's language, or the one set for Life Dashboard under Settings > Life Dashboard > Language; anything else stays English. The data types carry the names the Health app gives them. CI fails on a string without Dutch or German, so the app cannot ship half-translated as 1.2 did

### Changed

- The "Cycle Tracking" toggle is now called "Menstruation", since the other cycle types have toggles of their own
- A plain `http://` address that iOS will refuse (a name like `ha.lan` rather than an IP address or a `.local` name) cannot be paired, and the sheet says what to use instead; a delivery that iOS refuses for plain HTTP is no longer retried
- Adding a webhook URL that is already in the list no longer adds it twice
- The interval is the minimum time between automatic syncs, HealthKit-triggered ones included; before, it only moved the nightly background task
- Opening the app no longer syncs every time: it syncs when the schedule says a sync is due, and never in quiet hours. Sync Now always syncs
- The background processing task sends what is new instead of the last seven days; Sync Now keeps the full resend
- The Sync Health Data action sends what is queued and what is new instead of the last seven days, and on a locked iPhone says it is locked instead of "No new health data to sync"
- Every sync publishes to MQTT, the automatic ones and the Sync Health Data action included, with the latest value of each type that has new records, once a type that fell behind has caught up; before, only a full sync did. The status line under Sync Now names MQTT next to the webhooks
- A queued payload is retried automatically outside quiet hours only; Retry Now always retries
- The About screen says settings stay on your device unless you export them
- The app looks like the Android app: its brand green and card layout, rows with a tinted symbol and a subtitle that says their state, a green header on the Health tab, the Sync Now pill with View, Test ping and Backfill tiles, and log rows with a Delivered, Published or Failed pill. Navigation, controls, type and backgrounds stay the iPhone's own, with Dynamic Type and dark mode. Green text uses a darker green than Android's, and text on green is dark instead of white, so both stay readable
- Log rows, the Sync Now result, the sync history and the MQTT status still store the app's own messages in English, as the Android app does, so an export reads the same on every phone, but show them in the iPhone's language. Error text from a server or from iOS is shown as it came
- The time in a CSV log export is written as `2026-09-30 14:05:00`, as the Android app writes it, instead of in the iPhone's date style
- The Health tab follows the Android app's order in three cards: Data Types and Sync Schedule, Webhook (URLs, pairing scanner, custom headers and signing secret) and MQTT, Advanced (Daily totals in payload) and Notifications
- About moved from the tab bar to an (i) button on the Health and Logs tabs, as in the Android app, and shows the Android app's About page: the heartbeat mark on the dark brand ground, Apple Health, Destinations, Privacy & Security and Backup & restore. The row that linked to the Android app is gone
- The app icon is the Android app's heartbeat mark, with dark and tinted versions for iOS 18, rendered from `docs/brand/app-icon.html`
- The widget uses the brand colours, marks the last sync with a symbol and says "Synced 14:32" like the Android widget
- A pairing link closes About and the settings backup's sheets, so the pairing sheet can open

### Fixed

- An iPhone set up with an MQTT broker and no webhook URL never published, although the first-run setup offers the broker as a destination of its own. MQTT alone now counts, as in the Android app: Sync Now is available, and the HealthKit observers and background tasks start as soon as a broker or webhook URL is set, without reopening the app. Nothing is queued for MQTT, and deletions are not read without a webhook, since a sensor has no record to withdraw. A webhook URL added later gets what is new from then on; Sync Now or Backfill History sends what came before. A broker that does not answer, or a LAN address dialled from outside the LAN, now fails after 10 seconds instead of holding up every sync behind it
- The background refresh and processing tasks were never scheduled, because the background modes they need were missing; iOS refused every request without a visible error
- A HealthKit wakeup released HealthKit before its sync had started, so iOS could suspend the app mid-sync, and a wakeup that arrived while a sync was sending cancelled it, which logged a failure and sent the payload twice
- Two retries of the queue at the same time, such as at launch and when the app became active, posted each queued payload twice
- A retried payload that got through did not count for the widget and did not end the failure streak
- A background task that ran out of time could stay open until iOS ended the app
- A full sync on a locked iPhone said "No data to sync"; it now says the iPhone is locked
- A type with more new records than one sync may send (1000 heart rate or step samples, 200 of most other types) lost the rest: the sync moved past them and never read them again. The next sync now continues where the last one stopped, until it has caught up. Total calories, blood pressure and nutrition, which combine several HealthKit types, now keep a sync position for each of them instead of one shared position that could skip records of the others
- Two incremental syncs that started close together, for instance when the app opened while HealthKit reported new data, could both save their sync position and leave the later one without the point where the other had to continue, which skipped those records. Only one incremental sync runs at a time now, and one that is asked for meanwhile is added to it
- The Logs tab counted the records of failed deliveries as sent
- A failed Apple Health read showed up under the first webhook URL, which was never contacted; the entry now says Apple Health
- One log entry the app could not read emptied the whole log

### Security

- An address added by pairing gets none of the custom headers, and queued payloads no longer go to an address that has been removed since

## [1.3.0] - 2026-08-27

### Added

- MQTT publishing with Home Assistant Discovery: every enabled data type appears automatically as a sensor in Home Assistant, via a dependency-free built-in MQTT 3.1.1 client
- At-a-glance dashboard card on the Health screen: records today, lifetime records, last sync status, and a 7-day steps sparkline from HealthKit daily statistics

### Changed

- App Transport Security now permits plain HTTP to local network hosts only, so self-hosted receivers and brokers on the LAN work without TLS; internet traffic stays HTTPS

### Removed

- The half-finished Dutch localization; the app is English-only, matching the Android companion app

## [1.2.0] - 2026-08-26

### Added

- Local notification after repeated sync failures, with an in-app toggle and threshold (3/5/10)
- Dutch (nl) localization
- SwiftLint, OpenSSF Scorecard, and workflow hardening in CI
- Security policy, code of conduct, contributing guide, and issue/PR templates

### Changed

- All managers are now clean under Swift strict concurrency checking
- Webhook payloads cross the actor boundary as serialized data, removing a redundant decode/encode round trip in the retry queue

## [1.1.0] - 2026-08-26

### Added

- HMAC payload signing (`X-Signature`) compatible with the Android companion app
- Cycle tracking: menstruation flow records plus periods derived from consecutive flow days
- Record `uuid` and `source` on every payload record for server-side deduplication
- Home screen widget with last sync result and records delivered today
- "Sync Health Data" action for the Shortcuts app and Siri
- Send Test Ping button to verify webhook configuration
- Redesigned About screen with version info, feature overview, and a couple of easter eggs
- App icon, privacy manifest, and accessibility labels
- Unit test target (25 tests) running in CI, plus CodeQL analysis

### Changed

- Only transient webhook failures (network, timeout, 408, 429, 5xx) are retried; permanent client errors fail fast
- Sync batches are capped per data type, oldest first, so payloads stay bounded and later syncs catch up
- A read failure in one data type no longer fails the whole sync
- Sleep stage values now match the Android app (`deep` instead of `STAGE_TYPE_DEEP`)
- Webhook secrets moved from UserDefaults to the iOS Keychain
- Webhook logs moved to file storage with iOS file protection and capped payload snapshots
- Webhook timeout raised from 10s to 30s
- Data preview no longer blocks the UI on large payloads

## [1.0.0] - 2026-08-25

### Added

- Initial release: syncs 21 HealthKit data types to user-configured webhooks
- Background sync via HealthKit observers, app refresh, and processing tasks
- Offline queue with retries and exponential backoff
- Webhook logs with CSV/JSON export and payload preview

[Unreleased]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.16.2...HEAD
[1.16.2]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.16.1...1.16.2
[1.16.1]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.16.0...1.16.1
[1.16.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.15.0...1.16.0
[1.15.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.14.0...1.15.0
[1.14.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.13.0...1.14.0
[1.13.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.12.0...1.13.0
[1.12.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.11.1...1.12.0
[1.11.1]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.11.0...1.11.1
[1.11.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.10.1...1.11.0
[1.10.1]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.10.0...1.10.1
[1.10.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.9.0...1.10.0
[1.9.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.8.0...1.9.0
[1.8.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.7.0...1.8.0
[1.7.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.6.0...1.7.0
[1.6.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.5.0...1.6.0
[1.5.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.4.1...1.5.0
[1.4.1]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.4.0...1.4.1
[1.4.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.3.0...1.4.0
[1.3.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.2.0...1.3.0
[1.2.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.1.0...1.2.0
[1.1.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/compare/1.0.0...1.1.0
[1.0.0]: https://github.com/owen282000/life-dashboard-companion-app-ios/releases/tag/1.0.0
