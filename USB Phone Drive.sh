#!/bin/bash
# =============================================================================
#  USB Phone Drive - R36S games partition as a USB drive on your PC
#
#  Like a phone: plug USB-C from the PC into the R36S OTG port, the games
#  partition (EASYROMS) appears as a drive in Windows Explorer, drag games
#  in, EJECT in Windows, then stop here.
#
#  SAFETY DESIGN (this can corrupt the SD card if done wrong):
#   * Games: only the partition mounted at /roms (or /roms2) is exposed
#     read-write, after verifying its label/filesystem.
#   * BOOT files (v1.2): the partition mounted at /boot may be exposed
#     READ-ONLY only (g_mass_storage ro=1), after sync + remounting
#     /boot read-only. Copy files out; editing is impossible by design.
#   * The root filesystem is NEVER exposed, in any mode.
#   * The games partition is cleanly unmounted before the gadget starts.
#     If anything is using it, we abort - never force/lazy unmount.
#     /boot is never unmounted while the system is running.
#   * No DTB changes. If the port is host-only, we stop and say so.
#   * If buttons freeze: eject in Windows first, then hold power 10s.
#     On reboot the card mounts normally again.
#
#  Made for R36S / dArkOSRE (kernel 4.4.189). v2: dArkOSRE does not ship
#  g_mass_storage, so the driver modules are bundled in the
#  usb-phone-drive-modules folder next to this script and installed
#  (with backup) the first time Start is used. Untested on real
#  hardware: run "1 Check compatibility" first, send a photo.
# =============================================================================

cd /tmp || exit 1
CURR_TTY="/dev/tty1"
sudo chmod 666 "$CURR_TTY" 2>/dev/null
reset
printf "\e[?25l" > "$CURR_TTY"
export TERM=linux
export XDG_RUNTIME_DIR="/run/user/$UID/"

if [[ ! -e "/dev/input/by-path/platform-odroidgo2-joypad-event-joystick" ]]; then
  sudo setfont /usr/share/consolefonts/Lat7-TerminusBold22x11.psf.gz 2>/dev/null
else
  sudo setfont /usr/share/consolefonts/Lat7-Terminus16.psf.gz 2>/dev/null
fi

BACKTITLE="USB Phone Drive - R36S"
STATE="/home/ark/.usb-phone-drive.state"
[ -d /home/ark ] || STATE="/tmp/.usb-phone-drive.state"
LOG_TMP="/tmp/usb-drive-check.log"
width=52

ExitMenu() {
  printf "\033c" > "$CURR_TTY"
  pgrep -f gptokeyb | sudo xargs kill -9 2>/dev/null
  if [[ ! -e "/dev/input/by-path/platform-odroidgo2-joypad-event-joystick" ]]; then
    sudo setfont /usr/share/consolefonts/Lat7-Terminus20x10.psf.gz 2>/dev/null
  fi
  exit 0
}

Busy() {
  dialog --backtitle "$BACKTITLE" --infobox "$1" 6 $width > "$CURR_TTY"
}

# Message box with a timeout, so a frozen button mapper can never trap
# the user on one screen forever. A = OK (gptokeyb maps it to Enter).
Msg() {
  dialog --backtitle "$BACKTITLE" --timeout 90 --msgbox "$1" "${2:-12}" $width > "$CURR_TTY"
}

# --- partition detection -----------------------------------------------------
# Prints: device|mountpoint|fstype|options|label   for $1 (/roms or /roms2)
# Returns 1 if not mounted. Never guesses a device name.
MountInfo() {
  local mnt="$1" line dev type opts label
  line=$(awk -v m="$mnt" '$2==m {print $1"|"$3"|"$4; exit}' /proc/mounts)
  [ -n "$line" ] || return 1
  dev=$(echo "$line" | cut -d'|' -f1)
  type=$(echo "$line" | cut -d'|' -f2)
  opts=$(echo "$line" | cut -d'|' -f3)
  label=$(sudo blkid -o value -s LABEL "$dev" 2>/dev/null)
  echo "$dev|$mnt|$type|$opts|$label"
}

RootDev() { awk '$2=="/" {print $1; exit}' /proc/mounts; }
BootDev() { awk '$2=="/boot" {print $1; exit}' /proc/mounts; }

