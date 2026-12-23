<p align="center">
  <img src="assets/icon-1024.png" width="160" alt="CloseToQuit icon">
</p>

<h1 align="center">CloseToQuit</h1>

<p align="center"><b>Close the last window, the app quits. Like Windows.</b><br>
A tiny, free, open-source macOS utility. No Dock icon, no menu bar icon, no settings screen.</p>

---

On a Mac, clicking the red ✕ closes the window but leaves the app running. It stays in your Dock,
uses memory, and you have to remember to press ⌘Q.

CloseToQuit fixes that. When you close an app's **last** window, it quits the app for you.

## Safe by default

It's built on one rule: **if it isn't sure, it does nothing.** The worst case is that an app stays
open, the same as macOS normally does. It never quits an app by mistake.

- **Quits politely.** It sends the same request as ⌘Q, so apps still ask *"Save changes?"*.
  Nothing is force-killed and unsaved work is never lost.
- **Only the last window.** Closing one of two windows does nothing.
- **Leaves these alone:** minimized windows, hidden apps (⌘H), windows on other desktops and
  full-screen windows.
- **Never touches** Finder, menu-bar apps or background apps.
- **You choose exceptions.** Want Mail or Messages to keep running? Add them to the exclude list.

## Install

You need macOS 13 or later and Apple's free command line tools. If you don't have the tools,
`xcode-select --install` will offer to install them.

```sh
git clone https://github.com/saidmaamari/close-to-quit.git
cd close-to-quit
./build.sh
open ~/Applications/CloseToQuit.app
```

Then:

1. macOS asks for **Accessibility** permission. Turn on **CloseToQuit** in
   *System Settings → Privacy & Security → Accessibility*. It needs this to see when windows close.
   It can't read your files and it has no network access.
2. That's it. CloseToQuit adds itself to *Login Items* so it starts with your Mac.

> Apps that were already open before CloseToQuit started may not quit on close until you've
> quit and reopened them once. CloseToQuit didn't see their windows open, so it plays safe.

## Exclude apps

Add one bundle ID per line to `~/.config/close-to-quit/exclude.txt`:

```
com.apple.mail
com.apple.MobileSMS
```

To find an app's bundle ID, run `osascript -e 'id of app "Mail"'`.

## How it works

About 300 lines of Swift in [`main.swift`](main.swift). Read it before you run it.

1. It watches each regular app through the macOS Accessibility API and records every standard
   window the app opens, by window ID.
2. When one of those windows closes, it waits 0.8 s, which lets apps that swap one window for
   another open the new one.
3. It quits the app only if: the app has no standard windows left, none of its recorded windows
   still exist anywhere (other desktops, full screen), nothing of the app is on screen, and the
   app isn't hidden or excluded.

It reads window IDs with `_AXUIElementGetWindow`, an undocumented but long-standing read-only
function that window managers such as Rectangle and AltTab also use. There is no other
private API, no network code, and it needs no admin rights.

The log is at `~/Library/Logs/CloseToQuit.log`. Run with `--dry-run` to log what it *would* quit
without quitting anything, or `--debug` for detailed logging.

## Uninstall

```sh
./uninstall.sh
```

Then remove CloseToQuit from *Accessibility* and *Login Items* in System Settings.

## Notes

- After you rebuild, macOS treats the new build as a different app. Remove CloseToQuit from the
  Accessibility list and turn it on again.
- The bundle is signed ad-hoc (no Apple Developer certificate), which is why you build it from
  source instead of downloading a prebuilt app.

## License

[MIT](LICENSE)
