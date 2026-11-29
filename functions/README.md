# Malaaby Cloud Functions — push notifications

| Function | Trigger | What it does |
|---|---|---|
| `sendPushForNotification` | new doc in `notifications` | Pushes it to every device of `userId`, removes dead tokens, sets `pushSentAt` / `pushDelivered` |
| `bookingReminders` | every 15 min (Cairo time) | Creates a "game starts soon" notification ~1 h before each upcoming booking (`reminderSent` prevents repeats) |
| `notifyVenueOnNewBooking` | new doc in `bookings` | Notifies venue owners + court admins (flags deposits that need review) |
| `notifyVenueOnCancellation` | booking → `cancelled` by the player | Notifies venue owners + court admins |

Device tokens live in `users/{uid}.fcmTokens` (array; the app adds the current device on sign-in and removes it on sign-out). `fcmToken` is the legacy single token and is still read.

## Deploy

```bash
npm install -g firebase-tools
firebase login
cd functions && npm install && cd ..
firebase deploy --only functions,firestore:indexes --project padel-5bb05
```

Region is set in `index.js` (`setGlobalOptions`). It must be compatible with the Firestore database location — if deploy complains, change it (e.g. `europe-west1` for `eur3`).

## Test

```bash
cd functions && npm test                       # unit tests
firebase emulators:start --only functions,firestore   # local triggers
firebase functions:log                          # production logs
```