# Is this partition safe to expose? Echoes reason, returns 0/1.
PartitionSafe() {
  local dev="$1" mnt="$2" type="$3" label="$4" upper
  upper=$(echo "$label" | tr '[:lower:]' '[:upper:]')
  case "$mnt" in /roms|/roms2) ;; *) echo "mountpoint $mnt is not a games mount"; return 1 ;; esac
  [ "$dev" = "$(RootDev)" ] && { echo "$dev is the ROOT partition"; return 1; }
  [ "$dev" = "$(BootDev)" ] && { echo "$dev is the BOOT partition"; return 1; }
  case "$upper" in
    BOOT|ROOTFS|ROOT|SYSTEM|RECOVERY)
      echo "label '$label' looks like a system partition"; return 1 ;;
  esac
  [ -b "$dev" ] || { echo "$dev is not a block device"; return 1; }
  case "$upper" in
    EASYROMS|EEROMS|ROMS|GAMES|EASYROMS2)
      return 0 ;;
  esac
  # Unknown/empty label: only accept a FAT-family games mount on mmcblk,
  # never partition 1 or 2 of the system card (boot/root live there).
  case "$type" in
    exfat|vfat|fat)
      case "$dev" in
        /dev/mmcblk0p1|/dev/mmcblk0p2)
          echo "$dev is partition 1/2 of the system card"; return 1 ;;
        /dev/mmcblk*) return 0 ;;
        *) echo "$dev is not an SD-card partition"; return 1 ;;
      esac ;;
    *) echo "filesystem '$type' is not exFAT/FAT games storage"; return 1 ;;
  esac
}

# Is this the real BOOT partition, safe to expose READ-ONLY?
# Echoes reason, returns 0/1. Never guesses: device must be exactly the
# one mounted at /boot, on an SD card, FAT-family, label BOOT or empty,
# and never the root device.
BootSafe() {
  local dev="$1" type="$2" label="$3" upper
  upper=$(echo "$label" | tr '[:lower:]' '[:upper:]')
  [ -n "$dev" ] || { echo "no device mounted at /boot"; return 1; }
  [ "$dev" = "$(BootDev)" ] || { echo "$dev is not the /boot device"; return 1; }
  [ "$dev" = "$(RootDev)" ] && { echo "$dev is the ROOT partition"; return 1; }
  [ -b "$dev" ] || { echo "$dev is not a block device"; return 1; }
  case "$dev" in
    /dev/mmcblk*) ;;
    *) echo "$dev is not an SD-card partition"; return 1 ;;
  esac
  case "$type" in
    vfat|fat|msdos) ;;
    *) echo "filesystem '$type' is not FAT boot storage"; return 1 ;;
  esac
  case "$upper" in
    BOOT|"") return 0 ;;
    *) echo "label '$label' is not BOOT"; return 1 ;;
  esac
}

# Append a timestamped line to the log, and mirror it onto the games
# partition when that is mounted (so it can be read from the PC).
Log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_TMP" 2>/dev/null
  if awk '$2=="/roms" {found=1} END {exit !found}' /proc/mounts; then
    cp "$LOG_TMP" /roms/usb-drive-check.log 2>/dev/null
  fi
}

