# What Tind has and has not been tested on

Plain words, for friends and for the release notes. "Tested" means it ran on a real machine, not only in the
automatic build tests. Last updated 1 January 2027 (Tind 1.1, Stetind).

Tind is Debian 13 with a thin layer on top. Hardware support itself (graphics, Wi-Fi, Bluetooth, sound, laptops,
printers) comes from Debian and is not retested here. This list covers only what Tind changes: its packages, the
installer setup, boot fixes, the NVIDIA setup and the update channels.

## Tested on real hardware

- **Desktop, AMD Radeon RX 6700, legacy BIOS boot.** Daily use, games (Lutris, Wine, Steam), the always-on tunnel to
  servr.no, and a silent update arriving through the daily timers.
- **ASUS VivoBook X412DA laptop, AMD Ryzen 3 3200U, UEFI with Secure Boot.** A clean install of Tind 0.4 with the default
  options, Wi-Fi, Bluetooth, sound, webcam, suspend and battery, a silent update, and the accent colours. Also an install
  with **Encrypt system** ticked.
- **Lenovo Yoga Slim 7 14APU8 laptop, AMD Ryzen 7 7840S.** Daily use since December 2026. Sleep needs one fix from
  `tind-fix` (a fault in the laptop's BIOS); with it the laptop sleeps properly.
- **The Tind-VPN** (tind-wireguard 0.3.4): on two laptops, at home, on guest Wi-Fi and on a phone's hotspot, also moving
  from one to another.
- **Proton VPN's split tunneling** (27 Dec): on a laptop with a kernel from backports, an excluded Firefox goes past Proton,
  and pages on servr.no open through the Tind-VPN while Proton is on.
- **The hotkey set** (28 Oct), including Super+G for Lutris and Super+J for the news reader (22 Dec).
- **The sleep guard** (22 Dec): Suspend in the menu, the automatic timer and the power button, with Steam and Claude
  Desktop open. See `docs/SLEEP-GUARD.md`.

## Tested only by the automatic build (a virtual machine, no real hardware)

- Installs on UEFI, with and without Secure Boot, and on legacy BIOS; the optional app boxes ("extras").
- The first-boot step that turns on Debian's non-free packages, and the Stetind default wallpaper.
- Installs with **Encrypt system** ticked on legacy BIOS, and without internet (22 Dec): the disk is unlocked with the
  passphrase at the start. Use only the letters a to z and digits in the passphrase: the boot menu asks for it with
  an American keyboard layout.
- All eight app boxes ticked in the installer (27 Dec): all 22 apps are there after the first start.
- Proton VPN's split tunneling service (27 Dec, tind-extras 0.1.16): it starts, also after a restart and with Secure Boot
  on, and it notices when an app starts. The kernel headers it needs come along with Proton VPN. Tested on kernel 6.12.
- The Secure Boot key for NVIDIA's driver, `tind-gpu secureboot` (27 Dec): Debian's real driver is refused before and
  accepted after the blue screen, without a card in the machine.
- NVIDIA's driver following the hardware (22 Dec): removed by the installer without a card, removed and installed with
  Debian's real packages for made-up computers. No real NVIDIA card has been in a Tind computer yet.
- Hiding NVIDIA's Vulkan file on machines without an NVIDIA card (the logic is tested with faked commands).
- The tunnel to servr.no (23 Dec, tind-wireguard 0.3.4): staying off when you switch it off (tested with faked
  commands), saying so when the server does not answer, and handing `servr.no` names
  back to the network's own DNS while the server is silent, so updates keep coming (also tested with a real tunnel and
  real DNS servers in a test machine).
- The DNS warning in `tind-report` and the daily checks: it names a network link that carries the internet but has no
  DNS server (the internet then seems down although addresses still answer).
- Saved wired settings following a network card that got a new name because a card was added (1 Nov): tested with
  faked commands and with a real rename in the test machine, not yet on a real one.
- When memory runs out, the biggest program is closed instead of a small part of the desktop (31 Dec, tind-desktop
  0.1.31): tested in a virtual machine with stand-ins, not on a computer that really ran full. It counts from the next login.
- An old disc image with a Windows half and a Mac half opens on the Windows half (1 Jan, tind-desktop 0.1.32): tested in a
  virtual machine with GNOME's own mounter and discs made for the test, not yet with a real 90s disc.
- Free stand-ins for Microsoft's fonts (Calibri, Cambria, Arial, Times New Roman, Courier New), so documents keep their
  layout. Aptos, the newest Office font, has no stand-in in Debian.
- A kernel setting for games that Linux otherwise slows down (split locks): no such game has been tried.

## Not tested by anyone yet

