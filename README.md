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

1. In USB Phone Drive choose **2 "Start phone drive (main card)"**
   (choose **3** only if your games are on a second SD card).
   The driver installs itself the first time; anything it replaces is
   backed up.
2. Say **Yes** and wait a few seconds.
3. Plug a **data** cable from your PC into the R36S **OTG** port
   (not DC — DC is charging only). A PC USB-A port with a USB-A to
   USB-C data cable works best. A charge-only cable will not work.
4. A drive appears in Windows Explorer. That is **only your games
   partition** — the boot and system partitions are never exposed.
5. Copy games into the right system folders (`gba`, `psx`, `snes`, …)
   and wait until copying finishes 100%.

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
- Only the games partition is exposed. Boot/root are never shown.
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
after connecting, or if no PC connects within 5 minutes. It does not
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

1. If phone drive is on, choose **4 "Stop / put games back"** first.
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