UdcState() {
  local u
  for u in /sys/class/udc/*; do
    [ -e "$u/state" ] && cat "$u/state" 2>/dev/null && return 0
  done
  echo "none"
}

GadgetLoaded() { lsmod 2>/dev/null | grep -qw "$1"; }

# Bundled driver modules live next to this script (in roms/tools).
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
[ -n "$SCRIPT_DIR" ] || SCRIPT_DIR="/roms/tools"
MOD_SRC="$SCRIPT_DIR/usb-phone-drive-modules"
[ -d "$MOD_SRC" ] || MOD_SRC="/roms/tools/usb-phone-drive-modules"

BundledModules() {
  [ -f "$MOD_SRC/g_mass_storage.ko" ] && \
  [ -f "$MOD_SRC/usb_f_mass_storage.ko" ] && \
  [ -f "$MOD_SRC/libcomposite.ko" ]
}

# Install bundled modules if the kernel does not have g_mass_storage.
# Backs up any files it replaces. Returns 0 if modinfo then finds it.
InstallModules() {
  modinfo g_mass_storage >/dev/null 2>&1 && return 0
  BundledModules || return 1
  local krel dest backup f sub
  krel=$(uname -r)
  dest="/lib/modules/$krel/kernel/drivers/usb/gadget"
  backup="/root/usb-phone-drive-backup-$(date +%Y%m%d-%H%M%S)"
  Busy "Installing USB drive driver...\n(one time only)"
  sudo mkdir -p "$dest/function" "$dest/legacy" "$backup" 2>/dev/null
  for pair in "libcomposite.ko:" "usb_f_mass_storage.ko:function" "g_mass_storage.ko:legacy"; do
    f=${pair%%:*}; sub=${pair##*:}
    if [ -f "$dest/$sub/$f" ]; then
      sudo cp -a "$dest/$sub/$f" "$backup/$f" 2>/dev/null
    fi
    sudo cp "$MOD_SRC/$f" "$dest/$sub/$f" 2>>"$LOG_TMP" || return 1
  done
  if command -v depmod >/dev/null 2>&1; then
    sudo depmod -a "$krel" 2>>"$LOG_TMP"
  fi
  modinfo g_mass_storage >/dev/null 2>&1
}

# --- 1. compatibility check (read-only, apart from the log) ------------------
CompatCheck() {
  Busy "Checking compatibility...\nNothing will be changed."
  local fatal=0 warn=0 body="/tmp/usb-drive-check.body"
  : > "$body"

  echo "1. USB DRIVE DRIVER" >> "$body"
  if GadgetLoaded g_mass_storage; then
    echo "   [OK] g_mass_storage (loaded now)" >> "$body"
  elif modinfo g_mass_storage >/dev/null 2>&1; then
    echo "   [OK] g_mass_storage available" >> "$body"
    echo "        $(modinfo -F vermagic g_mass_storage 2>/dev/null)" >> "$body"
    echo "        kernel $(uname -r)" >> "$body"
  elif BundledModules; then
    echo "   [OK] driver included in package," >> "$body"
    echo "        will install on Start:" >> "$body"
    for f in libcomposite usb_f_mass_storage g_mass_storage; do
      echo "        $f.ko" >> "$body"
      echo "          $(modinfo -F vermagic "$MOD_SRC/$f.ko" 2>/dev/null)" >> "$body"
    done
    echo "        kernel $(uname -r)" >> "$body"
  else
    echo "   [--] g_mass_storage NOT found" >> "$body"
    echo "   [--] bundled modules missing:" >> "$body"
    echo "        $MOD_SRC" >> "$body"
    echo "   >> FATAL: no USB drive driver." >> "$body"
    echo "      Copy the whole zip contents" >> "$body"
    echo "      to tools, not just the .sh." >> "$body"
    fatal=1
  fi
  if GadgetLoaded g_ether; then
    echo "   [!!] USB Network Mode is ON" >> "$body"
    echo "        Stop it first (its option 5)." >> "$body"
    warn=1
  fi
  echo "" >> "$body"

  echo "2. USB DEVICE CONTROLLER" >> "$body"
  local udcs
  udcs=$(ls /sys/class/udc/ 2>/dev/null)
  if [ -n "$udcs" ]; then
    for u in $udcs; do
      echo "   [OK] $u" >> "$body"
      echo "        state: $(cat "/sys/class/udc/$u/state" 2>/dev/null)" >> "$body"
    done
  else
    echo "   [--] no UDC present" >> "$body"
    echo "   >> FATAL: OTG port cannot be a" >> "$body"
    echo "      USB device on this board." >> "$body"
    fatal=1
  fi
  echo "" >> "$body"

  echo "3. DEVICE TREE dr_mode" >> "$body"
  local found=0 any_gadget=0 seen=""
  for f in /sys/firmware/devicetree/base/*usb*/dr_mode /proc/device-tree/*usb*/dr_mode; do
    [ -e "$f" ] || continue
    local m node
    m=$(tr -d '\0' < "$f")
    node=$(basename "$(dirname "$f")")
    case " $seen " in *" $node "*) continue ;; esac
    seen="$seen $node"
    found=1
    case "$m" in
      otg|peripheral) echo "   [OK] $node = $m" >> "$body"; any_gadget=1 ;;
      host)           echo "   [!!] $node = host" >> "$body" ;;
      *)              echo "   [??] $node = $m" >> "$body" ;;
    esac
  done
  if [ "$found" = 0 ]; then
    echo "   [??] not exposed by this kernel" >> "$body"
    warn=1
  elif [ "$any_gadget" = 0 ]; then
    echo "   >> FATAL: port is host-only." >> "$body"
    echo "      We do NOT patch the DTB." >> "$body"
    echo "      Send a photo of this screen." >> "$body"
    fatal=1
  fi
  echo "" >> "$body"

  echo "4. GAMES PARTITION" >> "$body"
  local mnt info dev type opts label reason any_games=0
  for mnt in /roms /roms2; do
    info=$(MountInfo "$mnt")
    if [ -z "$info" ]; then
      echo "   [--] $mnt not mounted" >> "$body"
      continue
    fi
    dev=$(echo "$info" | cut -d'|' -f1)
    type=$(echo "$info" | cut -d'|' -f3)
    label=$(echo "$info" | cut -d'|' -f5)
    echo "   $mnt -> $dev" >> "$body"
    echo "        label: ${label:-none}  type: $type" >> "$body"
    if reason=$(PartitionSafe "$dev" "$mnt" "$type" "$label"); then
      echo "   [OK] safe to show to the PC" >> "$body"
      any_games=1
    else
      echo "   [--] NOT safe: $reason" >> "$body"
    fi
  done
  if [ "$any_games" = 0 ]; then
    echo "   >> FATAL: no safe games" >> "$body"
    echo "      partition found." >> "$body"
    fatal=1
  fi
  echo "" >> "$body"

  echo "5. BOOT PARTITION (read-only mode)" >> "$body"
  info=$(MountInfo /boot)
  if [ -z "$info" ]; then
    echo "   [--] /boot not mounted" >> "$body"
    echo "        BOOT mode unavailable." >> "$body"
    warn=1
  else
    dev=$(echo "$info" | cut -d'|' -f1)
    type=$(echo "$info" | cut -d'|' -f3)
    opts=$(echo "$info" | cut -d'|' -f4)
    label=$(echo "$info" | cut -d'|' -f5)
    echo "   /boot -> $dev" >> "$body"
    echo "        label: ${label:-none}  type: $type" >> "$body"
    case ",$opts," in
      *,ro,*) echo "        mounted read-only" >> "$body" ;;
      *,rw,*) echo "        mounted read-write (will be" >> "$body"
              echo "        remounted read-only on Start)" >> "$body" ;;
      *)      echo "        mount options: $opts" >> "$body" ;;
    esac
    if reason=$(BootSafe "$dev" "$type" "$label"); then
      echo "   [OK] safe to show READ-ONLY" >> "$body"
    else
      echo "   [--] NOT safe: $reason" >> "$body"
      echo "        BOOT mode unavailable." >> "$body"
      warn=1
    fi
  fi
  echo "" >> "$body"

  echo "6. TOOLS" >> "$body"
  for c in dialog blkid mount umount modprobe rmmod; do
    if command -v "$c" >/dev/null 2>&1; then
      echo "   [OK] $c" >> "$body"
    else
      echo "   [--] $c MISSING" >> "$body"; fatal=1
    fi
  done
  if command -v fuser >/dev/null 2>&1; then
    echo "   [OK] fuser" >> "$body"
  else
    echo "   [~~] fuser missing (busy check" >> "$body"
    echo "        will rely on umount failing)" >> "$body"
    warn=1
  fi
  if [ -x /opt/inttools/gptokeyb ]; then
    echo "   [OK] gptokeyb (buttons)" >> "$body"
  else
    echo "   [!!] gptokeyb missing - buttons" >> "$body"
    echo "        may not work in menus" >> "$body"
    warn=1
  fi
  echo "" >> "$body"
  echo "kernel: $(uname -a)" >> "$body"
  echo "model:  $(tr -d '\0' < /sys/firmware/devicetree/base/model 2>/dev/null)" >> "$body"

  local MODEL
  MODEL=$(tr -d '\0' < /sys/firmware/devicetree/base/model 2>/dev/null)
  local SUM_UDC SUM_DR
  SUM_UDC=$(ls /sys/class/udc/ 2>/dev/null | head -1)
  SUM_DR=$(grep -hE "= (otg|peripheral|host)|host-only|not exposed" "$body" 2>/dev/null | sed 's/^ *//' | head -2 | tr '\n' ' ')
  {
    if [ "$fatal" = 1 ]; then
      echo "  VERDICT: NOT SUPPORTED"
      echo ""
      echo "  Do NOT use Start. Send a photo"
      echo "  of this screen to Chrome Bot."
    elif [ "$warn" = 1 ]; then
      echo "  VERDICT: SHOULD WORK, BUT..."
      echo ""
      echo "  Read the [!!] lines below."
      echo "  Photo to Chrome Bot first."
    else
      echo "  VERDICT: SUPPORTED"
      echo ""
      echo "  Use option 2 to start the"
      echo "  phone drive."
    fi
    echo "  ------------------------------"
    echo "  ${MODEL:-unknown}"
    echo "  kernel $(uname -r)"
    echo "  UDC: ${SUM_UDC:-NONE}"
    echo "  dr_mode: ${SUM_DR:-see below}"
    echo "  ------------------------------"
    echo ""
    cat "$body"
  } > "$LOG_TMP"
  rm -f "$body"

  # Save the log where Chrome can reach it from the PC (games partition).
  if awk '$2=="/roms" {found=1} END {exit !found}' /proc/mounts; then
    cp "$LOG_TMP" /roms/usb-drive-check.log 2>/dev/null
  fi

  dialog --backtitle "$BACKTITLE" --title " Compatibility " \
         --timeout 180 --textbox "$LOG_TMP" 20 $width > "$CURR_TTY"
  return $fatal
}

