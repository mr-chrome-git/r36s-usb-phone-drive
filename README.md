<p align="center"><img src="logo.png" alt="R36S USB Phone Drive logo" width="420"></p>

# R36S USB Phone Drive

Plug a USB-C cable from your PC into your R36S and its games partition
appears as a drive in Windows Explorer — like plugging in a phone.
Drag your games in, eject, done. No Wi-Fi dongle, no removing the SD card.

**Tested and working on:** R36S running **dArkOSRE (03082026)**,
kernel **4.4.189**.

> dArkOSRE does not ship the USB drive driver (`g_mass_storage`), so this
> tool includes it, built for that kernel. See
> [MODULES-SOURCE.md](MODULES-SOURCE.md) for exactly where the modules
> come from and how to rebuild them.

## Install

You need an SD card reader for the one-time setup.

1. Download `dist/r36s-phone-drive.zip` (or clone this repo) and unzip it.
2. Turn the R36S off, put its SD card in your PC, and open the big
   **EASYROMS** drive, then its `tools` folder.
3. Copy **both** of these into `tools`:
   - `USB Phone Drive.sh`
   - the whole `usb-phone-drive-modules` folder

   Copying only the script will not work — the driver lives in that folder.
4. Put the card back in the R36S and turn it on.

## First run: check compatibility (do not skip)

1. On the R36S: **Options → Tools → USB Phone Drive**
2. Choose **1 "Check compatibility"**. This is read-only; it changes
   nothing. It also saves `usb-drive-check.log` on the games drive.
