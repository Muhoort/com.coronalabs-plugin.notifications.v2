# Muhoort's fork of plugin.notifications.v2

Fork of [coronalabs/com.coronalabs-plugin.notifications.v2](https://github.com/coronalabs/com.coronalabs-plugin.notifications.v2)
(MIT), used by the Muhoort app's **iPhone** build only. Android, the
simulators and everything else still come from upstream.

## Why

On the iPhone the app never received a `notification` event when a
notification was tapped, or when one arrived while the app was open.
`registerForPushNotifications` makes the plugin's object the
`UNUserNotificationCenter` delegate (`src/ios/Plugin/NotificationsV2Plugin.mm`),
and from then on iOS hands taps and in-app arrivals to that delegate only, not
to the `UIApplicationDelegate` methods in `CoronaNotificationsDelegate.mm`.
Upstream had the delegate's two methods commented out ("TODO: Migrate to
modern notifications"), so both were dropped.

## The change

`NotificationsV2Plugin.mm`, `@implementation CoronaNotificationsPluginDelegate`:

- `willPresentNotification`: dispatches the event with state `active`. When
  the app's listener returns true (`Runtime:dispatchEvent`'s result,
  `NotificationEvent::DispatchHandled`), the app has shown it itself and iOS
  neither shows nor files it (`None`). Otherwise iOS shows no banner of its
  own and files the notification in Notification Centre
  (`UNNotificationPresentationOptionList`, iOS 14+). A notification
  whose `custom` table has `presentInForeground = true` (Muhoort's event
  reminders) gets iOS's own banner and sound as well, as calendar apps do:
  a tap opens it through `didReceiveNotificationResponse` and clears it from
  the list; dismissed, it stays there.
- `didReceiveNotificationResponse` (the default action, a tap): dispatches the
  event with state `inactive`, as the old `didReceiveLocalNotification` did.
- Both dispatch what the old path did: a push as `IPhoneRemoteNotificationEvent`,
  a local one as `IPhoneLocalNotificationEvent` (title, alert, custom).

## Build and use

- `.github/workflows/muhoort-ios.yml` runs `muhoort/build_ios.sh` on a Mac:
  Solar2D's headers from the Solar2D download, both targets for arm64,
  checks, and two archives:
  - `dist/iphone.tgz`: the **Firebase** variant, the one the app uses
    (`libNotificationsV2Plugin.firebase.a`, the static Firebase frameworks of
    `src/ios/EmbeddedFrameworks`, `metadata.firebase.lua` as `metadata.lua`,
    as upstream's `src/ios/build.sh` lays out `BuiltPlugin/Firebase/iphone`).
    The app registers with `useFCM = true` and the server sends through
    Firebase; without Firebase linked the plugin turns `useFCM` off and the
    phone's Apple token is refused by Firebase, so no push arrives
    (muhoort-1 and -2, and upstream's GitHub release, were plain).
  - `dist/iphone-plain.tgz`: the plain variant (`libNotificationsV2Plugin.a` +
    `metadata.lua`, as upstream's `2023.3693-iphone.tgz`).
- Run it by hand with a tag (e.g. `muhoort-1`) to publish the archive as a
  release asset. The app's iOS build (MuhoortApp `tools/ios-build/plugins.sh`)
  downloads it to `~/Solar2DPlugins/com.coronalabs/plugin.notifications.v2/iphone/data.tgz`.
- Upstream's `publish.yml` is disabled here (it publishes to the Solar2D directory).

## Watching upstream

Whenever Muhoort's notifications are worked on, or before a release, check
upstream for changes since the fork point:

```
git fetch upstream
git log --oneline master..upstream/master
```

If upstream fixes the delegate, go back to upstream's release and retire this
fork. If upstream changes other things, merge them here and rebuild.