# --- stop / repair -------------------------------------------------------------
# Removes the gadget and remounts the games partition. Safe to run anytime.
StopDrive() {
  local quiet="$1" dev="" mnt="" type="" opts="" mode=""
  if [ -f "$STATE" ]; then
    # shellcheck disable=SC1090
    . "$STATE"
    dev="$S_DEV"; mnt="$S_MNT"; type="$S_TYPE"; opts="$S_OPTS"
    mode="${S_MODE:-games}"
  fi

  if GadgetLoaded g_mass_storage; then
    Busy "Stopping USB drive...\nDo not unplug yet."
    sync
    if ! sudo rmmod g_mass_storage 2>/dev/null; then
      sleep 2
      sudo rmmod g_mass_storage 2>/dev/null
    fi
    if GadgetLoaded g_mass_storage; then
      [ "$quiet" != "quiet" ] && Msg "Could not stop the USB drive.\n\nEject it in Windows first,\nthen choose Stop again.\n\nIf still stuck: hold power\n10 seconds, then turn on again." 13
      return 1
    fi
  fi

  # BOOT mode: /boot was never unmounted, only remounted read-only.
  # Leave it read-only (safe; a reboot restores the normal mount).
  if [ "$mode" = "boot" ]; then
    Log "BOOT drive stopped ($dev). /boot left read-only until reboot."
    if ! awk '$2=="/boot" {found=1} END {exit !found}' /proc/mounts; then
      sudo mount /boot 2>/dev/null || sudo mount -o ro "$dev" /boot 2>/dev/null
    fi
    rm -f "$STATE"
    sync
    if [ "$quiet" != "quiet" ]; then
      Msg "BOOT drive stopped.\n\nYou can unplug the cable.\n\n/boot stays read-only until\nyou reboot - that is normal\nand safe." 13
    fi
    return 0
  fi

  # Remount the games partition if we unmounted it earlier.
  if [ -n "$dev" ] && [ -n "$mnt" ]; then
    if ! awk -v m="$mnt" '$2==m {found=1} END {exit !found}' /proc/mounts; then
      Busy "Putting your games back..."
      sudo mkdir -p "$mnt" 2>/dev/null
      # fstab first (firmware's own options), then explicit type/options.
      sudo mount "$mnt" 2>/dev/null || \
        sudo mount -t "$type" -o "$opts" "$dev" "$mnt" 2>/dev/null || \
        sudo mount "$dev" "$mnt" 2>/dev/null
      sleep 1
      if ! awk -v m="$mnt" '$2==m {found=1} END {exit !found}' /proc/mounts; then
        [ "$quiet" != "quiet" ] && Msg "Games partition did not\ncome back at $mnt.\n\nJust reboot the R36S -\nit mounts normally on boot.\nYour games are not deleted." 13
        return 1
      fi
    fi
    rm -f "$STATE"
  fi

  sync
  if [ "$quiet" != "quiet" ]; then
    Msg "Stopped. Games are back.\n\nYou can unplug the cable.\n\nIf new games do not show,\nrestart EmulationStation\nor reboot the R36S." 13
  fi
  return 0
}

