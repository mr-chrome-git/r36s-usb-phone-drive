# Kernel modules: source and build

The three files in `usb-phone-drive-modules/` are **unmodified Linux
kernel code**, licensed under **GPL-2.0** (the license of the Linux
kernel). They are not covered by this repo's MIT license.

| File | What it is |
| --- | --- |
| `libcomposite.ko` | USB gadget composite framework |
| `usb_f_mass_storage.ko` | USB mass-storage gadget function |
| `g_mass_storage.ko` | Legacy mass-storage gadget driver |

dArkOSRE (03082026) does not ship `g_mass_storage`, which is why these
are bundled. `libcomposite` is a module (not built-in) in that kernel
config, so all three are included, in dependency order:
`libcomposite` → `usb_f_mass_storage` → `g_mass_storage`.

## Exact source

- Repository: **christianhaitian/linux** (GitHub)
- Branch: **`odroidgoA-4.4.y`**
- Kernel version: **4.4.189**
- Defconfig: **`odroidgoa_tweaked_defconfig`**
- Config change on top of the defconfig: **`CONFIG_USB_MASS_STORAGE=m`**
  (this selects `CONFIG_USB_F_MASS_STORAGE`; `CONFIG_USB_GADGET=y` and
  `CONFIG_USB_LIBCOMPOSITE=m` are already in the defconfig)
- Toolchain: **Arm GNU Toolchain 8.3-2019.03, `aarch64-linux-gnu`**
- Resulting vermagic (all three modules):
  `4.4.189 SMP mod_unload aarch64`

No source files were modified. The only change from the defconfig is
the config option above.

## Rebuild commands

```sh
git clone -b odroidgoA-4.4.y https://github.com/christianhaitian/linux.git
cd linux

export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-

make odroidgoa_tweaked_defconfig
# enable the mass-storage gadget as a module
scripts/config --module CONFIG_USB_MASS_STORAGE
make olddefconfig

make modules_prepare
make M=drivers/usb/gadget modules
```

The built files are then at:

- `drivers/usb/gadget/libcomposite.ko`
- `drivers/usb/gadget/function/usb_f_mass_storage.ko`
- `drivers/usb/gadget/legacy/g_mass_storage.ko`

Verify before use:

```sh
modinfo -F vermagic drivers/usb/gadget/legacy/g_mass_storage.ko
# must print: 4.4.189 SMP mod_unload aarch64
```

For a different kernel or firmware, build against that kernel's exact
source and config instead, and replace the three `.ko` files in
`usb-phone-drive-modules/` with your build. Modules whose vermagic
does not match the running kernel will refuse to load.
