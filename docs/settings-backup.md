# Settings backup and restore

Export your configuration to a file and import it again, on this iPhone, another iPhone, or in the Android app. Find it under **More > Backup and restore**.

## When you need it

Moving from one iPhone to another usually needs nothing from this app: the settings and the Keychain items that hold the secrets travel with an encrypted iPhone backup and with Quick Start. The client certificate is the exception; see below. The export is for everything else: moving between the Android app and the iPhone app, setting the app up again after deleting it, or handing a setup to someone else without your credentials.

## What is included

| Included | Not included |
|---|---|
| Webhook URLs | HealthKit anchors (how far this install has read), and when the schedule last ran |
| Custom headers (with secrets) | Webhook logs and raw payloads |
| The webhook URLs that get no custom headers (the ones QR pairing added) | |
| HMAC signing secret (with secrets) | The pending queue, and the latest MQTT sensor values |
| Sync schedule: interval or fixed times, days and quiet hours | HealthKit permissions |
| The data-type switches, your own choice under **Custom**, and whether payloads carry daily totals | The last MQTT status line |
| The data resolution per type | The samples of data resolution windows still filling |
| MQTT broker, port, TLS, switch, base topic and phone name | The client certificate (mTLS) |
| MQTT username and password (with secrets) | At which webhook URLs the Life Dashboard integration has answered |
| Failure notifications and their threshold | |

Sync progress is left out on purpose, as on Android: the anchors describe how far this install has read from HealthKit, and restoring them on another phone would make it skip everything written before them. HealthKit permissions are granted by iOS, so the app asks for them again after an import.

The client certificate is left out as well, as on Android. Its private key stays in this iPhone's Keychain and is never exported, and its name alone means nothing on another phone. Unlike the other secrets it also stays behind with an encrypted iPhone backup and with Quick Start, because the app stores it for this device only. On the new iPhone, import the `.p12` file again under **More > Advanced**; until then, the webhook log says the certificate is unavailable and no webhook is sent.

## Exporting

1. Open **More > Backup and restore**
2. Choose whether to **Include secrets** (on by default)
3. With secrets, enter a password twice, at least 8 characters
4. Tap **Export settings** and pick where to save the file: iCloud Drive, On My iPhone, or any other location in Files

**With secrets** the file is encrypted with AES-256-GCM under a key derived from your password (PBKDF2-HMAC-SHA256, 210,000 iterations), exactly as the Android app does it, and saved as `life-dashboard-config.encrypted.json`. There is no recovery if you lose the password.

**Without secrets** the file is plain JSON (`life-dashboard-config.json`) with the URLs, MQTT host, topic and options, but no headers, signing secret or MQTT credentials. It still contains your webhook URLs, and a URL can be a credential in itself: a Home Assistant `/api/webhook/<id>` address accepts anything posted to it. Share the file only with someone you would give that access to.

The file goes straight to the place you pick; the app keeps no copy of it. To send it to an Android phone, share it from the Files app.

## Importing

1. Open **More > Backup and restore** and tap **Choose a backup file**
2. Pick the file
3. Enter the password when the file is encrypted
4. Check the preview: the webhook servers, the MQTT broker, the number of data types, whether the file carries secrets, and what is kept, cleared or skipped
5. Tap **Import**