# --- start ---------------------------------------------------------------------
StartDrive() {
  local mnt="$1" mode="${2:-games}" info dev type opts label reason
  local ro=0 was_rw=0
  [ "$mode" = "boot" ] && ro=1

  if GadgetLoaded g_mass_storage; then
    Msg "Phone drive is already ON.\n\nChoose Stop first if you\nwant to restart it." 10
    return
  fi
  if GadgetLoaded g_ether; then
    Msg "USB Network Mode is ON.\n\nStop it first (its option 5),\nthen start the phone drive.\nBoth use the OTG port." 12
    return
  fi
  if [ -z "$(ls /sys/class/udc/ 2>/dev/null)" ]; then
    Msg "NOT SUPPORTED\n\nNo USB device controller.\nThis port cannot be a drive.\n\nSend a photo to Chrome Bot.\nDo not change any DTB." 13
    return
  fi
  if ! InstallModules; then
    Msg "Driver install failed.\n\nBundled modules must be in\ntools/usb-phone-drive-modules\nnext to this script.\n\nSend a photo + the log\nusb-drive-check.log to\nChrome Bot." 14
    return
  fi

  info=$(MountInfo "$mnt")
  if [ -z "$info" ]; then
    if [ "$mode" = "boot" ]; then
      Msg "/boot is not mounted.\n\nBOOT files mode is not\navailable on this firmware.\n\nNothing was changed.\nSend a photo to Chrome Bot." 13
    elif [ "$mnt" = /roms2 ]; then
      Msg "TF2 card not found.\n\nSet it up first: format the\nsecond card exFAT (label ROMS),\npower off, insert it in TF2,\nthen Start > Options >\nAdvanced > Switch to SD2\nfor Roms. Then try again." 15
    else
      Msg "$mnt is not mounted.\n\nGames partition missing.\n\nRun option 1 and send\na photo to Chrome Bot." 12
    fi
    return
  fi
  dev=$(echo "$info" | cut -d'|' -f1)
  type=$(echo "$info" | cut -d'|' -f3)
  opts=$(echo "$info" | cut -d'|' -f4)
  label=$(echo "$info" | cut -d'|' -f5)
  if [ "$mode" = "boot" ]; then
    if ! reason=$(BootSafe "$dev" "$type" "$label"); then
      Log "BOOT mode refused: $mnt is $dev - $reason"
      Msg "STOP - not safe.\n\n/boot is $dev\n$reason\n\nNothing was changed.\nSend a photo to Chrome Bot." 13
      return
    fi
  elif ! reason=$(PartitionSafe "$dev" "$mnt" "$type" "$label"); then
    Msg "STOP - not safe.\n\n$mnt is $dev\n$reason\n\nNothing was changed.\nSend a photo to Chrome Bot." 13
    return
  fi

  # Confirm. Default is No; timeout also means No. Safe either way.
  if [ "$mode" = "boot" ]; then
    dialog --backtitle "$BACKTITLE" --timeout 60 --defaultno \
      --yesno "BOOT files. Read-only so\nyou cannot break startup.\nCopy files out, do not\nexpect to edit.\n\n/boot  ($dev)\nlabel: ${label:-none}\n\nShow BOOT to your PC?" \
      15 $width > "$CURR_TTY"
  else
    dialog --backtitle "$BACKTITLE" --timeout 60 --defaultno \
      --yesno "Show this to your PC as a drive?\n\n$mnt  ($dev)\nlabel: ${label:-none}\n\nGames menu will pause until\nyou stop. Always EJECT in\nWindows before stopping." \
      14 $width > "$CURR_TTY"
  fi
  [ $? -eq 0 ] || return

  Busy "Getting ready...\nSaving everything first."
  if [ "$mode" != "boot" ]; then
    # Stop services that write to the games partition.
    sudo systemctl stop smbd nmbd 2>/dev/null
    sudo pkill -x filebrowser 2>/dev/null
  fi
  sync
  sleep 1

  if [ "$mode" = "boot" ]; then
    # Never unmount /boot while running. Instead: sync (done above),
    # remount read-only if needed, then expose with ro=1 so the PC
    # cannot write either. If remounting ro fails, abort untouched.
    case ",$opts," in
      *,rw,*) was_rw=1 ;;
    esac
    Log "BOOT mode start: $dev label=${label:-none} type=$type opts=$opts was_rw=$was_rw"
    if [ "$was_rw" = 1 ]; then
      if ! sudo mount -o remount,ro /boot 2>>"$LOG_TMP"; then
        Log "BOOT mode aborted: remount,ro /boot failed."
        Msg "Could not make /boot\nread-only, so I stopped.\n\nNothing was exposed.\nSend the log to Chrome Bot." 13
        return
      fi
      sync
    fi
    # Verify /boot really is read-only now before exposing it.
    local now_opts
    now_opts=$(awk '$2=="/boot" {print $4; exit}' /proc/mounts)
    case ",$now_opts," in
      *,ro,*) Log "BOOT /boot confirmed read-only ($now_opts)." ;;
      *)
        Log "BOOT mode aborted: /boot not read-only ($now_opts)."
        Msg "/boot is not read-only,\nso I stopped.\n\nNothing was exposed.\nSend the log to Chrome Bot." 13
        return
        ;;
    esac
  fi

  # Busy check: who is using the partition? (Ignore ourselves.)
  # Games only: /boot stays mounted read-only, so users are expected.
  if [ "$mode" != "boot" ] && command -v fuser >/dev/null 2>&1; then
    local users
    users=$(sudo fuser -m "$mnt" 2>/dev/null | tr -s ' ' '\n' | grep -v "^$$\$" | grep -E '^[0-9]+$' | sort -u)
    if [ -n "$users" ]; then
      local names=""
      for p in $users; do
        names="$names $(cat "/proc/$p/comm" 2>/dev/null)"
      done
      # EmulationStation holding gamelists open is the usual case; the
      # clean umount below is the real test, so only warn in the log.
      echo "fuser $mnt:$users ($names)" >> "$LOG_TMP"
    fi
  fi

  # Record state on the ROOT filesystem (games partition is about to vanish).
  {
    echo "S_DEV=\"$dev\""
    echo "S_MNT=\"$mnt\""
    echo "S_TYPE=\"$type\""
    echo "S_OPTS=\"$opts\""
    echo "S_MODE=\"$mode\""
    echo "S_WAS_RW=\"$was_rw\""
  } > "$STATE"

  if [ "$mode" != "boot" ]; then
    # Clean unmount. NEVER lazy/force: if busy, abort and change nothing.
    if ! sudo umount "$mnt" 2>/tmp/usb-drive-umount.err; then
      local err
      err=$(cat /tmp/usb-drive-umount.err 2>/dev/null)
      rm -f "$STATE"
      Msg "Could not unmount $mnt.\nSomething is using it.\n\n${err:0:120}\n\nClose any game/file manager,\nthen try again. Nothing\nwas changed." 15
      return
    fi
    sync
  fi

  Busy "Starting phone drive..."
  local merr
  merr=$(sudo modprobe g_mass_storage file="$dev" removable=1 ro=$ro stall=0 2>&1)
  if ! GadgetLoaded g_mass_storage && BundledModules; then
    # Fallback if depmod/module index is broken: load in dependency order.
    sudo insmod "$MOD_SRC/libcomposite.ko" 2>>"$LOG_TMP"
    sudo insmod "$MOD_SRC/usb_f_mass_storage.ko" 2>>"$LOG_TMP"
    merr="$merr $(sudo insmod "$MOD_SRC/g_mass_storage.ko" file="$dev" removable=1 ro=$ro stall=0 2>&1)"
  fi
  sleep 2
  if ! GadgetLoaded g_mass_storage; then
    # Put everything back exactly as it was. For BOOT that means:
    # /boot stays mounted read-only, nothing was exposed.
    if [ "$mode" = "boot" ]; then
      Log "BOOT drive failed to start: $merr"
      rm -f "$STATE"
      Msg "USB drive driver failed\nto start.\n\n${merr:0:140}\n\nBOOT was not exposed.\n/boot stays read-only\nuntil reboot (safe)." 15
    else
      sudo mount "$mnt" 2>/dev/null || sudo mount -t "$type" -o "$opts" "$dev" "$mnt" 2>/dev/null
      rm -f "$STATE"
      Msg "USB drive driver failed\nto start.\n\n${merr:0:140}\n\nGames are back at $mnt.\nSend a photo to Chrome Bot." 15
    fi
    return
  fi
  [ "$mode" = "boot" ] && Log "BOOT drive ON (read-only, ro=1): $dev"

  # Connected screen. Safety does NOT depend on one button press:
  #  - if the cable is unplugged after connecting, we auto-stop;
  #  - if nobody connects in 5 minutes, we auto-stop;
  #  - pressing A asks "did you eject?" with default No.
  local waited=0 connected=0 gone=0 state key
  while true; do
    state=$(UdcState)
    case "$state" in
      configured|addressed) connected=1; gone=0 ;;
      "not attached"|none)
        if [ "$connected" = 1 ]; then
          gone=$((gone + 2))
          if [ "$gone" -ge 10 ]; then
            Busy "Cable unplugged.\nStopping drive..."
            StopDrive quiet
            if [ "$mode" = "boot" ]; then
              Msg "Cable was unplugged, so\nI stopped the BOOT drive.\n\nBOOT was read-only, so\nnothing could be damaged." 13
            else
              Msg "Cable was unplugged, so\nI stopped the phone drive\nand put your games back.\n\nNext time eject in Windows\nfirst - it is safer." 14
            fi
            return
          fi
        fi
        ;;
    esac

    if [ "$connected" = 0 ]; then
      waited=$((waited + 2))
      if [ "$waited" -ge 300 ]; then
        Busy "Nobody connected.\nStopping drive..."
        StopDrive quiet
        if [ "$mode" = "boot" ]; then
          Msg "No PC connected in\n5 minutes, so I stopped\nthe BOOT drive.\n\nCheck: DATA cable, OTG\nport (not DC), try again." 14
        else
          Msg "No PC connected in\n5 minutes, so I stopped\nand put your games back.\n\nCheck: DATA cable, OTG\nport (not DC), try again." 14
        fi
        return
      fi
    fi

    if [ "$mode" = "boot" ]; then
      dialog --backtitle "$BACKTITLE" --infobox \
