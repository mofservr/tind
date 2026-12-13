# The sleep guard (`tind-suspend`)

*Since tind-desktop 0.1.24 and tind-branding 0.1.50, 12 December 2026; Suspend in the top-right menu since
tind-desktop 0.1.26 and tind-branding 0.1.51, 13 December 2026. On by default.*

## Why

Some apps keep a lock that stops GNOME from suspending long after they need it. Seen on Tind in November 2026:

- **Steam**: its built-in browser takes "Video Wake Lock" when the store plays a trailer (or Big Picture, or a
  stream) and keeps it until Steam quits.
- **Claude Desktop**: holds a sleep lock ("Electron") and a screen-blank lock whenever it runs, whatever its
  "Keep computer awake" setting says. Closing its window leaves it running.

With either lock, stock GNOME skips the automatic-suspend timer, hides Suspend in Settings, and the power button
does not suspend. The computer stays on all night. Neither bug is Tind's, and neither can be fixed from outside the
app, so Tind works around them.

## What it does

When the automatic-suspend timer runs out (Settings > Power > Automatic Suspend), the power button is pressed, or
Suspend is chosen in the top-right menu, and **only** the apps listed in `/etc/tind/sleep-guard.conf` hold locks that block sleep:

1. Tind closes those apps (`steam -shutdown`; Claude Desktop is ended).
2. It waits up to 30 seconds for their locks to go, then suspends.
3. After waking, it starts again the apps it closed (Steam minimised to the tray), and only those.

It stays out of the way in every other case:

- **Any other lock wins.** If something not on the list blocks sleep or the screen blank (a film playing, a game,
  a backup), Tind closes nothing and suspends nothing: stock GNOME behaviour.
- **A running Steam game** keeps Steam open.
- **One try per idle stretch.** If sleep is still blocked after closing the apps, Tind starts them again and waits
  for you to come back before trying again. After waking it waits a full timer before the next try.
- **The power button follows Settings > Power** ("Power Button Behaviour": suspend, power off, or nothing), on the
  lock screen too, as GNOME does. Virtual machines power off, as in GNOME.
- **Suspend in the top-right menu** looks the same as before. Tind's shell extension (tind-ice) sends it through
  `tind-suspend --menu`; when the guard cannot help, it does what GNOME's menu does (which may ask for a password).

The timer side is a small user service (`tind-sleep-guard.service`) that looks every two minutes, and every 30
seconds while a listed app holds a lock. It does nothing else.

## See what blocks sleep

    tind-suspend --check

lists every lock, says whether Tind would close it, and shows the automatic-suspend delay. `tind-report` has the
same line ("Sleep:") in its summary. `tind-suspend --dry-run` shows what a suspend would close, and `tind-suspend`
on its own suspends now.

## Turn it off or change it

Put your changes in `~/.config/tind/sleep-guard.conf` (the system file stays as shipped):

    [general]
    enabled = no          # the guard is off: the timer and the power button work like stock GNOME

    [steam]
    enabled = no          # leave Steam alone, keep the rest

A section in your file replaces the one with the same name in the system file, so other apps with the same problem
can be added the same way (the fields are explained at the top of `/etc/tind/sleep-guard.conf`). To stop the service
entirely: `systemctl --user mask --now tind-sleep-guard.service`. To give the power button back to GNOME, remove the
"Power button" shortcut in Settings > Keyboard > Custom Shortcuts; at the next login Tind gives the key back to GNOME.

## If people dislike it

Everything is in two packages and can be undone in one update: drop `tind-suspend`, `tind-sleep-guard.service` and
`/etc/tind/sleep-guard.conf` from tind-desktop, and the `tind-power` shortcut and `power-static=@as []` from
tind-branding's `00-tind`, and `_enableSuspendGuard` from tind-ice's `extension.js`. Nothing is written outside the user's own settings, except one stamp file
(`~/.local/state/tind/power-key-seen`). The decision and its reasoning are recorded in the project's decision log
(12 Dec 2026).