Nothing changes before you tap Import. A file with a value of the wrong type is refused as a whole, so a damaged file never half-applies. A custom header that cannot be sent and an MQTT broker that cannot be used are the exceptions: they are left out and the rest is imported, see [File format](#file-format). Keys the app does not know are ignored, so a file from a newer version still imports what this one understands; the preview says when a file comes from a newer version.

What an import keeps from the iPhone:

- **Signing secrets and headers, per address:** every address has its own, in the file's `destinations` block, as in the Android app since 1.28.0. A file with secrets restores each address with the ones the file has for it. A file without secrets keeps what the iPhone has for the same address, matched by its `id` first and its URL second; an address new to the iPhone starts with the default secret and no headers, like one added by hand.
- **A file without `destinations`** (Android before 1.28.0, this app before 1.10.0) is read the way it was written: its signing secret goes to every address, and its headers to every address it does not list in `urls_without_headers`. Without a secret or headers in the file, each address keeps what the iPhone has for it. A token therefore never reaches an address it was not set for, also on a service that hosts many users' webhooks on one server such as Home Assistant Cloud's `hooks.nabu.casa`. The preview lists each address with its headers.
- **MQTT username and password:** kept only when the file has no secrets at all and points at the same broker, meaning the same host, port and TLS setting. Otherwise the file's credentials apply, or none, so they never go to a server they were not set for, or out in plain text where they had TLS.

Other rules:

- Webhook URLs must use HTTPS, or plain HTTP to a host on your own network (a private address, a name without a dot, or a `.local`, `.lan`, `.home`, `.internal` or `.ts.net` name). Other URLs are skipped and listed in the preview.
- The sync interval is kept between 15 and 1440 minutes, and the failure threshold becomes the nearest of 3, 5 or 10.
- The rest of the schedule follows the Android app's rule: a file from before the schedule existed (Android 1.13 or older) changes only the interval. Otherwise the file's mode, times and days replace the iPhone's, and its quiet hours too, which means none when the file has none. An imported schedule counts as a change, so a time earlier today does not run straight away.
- Settings apply immediately. Background sync is scheduled again and the app asks for HealthKit access to the imported data types.

## Moving between Android and iPhone

Both apps write and read the same format, so a file from one opens in the other, encrypted or not.

**From Android to iPhone:** the webhook URLs, signing secret, sync schedule, data types, daily totals switch, data resolutions, MQTT broker and failure threshold carry over. Screen Time, the Receive options and the other Android-only settings are skipped, and so is a resolution for skin temperature, which the iPhone does not have. Android data types the iPhone has no counterpart for are skipped and counted in the preview. When the Android file uses Android's default MQTT topic `lifedashboard`, the iPhone keeps its own default `lifedashboard-ios`, so the two phones do not publish to the same sensors; a custom topic is copied as it is. The Android phone's `phone_name` names that phone, so the iPhone keeps its own; a file from an iPhone brings its name along.

Each address's secret and headers carry over in either direction, in the `destinations` block. For an older reader the file also keeps the section's `signing_secret` and `headers`, filled in only when every address shares them, so such a reader gets a 401 instead of sending one receiver's key to another.

**From iPhone to Android:** Android reads the file, but its importer resets what the file does not mention. Importing an iPhone file on an Android phone that also syncs Screen Time clears its Screen Time webhooks, switches Screen Time MQTT off, resets the Android-only options (full payloads, the day boundary) and turns off the data types the iPhone does not have. On a fresh Android phone this does not matter. The Android app also takes the file's `phone_name`, so an Android phone with a name of its own takes the iPhone's name, or none; set it again under MQTT afterwards. The file's `series_resolutions` replaces the Android phone's, so a resolution for skin temperature, which the iPhone does not have, goes back to every record.

## File format

The same JSON as the Android app, with `"platform": "ios"` added so the importer can tell the two apart (Android ignores it):

```json
{
  "app_version" : "1.12.0",
  "exported_at" : "2026-11-20T12:00:00Z",
  "health" : {
    "destinations" : [
      {
        "format" : "default",
        "headers" : {

        },
        "id" : "3f2a9c1e-5b7d-4e80-9a16-2c4d6e8f0b12",
        "url" : "https://example.com/health"
      }
    ],
    "quiet_from" : "23:00",
    "quiet_to" : "07:00",
    "sync_days" : "MONDAY,TUESDAY,WEDNESDAY,THURSDAY,FRIDAY,SATURDAY,SUNDAY",
    "sync_interval_minutes" : 60,
    "sync_mode" : "INTERVAL",
    "sync_times" : "",
    "webhook_urls" : [
      "https://example.com/health"
    ]
  },
  "mqtt" : {
    "health_base_topic" : "lifedashboard-ios",
    "health_enabled" : true,
    "health_use_shared" : true,
    "shared" : {
      "host" : "mqtt.local",
      "port" : 1883,
      "use_tls" : false
    }
  },
  "options" : {
    "allow_http_webhooks" : false,
    "enabled_data_types" : [
      "HEART_RATE",
      "MENSTRUATION_FLOW",
      "MENSTRUATION_PERIOD",
      "STEPS"
    ],
    "failure_notification_threshold" : 3,
    "failure_notifications_enabled" : true,
    "include_daily_totals" : true,
    "phone_name" : "",
    "series_resolutions" : {
      "HEART_RATE" : "ONE_MINUTE"
    },
    "theme" : "system"
  },
  "platform" : "ios",
  "version" : 1
}
```

- This is an export without secrets. `destinations` lists every webhook address with its own `id`, `format` (always `default`, the JSON payload) and `headers`; with secrets, an entry also carries its headers and its `signing_secret`. The section's `webhook_urls` repeats the addresses for a reader from before `destinations`.
- `theme` is the app's appearance, `system`, `light` or `dark`, the same key as the Android app, so the choice moves between the two apps in either direction. A file without it, from before 1.8.0, or with a value this version does not know, leaves the choice as it is.
- Custom headers and the broker host are checked by the same rules as the destination sheets: a header name made of the characters HTTP allows, a value of plain ASCII characters and tabs (no line break, control character or letter such as é, as on Android), a broker host that is a host name or an IP address.
- A header that breaks them is left out and the rest of the file is imported, as the Android app does. The preview names each header left out, never its value; add it again on that destination's sheet. When none of the file's headers can be sent, the file counts as one without headers, so the iPhone keeps its own.
- A broker host that breaks them, or a port outside 1 to 65535, leaves the file's broker out, all of it: the iPhone keeps its own host, port, TLS setting and credentials, so credentials from the file never go to the iPhone's broker. The preview says whether the host or the port was the problem, and the rest of the file is imported, as the Android app does. Without a broker on the iPhone, the file does not switch MQTT on either; enter a broker on the MQTT sheet, under **Add destination**.
- The iPhone's one MQTT broker is Android's shared broker. From an Android file whose health section uses its own broker, that broker is taken instead, host and credentials together.
- Menstruation is one switch on iPhone and two record types on Android, so it is written as `MENSTRUATION_FLOW` and `MENSTRUATION_PERIOD` and read back from either.
- `allow_http_webhooks` is for Android: it is true when one of the URLs uses plain HTTP, so Android does not block the same local webhook. The iPhone ignores it and lets iOS decide.
- `failure_notifications_enabled` is iPhone-only for now, under the name Android uses for the same setting.
- `custom_data_types` is the choice that **Custom** under **What to send** brings back, written once you have one. A file without it leaves the iPhone's as it is.
- `series_resolutions` lists the types not at every record, as Android writes it. An empty object sets every type back to every record; a file without the key leaves the resolutions alone.
- With secrets, the file is Android's encrypted envelope around this JSON (`type`, `version`, `kdf`, `iterations`, `salt`, `iv`, `ciphertext`), with the salt and IV random per export.

## Keeping an export safe

An export with secrets grants full access to your webhook endpoints and MQTT broker. Treat the file like a password: use a strong password, avoid leaving the file in a chat thread or a shared folder, and delete it once the new phone is set up. When you only need to move non-secret settings, export without secrets.