"BOOT DRIVE IS ON (READ-ONLY)

Plug DATA cable:
PC  ->  R36S OTG port (not DC)

BOOT drive appears in Windows
Explorer. Copy files OUT.
You cannot edit or delete -
that is on purpose.

WHEN DONE:
1. EJECT the drive in Windows
2. Wait for Windows to say safe
3. Press A here to stop

State: $state" 19 $width > "$CURR_TTY"
    else
      dialog --backtitle "$BACKTITLE" --infobox \
"PHONE DRIVE IS ON

Plug DATA cable:
PC  ->  R36S OTG port (not DC)

Drive appears in Windows
Explorer. Copy games in.

WHEN DONE:
1. EJECT the drive in Windows
2. Wait for Windows to say safe
3. Press A here to stop

State: $state" 18 $width > "$CURR_TTY"
    fi

    # Wait up to 2s for a button (A = Enter via gptokeyb; Enter reads as
    # an empty key, so the read exit status is the signal, not $key).
    key=""
    if IFS= read -r -t 2 -n 1 key < "$CURR_TTY" 2>/dev/null; then
      dialog --backtitle "$BACKTITLE" --timeout 30 --defaultno \
        --yesno "Did you EJECT the drive\nin Windows first?\n\nYes = stop the drive.\nNo = keep drive on." \
        12 $width > "$CURR_TTY"
      if [ $? -eq 0 ]; then
        StopDrive
        return
      fi
    fi
  done
}

