# Webhook payload on iOS

The iPhone app sends the Android app's payload: the same keys, fields, units and signing, so one receiver and the Life Dashboard integration serve both phones. The format is the [Life Dashboard Protocol](https://github.com/owen282000/life-dashboard-protocol), and [webhook-schema.json](webhook-schema.json) is its schema, an unchanged copy of a protocol release that the app's tests check every payload key against. The full reference, with an example for every type, is the Android app's [docs/webhook.md](https://github.com/owen282000/life-dashboard-companion-app/blob/main/docs/webhook.md).

This page lists what an iPhone sends and where it differs, so a receiver can handle both.

A receiver can let its users connect by scanning one QR code, as the Life Dashboard integration does. The Android app's [Pairing your own receiver](https://github.com/owen282000/life-dashboard-companion-app/blob/main/docs/pairing.md) describes the link and how to build it. The iPhone reads the same link, with [three differences](https://github.com/owen282000/life-dashboard-companion-app/blob/main/docs/pairing.md#iphone): the code must accept `health_connect`, plain `http://` works only to a home network address, and the camera opens the landing page first.

## Contents

- [Top-level fields](#top-level-fields)
- [What iOS sends](#what-ios-sends)
- [Per-type notes](#per-type-notes)
- [Daily totals](#daily-totals)
- [Deletions](#deletions)
- [Data resolution](#data-resolution)
- [Backfill](#backfill)
- [What iOS does not send](#what-ios-does-not-send)
- [Delivery, retries and signing](#delivery-retries-and-signing)

## Top-level fields

```json
{
  "timestamp": "2026-02-05T12:00:00Z",
  "timezone": "Europe/Amsterdam",
  "app_version": "1.12.0",
  "source": "healthkit_ios",
  "sequence": 42,
  "steps": [
    {
      "count": 1234,
      "start_time": "2026-02-05T08:00:00Z",
      "end_time": "2026-02-05T09:00:00Z",
      "uuid": "5B7A0C2E-8F3D-4B1A-9C6E-2D4F8A1B3C5D",
      "source": "Owen's iPhone"
    }
  ],
  "daily_totals": [
    { "date": "2026-02-05", "steps": 8421, "distance_meters": 6210.4 }
  ]
}
```

`source` at the top is `healthkit_ios`, where the Android app says `health_connect`. Only enabled types with records are included.

`timezone` is the iPhone's time zone when the payload was built, such as `Europe/Amsterdam`, as the Android app sends it. Every time in the payload is UTC; this is the zone `daily_totals` cut their days in, so a receiver knows the local day after a DST change or a trip. Payloads from 1.8.0 and older have none.

`sequence` goes up by one with every payload the iPhone builds, from the same counter for a sync, a payload with only deletions and a backfill chunk, as in the Android app. It is taken when the payload is built and kept while the payload waits in the retry queue, so a retry carries the number it was built with, and it survives restarts and updates. A payload that waited in the queue can arrive after a newer one, and it still holds records that no later payload repeats, so do not ignore it as a whole: apply its records, deduplicated on `uuid`, and use `sequence` to settle the rest. A record from a payload with a lower number than the one that named it in `deleted_records` stays deleted, and `daily_totals` for a date come from the payload with the highest number that carried that date. View and Export take no number. Payloads from 1.5.0 and older have none, so treat a missing one as unknown rather than zero.

Every record carries:

- `uuid`: the HealthKit sample's UUID. It stays the same for the life of the record, so deduplicate on it. A blood pressure reading and a food, which HealthKit keeps as several samples, carry the uuid of one of them (see the notes below); a sleep session and a menstruation period, which HealthKit has no record for, carry one derived from their first sample. A day of `activity_rings` has neither `uuid` nor `source`: it is known by its `date`. Every sync, Sync Now included, sends the records added since the last one, up to each type's cap per sync (1000 records for heart rate, steps and total calories, 500 for heart rate variability and respiratory rate, 200 for the rest), but a backfill sends its range again and a delivery that iOS cut off is sent again from the retry queue, so a record can arrive more than once. HealthKit never edits a record in place: an app that edits one deletes it and saves a new one under a new `uuid`, and the old one is named in [`deleted_records`](#deletions).
- `source`: the name HealthKit gives the app or device that wrote the record (`HKSource.name`), not a package name as on Android. For data the iPhone or Watch records itself, this is the device's name, which often includes the owner's name.

Numbers go out with the decimals their field needs, without the float noise of a unit conversion, rounded half up: 3 for `meters` and `liters`; 2 for `kilograms`, `calories`, `kcal`, `celsius`, `mmol_per_liter`, the nutrient amounts and the `distance_meters`, `active_calories` and `total_calories` of `daily_totals`; 1 for `percentage`, `systolic`, `diastolic`, `rate`, `heart_rate_variability_millis` and `vo2_ml_per_min_per_kg`. The keys only an iPhone sends follow the same rule: 3 for `meters_per_second`, 2 for `move_kcal` and `move_goal_kcal`, 1 for `minutes`, `kilograms_per_square_meter` and the `time_in_daylight_minutes` of `daily_totals`, and 2 for the `count` of `breathing_disturbances`. That is the Android app's MQTT precision, or more where a value entered in pounds, Fahrenheit, millilitres or millimetres would not survive it. Trailing zeros are dropped, so 97.0 arrives as `97`. Counts, beats per minute and durations are whole numbers; the `count` of `breathing_disturbances` is the one count with decimals, since it is a rate (see [Per-type notes](#per-type-notes)).

## What iOS sends

The app has 40 data types, 39 on iOS 17. Menstruation sends two keys, so an iPhone can send 41 record keys. 30 of them are among the Android app's 41, with the same fields:

| Key | Fields | Read from HealthKit |
|---|---|---|
| `steps` | `count`, `start_time`, `end_time` | step count |
| `distance` | `meters`, `start_time`, `end_time` | every distance: walking and running, cycling, swimming, wheelchair, downhill snow sports, and from iOS 18 rowing, paddling, cross-country skiing and skating |
| `active_calories` | `calories`, `start_time`, `end_time` | active energy |
| `total_calories` | `calories`, `start_time`, `end_time` | resting and active energy records |
| `exercise` | `type`, `start_time`, `end_time`, `duration_seconds`, `active_duration_seconds`, and `kcal` and `meters` when the workout has them and Active Calories or Distance is on | workouts |
| `weight` | `kilograms`, `time` | body mass |
| `height` | `meters`, `time` | height |
| `body_temperature` | `celsius`, `time` | body temperature |
| `basal_body_temperature` | `celsius`, `time` | basal body temperature |
| `body_fat` | `percentage`, `time` | body fat percentage |
| `lean_body_mass` | `kilograms`, `time` | lean body mass |
| `heart_rate` | `bpm`, `time` | heart rate |
| `resting_heart_rate` | `bpm`, `time` | resting heart rate |
| `heart_rate_variability` | `heart_rate_variability_millis`, `time` | HRV (SDNN) |
| `blood_pressure` | `systolic`, `diastolic`, `time` | blood pressure readings |
| `blood_glucose` | `mmol_per_liter`, `time` | blood glucose |
| `oxygen_saturation` | `percentage`, `time` | oxygen saturation |
| `respiratory_rate` | `rate`, `time` | respiratory rate |
| `vo2_max` | `vo2_ml_per_min_per_kg`, `time` | VO2 max |
| `sleep` | `session_end_time`, `duration_seconds`, `stages[]` | sleep analysis |
| `hydration` | `liters`, `start_time`, `end_time` | water |
| `nutrition` | `calories`, `protein_grams`, `carbs_grams`, `fat_grams`, `name`, 34 more nutrients, `start_time`, `end_time` | foods, and lone energy, protein, carbohydrate and fat values |
| `mindfulness` | `start_time`, `end_time`, `duration_seconds` | mindful sessions |
| `menstruation_flow` | `flow`, `time` | menstrual flow |
| `menstruation_period` | `start_time`, `end_time` | derived from flow days |
| `intermenstrual_bleeding` | `time` | intermenstrual bleeding |
| `ovulation_test` | `result`, `time` | ovulation test result |
| `cervical_mucus` | `appearance`, `sensation`, `time` | cervical mucus quality |
| `sexual_activity` | `protection_used`, `time` | sexual activity |
| `floors_climbed` | `floors`, `start_time`, `end_time` | flights climbed |

Eleven keys only an iPhone sends, since Health Connect has no record that means the same. A receiver written for Android never sees them from an Android phone and can ignore them:

| Key | Fields | Read from HealthKit |
|---|---|---|
| `activity_rings` | `date`, `move_kcal`, `move_goal_kcal`, `exercise_minutes`, `exercise_goal_minutes`, `stand_hours`, `stand_goal_hours` | the Activity rings, one record per day |
| `time_in_daylight` | `minutes`, `start_time`, `end_time` | time in daylight |
| `walking_speed` | `meters_per_second`, `start_time`, `end_time` | walking speed |
| `walking_step_length` | `meters`, `start_time`, `end_time` | walking step length |
| `walking_asymmetry` | `percentage`, `start_time`, `end_time` | walking asymmetry |
| `walking_double_support` | `percentage`, `start_time`, `end_time` | double support time |
| `walking_steadiness` | `percentage`, `classification`, `start_time`, `end_time` | walking steadiness |
| `sleeping_wrist_temperature` | `celsius`, `start_time`, `end_time` | wrist temperature during sleep |
| `breathing_disturbances` | `count`, `start_time`, `end_time` | breathing disturbances per hour of sleep, on iOS 18 and later |
| `body_mass_index` | `kilograms_per_square_meter`, `time` | body mass index |
| `waist_circumference` | `meters`, `time` | waist circumference |

The eleven Android keys an iPhone never sends:

| Android key | Why not |
|---|---|
| `speed` | Not read yet |
| `power` | Not read yet: Apple Health has cycling and running power |
| `cycling_pedaling_cadence` | Not read yet |
| `wheelchair_pushes` | Not read yet |
| `steps_cadence` | Apple Health has no step cadence type |
| `elevation_gained` | Apple Health has no elevation type of its own: it counts flights, which go out as `floors_climbed`, and keeps a climb only as a detail of a workout |
| `planned_exercise` | Apple Health holds the workouts that were done, not the ones that are planned |
| `bone_mass` | Apple Health has no bone mass type |
| `body_water_mass` | Apple Health has no body water type |
| `skin_temperature` | Apple Health stores the absolute sleeping wrist temperature, not the change against a baseline that `delta_celsius` carries. The temperature itself goes out as `sleeping_wrist_temperature` |
| `basal_metabolic_rate` | Apple Health stores resting energy per interval, not a rate in kcal per day; it goes out as part of `total_calories` |

A type with more new records than one sync may send (1000 for heart rate, steps and total calories, 500 for HRV and respiratory rate, 200 for the rest, as on Android) sends that many, and the next sync continues where this one stopped. Sync Now goes on by itself, as the Android app's sync does: up to 8 payloads in a row while a type is still behind, within 2 minutes. New records go in the order HealthKit saved them; the first week of a newly enabled type goes oldest first.

## Per-type notes

- **Heart rate variability** is SDNN, the measure Apple Health stores. Health Connect stores RMSSD. Both arrive in `heart_rate_variability_millis`, but the two are not the same number.
- **Distance** covers every activity, as Health Connect's does: HealthKit keeps a distance type per kind of activity, and the app reads them all. They do not overlap, so adding them up counts nothing twice. A record does not say which activity it is from.
- **Total calories** are resting plus active energy records, since HealthKit has no total energy type.
- **Blood pressure** is read per reading: the systolic and diastolic values an app saved together, as HealthKit keeps them. The rare app that saves the two values separately gets them paired when they come from that app within a second of each other. A value without its other half is not sent, since the Android schema requires both. `uuid` is the systolic sample's.
- **Nutrition**: a food an app logged, with every nutrient in it, is one record, with its name in `name` when the app gave one. Besides energy, protein, carbohydrates and fat, a food carries the 34 other nutrients HealthKit and Android share, under Android's keys (`dietary_fibre_g`, `sugars_g`, `sodium_mg`, `caffeine_mg` and so on, see [webhook-schema.json](webhook-schema.json)). HealthKit has no type for trans fat, unsaturated fat, energy from fat, folic acid or `meal_type`. Energy, protein, carbohydrate and fat values saved outside a food are sent too: values from one app with the same time and name become one record when no nutrient repeats, anything else a record per value. Those 34 nutrients are only read from inside a food that also has energy, protein, carbohydrates or fat; a food with none of those four, such as a coffee logged with caffeine only, is not sent. Every nutrient field is optional and left out when the food has no value for it. `uuid` is the uuid of the food's energy sample, else of its protein, carbohydrate or fat sample.
- **Exercise**: `type` is the HealthKit activity in snake_case, such as `running`, `walking`, `downhill_skiing` or `hiit`. Every activity HealthKit has gets a name of its own; `other` is HealthKit's own Other, or an activity from an iOS newer than the app. `duration_seconds` is `end_time` minus `start_time`, pauses included, as on Android. `active_duration_seconds` is the workout time the Health app shows, which leaves pauses out. The two are the same when the workout was not paused, or when the app that recorded it did not tell Apple Health about the pause, and the field is left out when Apple Health has no usable duration. The Android app sends it only for a workout whose app recorded its pauses. `kcal` is the active energy the workout recorded, in kilocalories, and `meters` its distance, from the kind of distance that belongs to the activity: walking and running distance for a run, a hike or a football match, cycling distance for a ride, swimming distance for a swim, and the three together for a triathlon. Both are HealthKit's own figures for the workout, the ones the Fitness app shows, and need no access beyond workouts. The switches under **What to send** count for them as well: `kcal` is only sent while Active Calories is on, and `meters` only while Distance is on, so a type you switched off does not reach a receiver through a workout. A workout that was already sent is not sent again when you switch one on later; a backfill sends it with the figure. Each is optional: a workout without that figure, such as a strength session for `meters` or a workout typed in by hand, or with its switch off, has no such field rather than a 0, so read a missing one as unknown. Payloads from 1.14.0 and older have neither. The Android app sends Health Connect's exercise type constant as a string instead, such as `"56"` for running, so a backend that serves both has to handle both.
- **Sleep**: stage samples are grouped into sessions, and a gap of more than 1 hour starts a new session. Stage values are `sleeping`, `light`, `deep`, `rem`, `awake` and `unknown`, which Android sends too, and `in_bed`, which only iOS sends: HealthKit's in bed sample, the time in bed around the stages, not a stage itself. Android's `out_of_bed` and `awake_in_bed` never come from an iPhone. A session's `uuid` comes from its earliest stage, so it stays the same while a night grows at the end: replace the session when it comes back longer. A stage added later to a night that was already sent sends that whole night again. Its `source` is the app or device that recorded most of the night's sleep stages. Each stage carries its own sample's `uuid` and `source`.
- **Menstruation period**: HealthKit has no period record, so periods are derived from consecutive flow days, where a gap of up to 48 hours bridges one missed day. A period's `uuid` comes from its first flow day, as a sleep session's does, and every read looks two weeks back for that day, so the `uuid` stays the same while the period grows at the end: replace the period when it comes back longer, as it does when a flow day is added to it later. It changes when an earlier flow day is logged or the first one is deleted. Its `source` is the first flow day's.
- **Cervical mucus**: HealthKit records no sensation, so `sensation` is always `unknown`, the value Android sends when none was logged.
- **Ovulation test**: `result` is `positive` (LH surge), `high` (estrogen surge), `negative`, `inconclusive` or `unknown`.
- **Sexual activity**: `protection_used` is `protected` or `unprotected` when the writing app recorded it, and `unknown` otherwise.
- **Activity rings**: one record per local day in the phone's time zone, with the day in `date` as `daily_totals` writes it, what each ring reached and its goal:

  ```json
  "activity_rings": [
    { "date": "2026-02-05", "move_kcal": 412.3, "move_goal_kcal": 500,
      "exercise_minutes": 34, "exercise_goal_minutes": 30, "stand_hours": 9, "stand_goal_hours": 12 }
  ]
  ```

  The figures are Apple Health's own activity summary, so they match the Fitness app. A day is known by its `date` and has no `uuid`: the same day comes again whenever it changed, with the figures it has then, so replace what you hold for that date. A day goes out when a sample that fills a ring is saved (active energy, exercise minutes or a stand hour), and when one is deleted the sync sends today and the two days before as they are now; a day of rings is never named in `deleted_records`. `move_kcal` has decimals, the other figures are whole numbers. A goal is sent when Apple Health has one, and a ring with neither a goal nor any progress is left out: an iPhone without an Apple Watch has a Move ring only. A Watch set up for a child counts the Move ring in minutes, and sends `move_minutes` and `move_goal_minutes` instead of the two kcal fields. On a day the rings were paused (iOS 18 and later) the record also says `"paused": true`. The first sync sends the last 7 days, and a backfill every day its window touches, so a day cut by a window bound arrives twice with the same figures.
- **Floors climbed**: Apple Health's flights climbed, about 3 meters of climb each, under the Android app's key and field. `floors` is a whole number.
- **Time in daylight**: `minutes` an Apple Watch measured in daylight over the stretch from `start_time` to `end_time`.
- **Walking speed, step length, asymmetry and double support**: what an iPhone carried in a pocket near the waist measures while you walk on flat ground, each over the stretch from `start_time` to `end_time`. Speed is in `meters_per_second` and step length in `meters`. `percentage` is 0 to 100: for asymmetry the share of the walk in which one foot stepped faster than the other, for double support the share with both feet on the ground. Android's `speed` is a different record, the speed during a workout, so walking speed has a key of its own.
- **Walking steadiness**: `percentage` is Apple Health's score from 0 to 100, over the days from `start_time` to `end_time`, and `classification` the level Health names it by: `ok`, `low` or `very_low`.
- **Wrist temperature during sleep**: the temperature an Apple Watch measured at the wrist over a night, in `celsius`, from `start_time` to `end_time`. It is the temperature itself; the Health app shows its change against your own baseline, which HealthKit does not give to apps.
- **Breathing disturbances**: the figure an Apple Watch estimates for a night's sleep, one record per night from `start_time` to `end_time`:

  ```json
  "breathing_disturbances": [
    { "count": 6.24, "start_time": "2026-02-04T22:10:00Z", "end_time": "2026-02-05T05:40:00Z",
      "uuid": "5B0C6E0E-3D1B-4D53-9C55-0F4D2B7C9A11", "source": "Owen's Apple Watch" }
  ]
  ```

  `count` is the number of breathing disturbances per hour of sleep, as HealthKit stores it: in its unit count, with 2 decimals. Despite the name it is not a number of events in the night: Apple describes the figure as a continuous value in events per hour, the interruptions in breathing the Watch's accelerometer picked up, which is why a night reads 6.24 and not a whole number. A night without any is sent as `0`. Health shows the same figure and calls a night Not Elevated or Elevated; that label is not in the payload. It is an estimate from wrist movement, not a diagnosis and not the apnea-hypopnea index of a sleep study. The type exists from iOS 18 on and is written by an Apple Watch Series 9 or later, Ultra 2 or later, or SE 3, on watchOS 11 or later, while it tracks sleep. On iOS 17 the app has no switch for it and the key is never sent.
- **Body mass index and waist circumference**: what a scale, an app or you saved in Apple Health, one record per measurement at its `time`, sent the way `weight` and `height` are:

  ```json
  "body_mass_index": [
    { "kilograms_per_square_meter": 23.4, "time": "2026-02-05T07:00:00Z",
      "uuid": "0F6E2A4C-8B1D-4F5E-9A37-2C4D6B8E1F03", "source": "Withings" }
  ],
  "waist_circumference": [
    { "meters": 0.842, "time": "2026-02-05T07:05:00Z",
      "uuid": "7A3C9E1B-5D2F-4B8A-8C64-1E9F3A7D2B50", "source": "Withings" }
  ]
  ```

  `kilograms_per_square_meter` is the index in kg/m², as Apple Health stores it, with 1 decimal. The app sends what was saved and does not work it out from `weight` and `height` itself. `meters` is the waist circumference in meters, with 3 decimals, whatever unit it was entered in. Both follow [Life Dashboard Protocol](https://github.com/owen282000/life-dashboard-protocol) 1.1 and come from the iPhone app 1.16.0 on; a receiver written for 1.0 ignores them.

## Daily totals

When an iPhone and a Watch both record steps, Apple Health holds each stretch twice, and adding up the raw records counts it twice. Every payload with records therefore also carries `daily_totals`, with the Android app's schema, computed with HealthKit's statistics queries. These count overlapping samples from different sources once, in the order set in the Health app (Browse, a data type, Data Sources & Access), so the figures match what the Health app shows.

```json
"daily_totals": [
  { "date": "2026-02-05", "steps": 8421, "distance_meters": 6210.4, "active_calories": 412.0, "total_calories": 2231.5,
    "floors_climbed": 14, "time_in_daylight_minutes": 73.6 }
]
```

There is one entry per local day in the phone's time zone, for today and the two days before, and only for enabled types. A field is left out for a day without data rather than sent as 0. A payload that only names deletions carries none. `distance_meters` adds up every distance, as the `distance` records do. Where it differs from Android: `total_calories` is resting plus active energy and is only sent on days with resting energy. An iPhone without an Apple Watch usually records none. `floors_climbed` is the day's flights, a whole number, as the Android app sends it. `time_in_daylight_minutes` only comes from an iPhone, since Health Connect has no daylight.

Use `daily_totals` for day totals and the raw records for detail. The setting **Daily totals in payload** under **More > Advanced** switches it off.

## Deletions

A record deleted in Apple Health leaves nothing for a sync to read, so a receiver that stores records would keep it. The app follows HealthKit's own record of deletions and names the records that are gone, in the same shape as the Android app:

```json
"deleted_records": [
  { "type": "nutrition", "uuid": "84E37E8A-1C2D-4E5F-8A9B-0C1D2E3F4A5B" }
]
```

`type` is the key the record arrived under and `uuid` is the `uuid` it was delivered with. The field is absent when nothing was deleted. When a deletion is the only change, the sync sends a payload with `deleted_records` and no records. Deletions are kept on the phone until a payload carrying them was delivered or queued, so a receiver can get one twice but never lose one.

`deletions_unavailable` lists the payload keys whose deletions a payload cannot vouch for. That happens when HealthKit did not answer in time (five seconds per type, twenty in total, eight in the background), when the type could not be read, or when it was last read more than 7 days ago. HealthKit may forget a deletion after a while and does not say when, so the 7 days is an estimate. Reconcile those types against a fresh read of the range.

Where this differs from Android:

- Every sample has its own `uuid`; match it exactly. Android's `<uuid>#<epoch millis>` rule for heart rate samples does not apply.
- An active energy sample is part of both `active_calories` and `total_calories`, so its deletion is named under both when both are enabled.
- A blood pressure reading is named by its systolic sample, and a food by the sample its `uuid` comes from. A diastolic value deleted on its own is not reported. An energy, protein, carbohydrate or fat value deleted from a food whose `uuid` comes from another sample is named under a `uuid` no record carries; ignore a `uuid` you do not have.
- A sleep deletion names the stage (`stages[].uuid`), not the session. Drop that stage, or replace the sessions a newer payload covers.
- `menstruation_period` and `activity_rings` never appear in `deleted_records`. A day of rings that lost a sample is sent again instead.
- Tracking starts with the first sync of a type after installing or updating the app. After a restore onto another iPhone, the enabled types are named once in `deletions_unavailable`.

## Data resolution

Under **What to send > Data resolution**, each dense type can be sent as one value per window of 1, 5 or 15 minutes, or per hour, instead of every record, as in the Android app. Heart rate, heart rate variability, oxygen saturation and respiratory rate are averaged, with `min` and `max`; steps, distance, active calories and total calories are summed into `total`. Every type starts at every record, so nothing changes for a receiver until you choose otherwise.

The shape is the Android app's, described with the merge rules on its page under [Data resolution](https://github.com/owen282000/life-dashboard-companion-app/blob/main/docs/webhook.md#data-resolution): a bucketed series replaces its records under the same key, every bucket has `bucket_start`, `bucket_end` and `sample_count` and never the record's own field, windows are aligned to the clock in UTC, and `_resolutions` names the window per series:

```json
"heart_rate": [
  { "bucket_start": "2026-02-05T08:00:00Z", "bucket_end": "2026-02-05T08:01:00Z",
    "sample_count": 12, "avg": 72.4, "min": 66, "max": 81, "sources": ["Owen's Apple Watch"] }
],
"steps": [
  { "bucket_start": "2026-02-05T08:00:00Z", "bucket_end": "2026-02-05T09:00:00Z",
    "sample_count": 40, "total": 1840, "sources": ["Owen's iPhone"], "complete": true }
],
"_resolutions": { "heart_rate": "1m", "steps": "1h" }
```

`sources` holds the records' `source` names, so HealthKit's names here too. An interval record (steps, distance, calories) counts whole in the window it starts in. The records' `uuid`s do not travel with a bucket, and deletions of records in a bucketed series still name those `uuid`s in `deleted_records`.

When the windows go out:

- **The automatic syncs and the Sync Health Data action** send a window once it has closed, whole, as the Android app does. The samples of a window still filling stay on the iPhone, encrypted and out of iCloud backups, and are saved together with how far the sync has read, so a sync that iOS cuts off sends a window neither twice nor without them. A type still catching up past its cap per sync, or not read in a sync, keeps its windows open until its next read. A sync whose new records all fall in windows still filling posts no records; deletions that are waiting still go out on their own.
- **Sync Now** is an incremental sync like the automatic ones, so it sends a window once as well. When it runs several payloads in a row for a type still catching up, a window cut by where one payload stops is held for the next. **Preview payload** reads the last 7 days and shows those types as the week's closed windows, without holding or storing anything.
- **Backfill** sends each window once, whole, with the backfill window it starts in, so a bucket can end a few minutes after that payload's `window_end`. The window cut by the start of the backfill range and the one still filling at its end are left out. Like the Android app's backfill, it sends windows a receiver may already have; the payload says `"backfill": true`.
- **A type set back to every record** sends the samples it was holding as records, with their `uuid`s, where the Android app drops them.

A window can still go out a second time: a record reaches the iPhone late, from a Watch that syncs hours afterwards, or an app deletes samples and saves them again, and a payload from the retry queue can arrive twice. As on Android, what a receiver does with a bucket for a window it holds depends on `complete`:

- **`"complete": true`: replace the stored window.** Steps, distance, active calories and total calories go out this way: before a sync sends their closed windows it reads them whole from HealthKit, so the bucket holds every sample the window has, not only the ones that arrived. Adding it to the stored one would count a sample that was saved again twice. A backfill reads them from window bound to window bound and marks its windows the same way.
- **No `complete`: combine** by the Android page's rule, adding buckets with the same `bucket_start` up. Measured series (heart rate, heart rate variability, oxygen saturation, respiratory rate) always go out this way: a sample that comes again leaves the window's `avg`, `min` and `max` as they were and only raises `sample_count`. Steps, distance and calories go out this way when the sync could not read the window whole, for example after a long pause, when it would take more than 24 reads, or when more samples share one instant than one read holds. 1.6.0 and older never mark a bucket.

The Life Dashboard integration reads the measured series only, and combines them; its day figures for steps, distance and calories come from `daily_totals`. MQTT and `daily_totals` are not affected: they never carried records.

## Backfill

**Backfill**, **Send history** under **What to send**, sends 30 or 90 days, 6 months, 1, 2 or 5 years, or all history from the oldest record (nothing before 2000), in 3-day windows, oldest first, with the Android app's fields: `backfill`, `window_start`, `window_end` and `window_complete`. The records are the ones a sync sends, `uuid` included, so the overlap deduplicates. `daily_totals` in a backfill payload covers every whole day of its window. Each sleep session and menstruation period goes out once, in the window it ends or starts in.

`window_complete` is always `false` on iOS. HealthKit does not tell an app that it may not read a type, so the app cannot vouch that a window is complete.

Backfill payloads go only to webhooks, never to MQTT or the retry queue.

## What iOS does not send

- `screen_time` and the Screen Time payload: see [What iOS does differently](features.md#what-ios-does-differently)
- `_diagnostics` and `records_outside_window`
- the writeback block of a sync and anything from the Android page's "Inbound" section: the iPhone app does not write into Apple Health. Only the test ping carries a `writeback` block, with one field; see [The test ping and the answer](#the-test-ping-and-the-answer)

A receiver written for Android works unchanged, as long as it treats these as optional.

## The test ping and the answer

**Test ping**, **Send test** and the check after pairing send the same small request:

```json
{
  "app_version": "1.13.0",
  "message": "Test ping from Life Dashboard",
  "source": "healthkit_ios",
  "test": true,
  "timestamp": "2026-11-22T10:00:00Z",
  "writeback": { "answer": "body" }
}
```

`"answer": "body"` in `writeback` is new and is the Android app's field: it asks the Life Dashboard integration, from 1.3.0, to put the signature of its answer inside the body. Any other receiver can ignore it, and a receiver that never answered with more than a status has nothing to change.

The app reads the answer for two things. One is to learn that the Life Dashboard integration is what answers at an address, from any delivery; see [An empty answer from Home Assistant](#an-empty-answer-from-home-assistant). The other is the check after pairing, which shows the pairing as confirmed when both of these hold:

1. **The answer is signed.** Either the body is the signed form, `{"life_dashboard_signed": 1, "answer": "<the answer as text>", "signature": "sha256=<hex>"}`, and `signature` is the HMAC-SHA256 of the UTF-8 bytes of `answer`; or it is a plain JSON answer with that HMAC over the whole body in an `X-Signature` header, as the integration before 1.3.0 and the Life Dashboard Stack send it. The key is not the secret itself but HMAC-SHA256(secret, `life-dashboard-response-v1`), so a captured request can never be played back as an answer. For the signed form the signature inside decides, whatever the header says, and `life_dashboard_signed` must be 1.
2. **It answers this request.** The answer holds a `life_dashboard` object, and its `writeback.in_reply_to` is the `X-Signature` the app put on the ping.

Home Assistant Cloud passes on the status, the body and the Content-Type of an answer and no other header, which is why the signed form exists. A plain answer that names the request but arrives without any signature, from a receiver whose `life_dashboard` object has no `signed_body`, is what an integration before 1.3.0 looks like through a cloudhook: the pairing still counts, as it did before, and at a Home Assistant address the sheet asks to update the integration. A plain answer without a signature from a receiver that does announce `signed_body` does not confirm.

The app holds the Android app's full check of an answer as well (a body of at most 256 KiB, the write-back protocol `life_dashboard.writeback` equal to 1, `issued_at` within 10 minutes of the iPhone's clock, at most 200 readings), tested against the same examples as the Android app and the integration: [protocol/vectors](https://github.com/owen282000/life-dashboard-ha/tree/main/protocol/vectors) in the integration's repository, copied unchanged into `LifeDashboardCompanionTests/protocol`. The iPhone app has no use for the rest of that check yet, since it writes nothing into Apple Health.

## Delivery, retries and signing

Every configured webhook URL receives each payload as a JSON POST. A sync counts as delivered when at least one URL accepted it. The Logs tab shows the result per URL.

A failed post is tried up to 3 times in total, with 1 and 2 seconds in between, but only for network errors, timeouts, HTTP 408, 429 and 5xx. Other errors, such as 401 or 404, fail at once. An empty 200 from Home Assistant can count as such a failure too, see [below](#an-empty-answer-from-home-assistant). An attempt gives up once the connection stands still for 10 seconds, as in the Android app, so a server that hangs holds a payload up for about 33 seconds; a large payload on a slow connection is not cut off as long as it keeps moving.

Redirects are followed only on the same host: the same port, or `http` on port 80 moving up to `https` on 443, at most 5 in a row. The app sends the same POST there, with the same body, signature and headers, also after a 301, 302 or 303, which iOS on its own would turn into a GET without a body. A redirect to another host, or from `https` down to `http`, is not followed: it would send the body, the signature and your custom headers to an address you did not enter. Behind a login proxy such as Authelia, Authentik or Cloudflare Access, that redirect goes to the login page, which answers 200 to a request that never reached the webhook. Such a 3xx counts as a failed delivery, so the payload stays queued, and the log names the host it pointed at: enter the final address as the webhook URL instead, or let the proxy pass the webhook path without a login.

A Google Apps Script web app (`https://script.google.com/macros/s/.../exec`) is the one exception, as in the Android app. Apps Script runs `doPost` on the POST itself and then answers `302` with the script's output parked on `script.googleusercontent.com`. By then the payload has arrived, so the app counts it as delivered and reads that answer with a plain `GET`, without the body, the signature or your custom headers. The POST is never repeated for it, because that would run the script twice, and an answer that cannot be read does not undo the delivery. Only a `301`, `302` or `303` from a `/macros/` path on `script.google.com` to a `/macros/` path on `script.googleusercontent.com`, both over `https` on port 443, counts. Deploy the script as a web app with **Who has access** set to **Anyone**: otherwise Google sends the POST to its sign-in page, nothing reaches the script, and the log says so. Apps Script cannot read request headers, so it cannot check `X-Signature` or a custom header; put a long random token in the URL instead (`.../exec?token=...`) and have the script compare `e.parameter.token` before it writes anything.

Every sync payload goes into a queue on the phone before it is posted, and leaves it once a URL accepted it, so a sync that iOS suspends or ends halfway loses nothing: the payload is sent again, and can arrive twice. A payload that was not delivered is sent again when the network comes back, at the next sync or background task, or with **Retry Now**, oldest first; the automatic retries wait for quiet hours to end. A retry goes to the webhook URLs configured at that moment, with the custom headers and signing secret configured then, as in the Android app: a new API key or a new address also reaches what was queued before it, a removed address gets nothing more, and an address that pairing added still gets no custom headers. The queue stops at the first payload that fails, so the rest keep their order. One retry posts for at most 2 minutes, as in the Android app, and in the background it stops while 10 seconds of the time iOS gives are left, for the sync after it; the rest waits for the next retry. A payload that every failing URL refused as such, with HTTP 400, 413 or 422, does not hold them up: it is skipped and stays queued, in case the receiver gets fixed, and is offered again once a day rather than at every retry, so it does not add a failed row to the log for every sync; **Retry Now** offers it at once. Payloads queued after it may then arrive before it: use `sequence` to order them. A payload older than 7 days is dropped when the receiver answers its next delivery with an error, however many attempts it had before, so an iPhone that could not sync for a week still tries it once. A delivery that reached no receiver, because the iPhone was offline, the name did not resolve or the connection timed out, drops nothing, and neither does one that iOS cut off. The queue holds up to 700 payloads, the Android app's limit; past that the oldest one is dropped. The Logs tab then gets a failed row with its payload, saying whether it was refused, not delivered or pushed out of a full queue, and a notification says how many syncs were lost.

iOS allows plain `http://` only to the home network: an IP address, a `.local` name or a name without a dot. Use `https://` for anything else.

With an HMAC signing secret set for an address (tap the destination on the Health tab), every POST to that address carries:

```
X-Signature: sha256=<hex of HMAC-SHA256(secret, raw request body)>
```

This is the Android app's scheme, so one check covers both. Recompute it over the raw body:

```javascript
const crypto = require('crypto');

function verifySignature(req, secret) {
  const expected = 'sha256=' + crypto
    .createHmac('sha256', secret)
    .update(req.rawBody) // the exact raw request body bytes
    .digest('hex');
  const actual = req.get('X-Signature') || '';
  return actual.length === expected.length &&
    crypto.timingSafeEqual(Buffer.from(actual), Buffer.from(expected));
}
```

The Android page has [example receivers](https://github.com/owen282000/life-dashboard-companion-app/blob/main/docs/webhook.md#example-backend-integrations).

### An empty answer from Home Assistant

Home Assistant answers an empty `200` to a webhook that is not registered, for example in the first seconds of a start, when its web server is up and the integration is not. The integration itself answers every payload it takes with a signed JSON body. So once an address has given such an answer, the app no longer takes an empty 2xx from it as a delivery: it is tried again like a 503, the payload stays in the queue in its order, and the log says that Home Assistant answered and the integration did not.

- **What counts as that answer.** Signed with the secret of that address, in the `X-Signature` header or inside the body, naming the request in `writeback.in_reply_to`, and with a number in `life_dashboard.writeback`. The Life Dashboard Stack sends no such number, so it is never held to this, and neither is any other receiver: an empty 200 or 204 from n8n, Node-RED or a script of your own stays a delivery.
- **Home Assistant Cloud** drops the header, and only the test ping asks for the signature inside the body. An address through Home Assistant Cloud is therefore learned from the check after pairing, or from **Send test** or **Test ping**, not from a sync.
- **An integration that is off or removed** gives the same empty 200 for as long as it is, so the deliveries fail and wait in the queue under the rules above.
- **Something else at the same address.** Remove the destination and add it again. Changing its secret or headers also makes the app forget what answered there, until the integration answers again.