- **Any real NVIDIA card**: Debian's driver (550) and the nouveau fallback for older cards.
- **A fresh install on a legacy-BIOS machine** from the finished installer.
- **The optional app boxes on a fresh install on real hardware.**
- **The top bar's workspace numbers on a second monitor**, and hotkeys on a machine whose user had already changed them.
  If Dash to Dock's own "keyboard shortcuts" are switched on in its settings, log out and in again so the two do not
  fight over the keys.
- **The AI assistant box** (an opt-in box in Tind Apps since 9 Nov; built on the `ai-box` branch from 28 Oct): the
  walls (two system users, the `tind_ai` firewall table, the sandboxed services), redaction and one request end to end
  were checked in the build's virtual machine against a fake provider until the merge. The ISO does not carry the box;
  since 22 Dec a separate job installs it in a booted Tind in a virtual machine and runs all of these checks again
  whenever the box changes. The window opens on real hardware (Morten, 29 Oct, laptop). Run against Scaleway
  (gpt-oss-120b) on Morten's desktop on 25 Nov: the key, the redaction preview and a log-based answer work. The chat window (29 Oct) is checked under Xvfb and in the
  build's screenshots only. The task templates (chips above the input box, 2 Nov) are checked by unit tests and under
  Xvfb, not on a real machine; so are the two template groups (Computer, Everyday: 13 templates with number, choice and
  tick-box fields, 27 Nov) and the answer language chosen per chat (English, Norsk, Cantonese), whose answers from a
  real model are not checked yet. The `~/TindAI` folder (3 Nov: the Markdown chat archive with names and addresses put
  back, saved documents, the export moved in) is checked by unit tests, under Xvfb and in the build's virtual machine
  with a fake provider; moving real old chats and `~/AI-export` on a used machine is not. Word, PDF and ODT are made by
  LibreOffice Writer, which is not on the ISO: checked outside the build only, not opened in a real Word.
- **Tind Apps with single apps** (10 Nov): each box opens a list of its apps; installed apps are grey and locked, a
  box with everything installed is locked too, and one password covers everything ticked. The status check and single
  installs (Nextcloud alone, GameMode alone) run in the build's container, and the window is checked under
  Xvfb (an older GTK than trixie's) and in the build's live-session screenshot only. Not yet run on a real machine: the
  window on trixie's GTK, the password prompt, the refresh after an install, and the Flathub apps (Spotify, Bitwarden)
  shown as installed after a real install. The Xbox controller drivers are not in Debian 13, so their tick is hidden.
- **The progress bar in Tind Apps** (24 Dec): tried with real installs under Xvfb on another Debian-like system, and
  apt's progress lines are checked in the build with trixie's own apt. Not yet run on a real machine; the time left is
  an estimate, and nobody has compared it with a big box such as Games.
- **Silent updates for Flatpak apps, Signal, VS Code, Claude Desktop and Proton VPN** (24 Dec): the build checks that they
  are switched on. The updates themselves were tried against stand-in repositories only. Whether a Proton VPN update
  interrupts a connection that is up is not known.
- **Updates while Proton VPN is on and the Tind-VPN's server is silent** (27 Dec, tind-wireguard 0.3.5): the names then go to
  Proton's DNS. Tested in a virtual machine with a stand-in for Proton.
- **The News reader box** (NewsFlash and nyhet'r, 22 Nov): NewsFlash from Flathub logs in to nyhet'r and follows the
  dark theme on Morten's desktop (tried by hand, through the Tind-VPN). The box script and `tind-feeds` are checked
  with faked commands. Not yet run: the box installed through Tind Apps on a real machine, the first-run notice, what
  NewsFlash shows outside the home network and the Tind-VPN, and reading with the home internet unplugged.
- **Caffeine taken out** (16 Nov): Tind no longer ships the Caffeine extension, because it kept the machine from
  suspending and the screen from blanking even when it was switched off. GNOME itself keeps the machine awake for
  videos and games. Machines installed earlier remove it once at the next boot after the update (`tind-drop-caffeine`;
  nothing else is removed with it), and it leaves the default extension list. Checked with faked commands and on a fresh
  install in the build's virtual machine, not yet on an upgraded real machine. Claude Desktop on Linux can also block
  suspend while a chat is linked to the computer; that is the app's own bug, not Tind's.
- **uBlock Origin from Mozilla** (25 Dec): Firefox installs uBlock Origin from addons.mozilla.org on its first start,
  like Bitwarden, because Debian's version has a security hole without a fix. Until Firefox has been online once, a new
  install has no ad blocker. Machines installed earlier lose Debian's copy at the next boot after the update
  (`tind-drop-debian-ublock`); your own filters stay. Tried with Tind's Firefox version and a stand-in for Mozilla's site,
  not yet on an upgraded real machine. If ads show up after the update, restart Firefox.
- **32-bit and ARM machines**: not supported.

When a friend with one of these setups reports that it works, the line moves up to "tested".