3. Only continue if it says **SUPPORTED**. If it says **NOT SUPPORTED**,
   stop — see [Compatibility](#compatibility).

## Copy games (like a phone)

1. In USB Phone Drive choose **2 "Start phone drive (TF1 card)"**
   for the games partition on the main card, or
   **3 "Start phone drive (TF2 card)"** if your games are on a
   second SD card in the TF2 slot (see [TF2 second card](#tf2-second-card)).
   The driver installs itself the first time; anything it replaces is
   backed up.
2. Say **Yes** and wait a few seconds.
3. Plug a **data** cable from your PC into the R36S **OTG** port
   (not DC — DC is charging only). A PC USB-A port with a USB-A to
   USB-C data cable works best. A charge-only cable will not work.
4. A drive appears in Windows Explorer. That is **only your games
   partition**. The system (root) partition is never exposed, and
   BOOT is only ever shown read-only (see below).
5. Copy games into the right system folders (`gba`, `psx`, `snes`, …)
   and wait until copying finishes 100%.

## TF2 second card

You can keep your games on a second SD card in the **TF2** slot and
still copy games to it with phone drive.

Set the second card up once:

1. On your PC, format the second card as **exFAT** and give it the
   label **ROMS** — not `EASYROMS`, reusing that name can cause boot
   problems. Formatting erases the card.
2. Turn the R36S **off**, insert the card in the **TF2** slot (the
   main system card stays in TF1), and turn it on.
3. Press **Start → Options → Advanced → Switch to SD2 for Roms**.
   dArkOSRE detects the card and creates the game system folders
   (`gba`, `psx`, `snes`, …) on it automatically.
4. Your existing games are **not** moved for you. Copy them to the
   new card yourself (phone drive below, or a card reader). BIOS
   files then belong in the `bios` folder on the TF2 card.
5. From then on, **both cards must stay inserted** for the R36S to
   boot. To go back to games on the main card, use
   **Start → Options → Advanced → Switch to Main SD for Roms**.

Then, to copy games to the TF2 card with phone drive, choose
**3 "Start phone drive (TF2 card)"** instead of option 2, and follow
the same steps: data cable into the **OTG** port, copy games, eject
in Windows first, then stop on the R36S. All the same safety checks
apply — only the TF2 games partition is exposed, never boot/root.

If option 3 says "TF2 card not found", the switch in step 3 has not
been done yet, or the card is not seated/formatted exFAT. If
dArkOSRE itself says it could not find the SD card, reseat the card
with the power off and check the exFAT format on your PC first.

## BOOT files (read-only)

Option **4 "Start phone drive (BOOT files, read-only)"** shows the
small **BOOT** partition (the startup files on the TF1 card) to your
PC — **read-only**. You can look at the files and copy them out
(for a backup, or to check a config), but you cannot edit, delete,
or add anything. Windows will refuse writes; that is on purpose.

Why read-only: deleting or renaming the wrong BOOT file stops the
R36S from starting at all. Read-only means phone drive can never
break startup, even by accident. Before exposing BOOT, the tool
syncs and remounts `/boot` read-only on the handheld, verifies it,
and only then shows it to the PC with the gadget's read-only flag.
`/boot` stays read-only until you reboot — that is normal and safe.
The root/system partition is never exposed in any mode.

If you really need to **edit** a BOOT file, do it the safe way:
turn the R36S off, put the TF1 card in a PC card reader, open the
**BOOT** drive, copy the file you want to change as a backup first,
then edit. Never delete or rename BOOT files unless you are
completely sure — a missing startup file means a black screen.

Stop BOOT mode the same way as games: eject in Windows first, then
press **A** on the R36S and choose **Yes**.

## Stop (always in this order)

1. In Windows, **eject the drive first** (right-click the drive →
   Eject, or use the USB icon near the clock). Wait for "safe to remove".
2. On the R36S press **A**, choose **Yes**, and wait for "Games are back".
3. Now unplug the cable.
4. If new games do not show, restart EmulationStation or reboot.

## Safety warnings

- **Never unplug while copying.** Always eject in Windows first.
  Unplugging mid-write can corrupt the SD card.
- **Never format the drive** if Windows asks. Click No / Cancel.
- Games mode exposes only the games partition. BOOT mode exposes
  only BOOT, read-only. The root/system partition is never shown.
- Never delete or rename BOOT files. BOOT mode is read-only so you
  cannot; with a card reader, back up first and be sure.
- Do not play games on the R36S while the drive is on — the games
  menu pauses, which is normal.
- Phone drive, a Wi-Fi adapter, and USB network mode all use the OTG
  port and cannot run at the same time. Stop one before using another.
- Start with a good battery; the OTG port may not charge the R36S.

## How it works

The script uses the Linux USB gadget mass-storage driver
(`g_mass_storage`) to present the games partition to the PC as a USB
drive. Before starting, it cleanly unmounts the games partition on the
handheld (it aborts if the partition is busy — it never force-unmounts),
so the PC and the R36S never write to the card at the same time. It
auto-stops and remounts the games partition if the cable is unplugged
after connecting, or if no PC connects within 5 minutes. BOOT mode is
different: `/boot` is never unmounted while the system runs; it is
synced, remounted read-only, verified, and exposed with
`g_mass_storage ro=1`, so neither side can write to it. It does not
modify the device tree (DTB).

## Compatibility

- The board must support USB device mode: a UDC must be present and
  the OTG port's `dr_mode` must not be host-only. The compatibility
  check verifies this read-only. If your board is host-only, phone
  drive cannot work on it even with the driver — do not patch your DTB
  for this tool.
- The bundled modules are built for kernel **4.4.189, aarch64**
  (vermagic `4.4.189 SMP mod_unload aarch64`), matching dArkOSRE
  (03082026) on the R36S. Other kernels or firmware need the modules
  rebuilt for that kernel — see [MODULES-SOURCE.md](MODULES-SOURCE.md).
- Tested with Windows. Other PC operating systems should see a standard
  USB mass-storage drive, but are untested.

## Troubleshooting

- **No drive in Windows?** Wrong port (must be OTG, not DC),
  charge-only cable, or try another cable / PC USB port.
- **It stopped by itself after 5 minutes?** That is on purpose when no
  PC connects. Just start again.
- **Buttons frozen?** Eject in Windows first, then hold power for
  10 seconds to turn off, and turn on again. Games come back by
  themselves on reboot.
- **"Could not unmount"?** Close any game or file manager and try again.
- Still stuck? The compatibility check saves `usb-drive-check.log` on
  the games drive — include it when asking for help.

## Uninstall

1. If phone drive is on, choose **5 "Stop / put games back"** first.
2. Delete `USB Phone Drive.sh` and the `usb-phone-drive-modules`
   folder from the `tools` folder on the SD card.
3. Reboot.

The installed driver files stay in `/lib/modules` (harmless); backups
of anything replaced are in `/root/usb-phone-drive-backup-*`.

## Credits

Idea and testing: **Chrome**. Built together with **Chrome Bot**.

## License

The script and documentation are MIT licensed — see [LICENSE](LICENSE).
The bundled kernel modules are unmodified GPL-2.0 Linux kernel code;
see [MODULES-SOURCE.md](MODULES-SOURCE.md) for source and build details.
