# Installation and setup

## Requirements

- An iPhone with iOS 17.0 or later
- To build the app yourself: a Mac with Xcode 26 or later (CI builds with Xcode 26.6), and a paid Apple Developer Program membership, see [below](#apple-developer-program)
- Home Assistant with the Life Dashboard integration 0.7.1 or newer (from the Marketplace, or HACS before Home Assistant 2026.11), a webhook endpoint, or an MQTT broker

## Build and install

The app is listed on the [App Store](https://apps.apple.com/app/health-data-for-home-assistant/id6824075761) as Health Data for Home Assistant, for €6.99 (US$5.99) once, with no subscription. It's the same app as this source, and you set it up the same way: install it and continue with [First run](#first-run).

Building it from source with Xcode costs nothing extra if you already have an Apple Developer Program membership, which HealthKit needs (see [below](#apple-developer-program)). You then run it on your own iPhone:

```bash
git clone https://github.com/owen282000/life-dashboard-companion-app-ios.git
cd life-dashboard-companion-app-ios
open LifeDashboardCompanion.xcodeproj
```

The project carries Owen's team and identifiers, and Xcode can only sign it for you after you change them to your own:

1. **Team.** Select the project, then for the targets **LifeDashboardCompanion** and **LifeDashboardWidget** open **Signing & Capabilities** and pick your team.
2. **Bundle identifiers.** Give both targets an identifier of your own, for example `com.yourname.lifedashboard` and `com.yourname.lifedashboard.widget`. The widget's must start with the app's.
3. **App group.** The app and the widget share their sync status through an app group. Replace `group.com.owen282000.lifedashboard` with a group of your own, for example `group.com.yourname.lifedashboard`, in three places: the **App Groups** capability of both targets (or `LifeDashboardCompanion/LifeDashboardCompanion.entitlements` and `LifeDashboardWidget/LifeDashboardWidget.entitlements`), and `appGroupId` in `LifeDashboardCompanion/Managers/SharedSyncStatus.swift`. Without that last one the app works, but the widget stays empty.
4. **Run.** Connect the iPhone, pick it as the destination and press Run. The first time, the iPhone asks you to switch on Developer Mode (Settings > Privacy & Security) and to trust your developer certificate (Settings > General > VPN & Device Management).

The simulator is fine for trying the screens, but it has none of your Health data, and HealthKit's background delivery does not work there.

### Apple Developer Program

The app reads Apple Health, and Apple gives the HealthKit capability only to a paid Apple Developer Program membership (US$99 a year). With a free Apple Account, Xcode refuses to sign it: "Personal development teams ... do not support the HealthKit capability". With a membership the provisioning profile runs for a year; after that, run the app from Xcode again. Settings and sync progress stay. Apple lists what each membership includes on [Choosing a Membership](https://developer.apple.com/support/compare-memberships/), and which capabilities each can use on [Supported capabilities (iOS)](https://developer.apple.com/help/account/reference/supported-capabilities-ios). The app uses HealthKit, App Groups and Background Modes.

To update, pull the repository and run it again from Xcode. Your settings stay.

## First run

A fresh install opens a short setup: what the app does, where the data should go (**Scan a pairing code** for any receiver that shows one, a webhook URL with a **Test ping** to check it, or an MQTT broker), which data types to start with (**Essentials**, **All types** or **Choose later**), and Apple Health access. Every step can be skipped, and everything it sets can be changed later from the Health tab.

The Health tab shows your destinations, **Add destination**, **Sync Now** and **Today**, above four tiles: **What to send**, **When to send**, **Notifications** and **More**. **More** holds **Advanced**, **Notifications**, **Export data**, **Backup and restore**, **Appearance** and **About**.

After the setup:

1. **Grant Apple Health access.** Switching a type on asks iOS for it. When a type is on that iOS has not asked about yet, the **Apple Health access** row under **What to send** shows **Grant**. iOS never tells an app whether you allowed reading, so a type you declined simply sends nothing; change it in the Health app under your profile, Apps, Life Dashboard.
2. **Tap a destination** on the Health tab for its own **Custom Headers** (optional), such as an auth token or API key, and its own **HMAC Signing Secret** if that receiver checks signatures, then tap **Save**. Every address has its own, so two receivers never get each other's key.
3. **Set the schedule** under **When to send**: **Every X minutes** (at least 15) or **Fixed times**, with optional days and quiet hours. On iOS a fixed time means "not before"; see [Sync scheduling](features.md#sync-scheduling).
4. **Check and send.** **Preview payload** under **What to send** shows the last 7 days as a payload, and **Sync Now** on the Health tab sends what is new. A type's first sync sends its last 7 days.

**Send test** on a destination's sheet checks that your server accepts a POST before you wait for real data. It uses what is saved, so tap **Save** first. **Send test** on the Logs tab does the same for all your webhooks. iOS asks once for access to the local network the first time the app talks to an address on it; allow it, or nothing reaches a server at home.

Moving from another phone, Android or iPhone? Import your settings under **More > Backup and restore** instead of typing everything again; see [settings-backup.md](settings-backup.md).

### Choosing what to send

**What to send** has three starting points:

- **Essentials**: steps, distance, active calories, sleep, heart rate, resting heart rate, weight and exercise sessions.
- **All types**: every type the app can read, cycle tracking included.
- **Custom**: your own choice. Switch types on or off under **By category**, and any selection that is not one of the two above counts as Custom.

A preset never loses your own choice: tapping **Essentials** or **All types** keeps it, and **Custom** brings it back. iOS asks once for the types a preset brings in. The same page has **Data resolution**, **Send history**, **Preview payload** and **Apple Health access**.

## Phone to Home Assistant

Two routes, and neither needs YAML. The **Life Dashboard integration** is the recommended one: it needs no broker, is paired by scanning a code, and writes every synced day into long-term statistics on its own date, so a backfill becomes history. **MQTT** is the alternative for a setup that already has a broker Home Assistant talks to. Pick one: running both gives you two devices with the same numbers.

### With the integration

You need the integration 0.7.1 or newer; earlier versions do not accept the iPhone app. Installing it is the same as for the Android app, and the Android app's [usage.md](https://github.com/owen282000/life-dashboard-companion-app/blob/main/docs/usage.md#with-the-integration) walks through it: in **Settings > Marketplace** (HACS before Home Assistant 2026.11), search for **Life Dashboard** and install it, then add the integration with a name for the phone. On HACS, restart Home Assistant first, and add it under Settings > Devices & services. Then:

1. **Scan the code** the dialog shows with **Scan a pairing code** in the app, and tap **Pair**. [Pairing by QR code](#pairing-by-qr-code) has the details.
2. **Grant and sync.** Under **What to send**, switch on the types you want, then tap **Sync Now** on the Health tab. The iPhone appears under Settings > Devices & services > Life Dashboard with a sensor for each type it sent. For the past, tap **Send history** under **What to send**.

An Android phone and an iPhone can each be paired with the same integration, each as a device of its own.

### Pairing by QR code

Any receiver that shows a pairing code can be paired this way: the Life Dashboard integration, the Life Dashboard Stack or a server of your own. To add a code to your own receiver, read [Let your users connect health data with one QR code](https://owen282000.com/life-dashboard/health-data-qr-pairing/).

The integration shows a QR code when you add it, and again under its Reconfigure. In the app, tap **Scan a pairing code**: in the setup, on the Health tab while there is no destination yet, or under **Add destination**. iOS asks for the camera the first time.

A sheet then shows what the receiver calls itself, the address, whether it is new, whether that address's signing secret is replaced (your other addresses keep their own), and what iOS will do with a plain `http://` address. Nothing is saved until you tap **Pair**, and a code only ever fills in the address and the secret: what is synced, and when, stays your choice under **What to send** and **When to send**. After pairing, the app sends one test ping and the sheet says how it went: confirmed, when the receiver answers the way the integration does, or delivered, when it simply accepted the ping, which is all most other receivers do. For a Home Assistant address a ping that is delivered but not confirmed can mean the entry for this phone was deleted, since Home Assistant also accepts a webhook it no longer knows, and the sheet says so.

Confirmed means the receiver signed its answer to this very ping, which it can only do with its own copy of the secret. Through Home Assistant Cloud (a `hooks.nabu.casa` address) the answer's headers do not reach the iPhone, and the signature used to be in a header. The app therefore asks for the signature inside the answer, which the integration does from 1.3.0. With an older integration behind Home Assistant Cloud the pairing still counts, as it did, and the sheet asks you to update the integration so that the app can check the signature. Syncing does not depend on it.

Pairing sets the secret of the address it pairs, and only that one: a second receiver never changes the secret the first one checks. An address added by pairing starts without headers, since a code can come from anyone and an API key typed for another receiver must never follow it. Tap the destination on the Health tab to add headers for it.

iOS decides in advance which plain `http://` addresses an app may use: an IP address, a `.local` name like `homeassistant.local`, or a name without a dot. A name like `ha.lan` over `http://` cannot be paired; the sheet says so. Use the IP address, or an `https://` address, in the integration's Reconfigure.

### MQTT

1. In Home Assistant, install the **Mosquitto broker** add-on and add the **MQTT** integration if it is not there yet, and create a user for the app.
2. In the app, tap **Add destination** on the Health tab, or **Use your own server** while there is no destination yet, then **MQTT broker**. Switch on **Enable MQTT publishing**, fill in the **Broker host**, **Port** 1883, and that username and password, and tap **Save**. For a broker reached over the internet, switch on **TLS** (usually port 8883).
3. Tap **Sync Now**. A broker alone is enough, and from then on every sync publishes, the automatic ones included. A device named **Life Dashboard Companion (iOS)** appears under Settings > Devices & services > MQTT, with a sensor for every synced type that has a value.

Two iPhones on one broker: give each a **Phone name** in its MQTT sheet, and each becomes a device of its own, with the name in its device, ids and topics. The Android app and the iPhone already use different devices and topics, so they need no name for each other. Leave it empty on a single iPhone: then nothing changes. After a rename, the next sync removes the old device's sensors from the broker.

Steps, distance and calories are today's totals, the other sensors hold the latest record of their type; [features.md](features.md#home-assistant-and-mqtt) lists them. MQTT has no retry queue: the app keeps the newest value of each sensor and publishes them all with every sync that has something new, and again after a publish that failed or a change of broker or phone name, also when nothing new came in. It gets no deleted records or backfill. If you add a webhook URL later, it gets what is new from then on; **Send history** sends what came before. Values are published retained, so they survive a Home Assistant restart. The Logs tab shows every publish, with the broker's answer when it fails.

## A server that requires a client certificate

For a Home Assistant or other receiver behind a reverse proxy that asks for a client certificate (mTLS):

1. Export the certificate together with its private key as a `.p12` file (PKCS #12) with a password, and save it to Files, through AirDrop or iCloud Drive for example. With OpenSSL: `openssl pkcs12 -export -inkey client.key -in client.crt -certfile ca.crt -out client.p12`.
2. Under **More > Advanced**, tap **Import .p12** below **Client certificate (mTLS)**, pick the file and enter its password.
3. Tap **Send test** on that destination's sheet.

The row shows the certificate's name and its expiry date, with a warning from a month before it expires. Every webhook whose server asks for a certificate gets this one, background syncs, the test ping and the pairing check included; MQTT is unaffected. The certificate and its key are kept in this iPhone's Keychain, the password is not kept at all. **Replace** imports another file, **Remove** deletes the certificate from the iPhone. The `.p12` file in Files can go once it is imported.

A certificate installed as a profile in Settings does not work here: iOS keeps those for Safari and Apple's own apps.

Over TLS 1.3 the certificate travels encrypted. Over TLS 1.2 it is sent in the clear during the handshake, so anyone on the network path can read its name; set the reverse proxy to TLS 1.3 where you can.

## Syncing without opening the app

- **Home screen widget.** Touch and hold the home screen, tap **Edit** > **Add Widget** and pick Life Dashboard. It shows the last sync and the records delivered today, and the round button in its corner syncs now.
- **Control Center** (iOS 18 and later). Open Control Center, tap **+** > **Add a Control**, search for Life Dashboard and pick **Sync Now**. It is the Android app's Quick Settings tile.
- **Shortcuts and Siri.** The **Sync Health Data** action, in a shortcut, an automation or by voice.

All three run the same action: it sends what is queued and what is new since the last sync. **Sync Now** in the app does the same, but catches up on a long backlog in up to 8 rounds at once, and publishes every sensor to MQTT. Health data cannot be read while the iPhone is locked, so unlock it first; a control on the Lock Screen syncs nothing until then. Together they sync at most once a minute, like the Android app's sync broadcast, so a second tap within a minute does nothing.

## Troubleshooting

### Background syncs are late, or do not happen

iOS decides when an app runs in the background, and syncs can come later than the schedule says. The schedule is the earliest a sync may come, not a clock: most syncs come when you unlock the iPhone or open the app. Things that stop them:

- **Background App Refresh** is off for Life Dashboard (Settings > General > Background App Refresh), or **Low Power Mode** is on, which turns it off
- The iPhone was locked: Health data cannot be read then, and the sync waits for the unlock
- Quiet hours, or a day that is off in the weekday filter
- The app was swiped away in the app switcher: iOS then starts it in the background for nothing, new Health data included, until you open it again

The Health tab shows a card while Background App Refresh is off and a line while Low Power Mode is on, and says since when nothing was delivered once that is longer than the schedule explains; with failure notifications on, a notification says the same. A line on the same tab says why automatic syncs are waiting, and the Logs tab shows when syncs actually ran.

**Background chances** in the Logs tab lists every time iOS let the app sync on its own, with what woke it (new Apple Health data, a background refresh or processing task, unlocking, opening the app) and what came of it: synced, not due yet, the iPhone locked, or out of time before the sync was done. Chances that repeat show as one line with a count. When the list stays empty for hours while new data comes in, iOS did not wake the app at all.

In practice most automatic syncs come when you unlock the iPhone. Apple Health keeps its data encrypted while the iPhone is locked and wakes the app for new data once it is unlocked, so a night in a drawer syncs at the first unlock in the morning. A background refresh or processing task often comes while the iPhone is locked, and then shows as locked: nothing is lost, the sync waits for the unlock. The list keeps the last 50 and holds no health data.

For a sync at an exact time, use a Shortcuts automation with **Sync Health Data**; **Need an exact time?** under **When to send** explains how.

### "Your iPhone is locked"

A sync or backfill that starts while the iPhone is locked cannot read Apple Health, because iOS encrypts it then. The sync waits for the unlock, and a backfill pauses and continues when you come back to the app.

### Nothing reaches a server at home

- Allow **Local Network** for Life Dashboard (Settings > Privacy & Security > Local Network)
- A plain `http://` address must be an IP address, a `.local` name or a name without a dot; see [Pairing by QR code](#pairing-by-qr-code)
- **Send test** says whether it arrived, and the Logs tab shows the error the server or iOS gave

### "Home Assistant answered, but the Life Dashboard integration did not"

Home Assistant accepted the connection, but the integration was not there to take the payload. While Home Assistant starts this passes by itself: the payload waits on the iPhone and goes out at the next sync, or at once with **Retry Now**. When it stays, check under **Settings > Devices & services** in Home Assistant that the entry for this iPhone still exists and is not disabled. If something else than Home Assistant answers at this address now, tap the destination on the Health tab, choose **Remove destination** and add it again.

### "Client certificate is unavailable"

The app has a client certificate on record, but this iPhone's Keychain does not hold it. That happens on an iPhone set up from a backup of another one, or with Quick Start: the settings come along, the certificate never leaves the iPhone it was imported on. No webhook is sent until you import the `.p12` file again under **More > Advanced**, or **Remove** the certificate when the server no longer requires one.

When the certificate is there and the server still refuses the connection, the server does not trust the authority that issued it, or it has expired; the expiry date is under **More > Advanced**. nginx answers HTTP 400 with "No required SSL certificate was sent" when no certificate arrived at all.

### MQTT sensors do not update

Every sync with new records publishes every sensor with the newest value the app has, so a sensor only changes when new data arrives; a type that is still catching up on a long backlog is published once it has caught up, and a record dated before the sensor's value, such as a weight entered for last week, does not replace it. After a failed publish, a later sync sends every sensor again, also when it has nothing new. A broker that does not answer within 10 seconds, such as a home address dialled from outside the home network, fails a sync that has new records; a sync with nothing new tries such a broker again at most every 30 minutes and stays a sync with no data. If a publish fails, the Logs tab shows the broker's error; `NOT_AUTHORIZED` means the username or password is wrong.

### Queued payloads disappear

A payload that could not be delivered stays queued, however many attempts that takes. While the iPhone cannot reach the receiver, offline or with a name that does not resolve, it waits for good. Once it is older than 7 days, the next delivery that the receiver answers with an error drops it. The queue holds up to 700 payloads, as in the Android app; past that the oldest one is dropped. Each dropped payload leaves a row in the Logs tab with the payload and why it never arrived, and a notification says how many syncs were lost. The Health tab shows how many are pending, and **Retry Now** sends them at once, to the webhook URLs and with the headers configured now. A payload the receiver refuses for what it carries (HTTP 400, 413 or 422) stays queued without holding up the others and is tried again once a day, or at once with **Retry Now**; the receiver's own log says why it refuses it.

### Step, distance or calorie totals are far too high

Apple Health often holds the same activity from the iPhone and the Watch, each as records of its own. Summing the raw records counts it twice. Use [`daily_totals`](webhook.md#daily-totals) for day totals, which are deduplicated by HealthKit the way the Health app does it, and deduplicate raw records on `uuid`, since a backfill sends its range again and a delivery that iOS cut off is sent once more.

### The app says a pairing code is from a newer version

The code carries a format version, and this build only reads version 1. Update the app from the App Store, or pull the latest version of this repository and run it again from Xcode, and scan again.

### The app no longer opens

A build of your own runs as long as its provisioning profile, a year with an Apple Developer Program membership. Run the app from Xcode again; see [Apple Developer Program](#apple-developer-program).