MainMenu() {
  while true; do
    local status="Phone drive: OFF"
    GadgetLoaded g_mass_storage && status="Phone drive: ON (Stop first!)"
    local choice
    choice=$(dialog --backtitle "$BACKTITLE" \
      --title " USB Phone Drive " --no-collapse --clear \
      --timeout 300 \
      --ok-label "OK" --cancel-label "EXIT" \
      --menu "$status\n\nA = choose, D-pad = move" 17 $width 9 \
      1 "Check compatibility (first!)" \
      2 "Start phone drive (TF1 card)" \
      3 "Start phone drive (TF2 card)" \
      4 "Start phone drive (BOOT files, read-only)" \
      5 "Stop / put games back" \
      6 "Exit" \
      2>&1 > "$CURR_TTY") || ExitMenu
    case "$choice" in
      1) CompatCheck ;;
      2) StartDrive /roms ;;
      3) StartDrive /roms2 ;;
      4) StartDrive /boot boot ;;
      5) StopDrive ;;
      6) ExitMenu ;;
      *) ExitMenu ;;
    esac
  done
}

# --- input: buttons -> keyboard (the step the AIC8800 installer missed) -------
sudo chmod 666 /dev/uinput 2>/dev/null
export SDL_GAMECONTROLLERCONFIG_FILE="/opt/inttools/gamecontrollerdb.txt"
pgrep -f gptokeyb | sudo xargs kill -9 2>/dev/null
if [ -x /opt/inttools/gptokeyb ]; then
  /opt/inttools/gptokeyb -1 "USB Phone Drive.sh" -c "/opt/inttools/keys.gptk" > /dev/null 2>&1 &
fi
printf "\033c" > "$CURR_TTY"
dialog --clear 2>/dev/null
# On exit only kill the button mapper. Never auto-remove the gadget here:
# the PC might be writing. StopDrive / reboot are the safe exits.
trap 'pgrep -f gptokeyb | sudo xargs kill -9 2>/dev/null' EXIT

MainMenu
