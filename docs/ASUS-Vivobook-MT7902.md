# ASUS Vivobook + MediaTek MT7902 on Linux

Notes from one real machine. The driver in this repository is the upstream
[morrownr/mt76](https://github.com/morrownr/mt76) code, unchanged. This page is
the reason the fork exists: the install steps are clear, but the MT7902 case on
a Vivobook was hard to find.

| Item | Value |
| --- | --- |
| Laptop | ASUS Vivobook Go E1404GAB (`board: E1404GAB`) |
| WiFi card | MediaTek MT7902, PCI ID `14c3:7902`, subsystem `1a3b:5520` (AzureWave AW-XB552NF) |
| Distro | Linux Mint 22.3 |
| Kernel that works | `7.0.0-34-generic` |
| Module in use | `mt7921e_git` (DKMS `mt76/1.0`) |
| Secure Boot | off |

## The problem

`lspci` sees the card, but there is no WiFi interface. Two causes:

1. **No driver.** The in-kernel `mt7921e` does not bind to `14c3:7902`. Upstream
   `mt76` support for MT7902 landed in kernel **7.1**.
2. **Firmware too old.** The `linux-firmware` package in Mint 22.x (20240318)
   has no `WIFI_MT7902_*` files. Without them the driver loads but the card
   never comes up.

The install script of this repository copies the MT7902 firmware from
`firmware/`, so an old `linux-firmware` package is not a blocker here.

## Check your card first

**A Vivobook is not the same as another Vivobook.** The WiFi card changes by
model, SKU and region. Two laptops with the same name can have different cards.

```shell
lspci -nn | grep -i network
```

| Card | PCI ID | Status |
| --- | --- | --- |
| MediaTek MT7902 | `14c3:7902` | needs this driver |
| MediaTek MT7921 | `14c3:7961` | works, kernel 5.16+ |
| MediaTek MT7922 | `14c3:0616`, `14c3:7922` | works, kernel 5.16+ |
| MediaTek MT7925 | `14c3:7925` | works, kernel 6.7+ |
| Intel AX201 / AX211 | `8086:...` | works with `iwlwifi` |
| Realtek RTL8821CE | `10ec:c821` | `rtw88`, sometimes weak |
| Realtek RTL8852BE | `10ec:b852` | works, kernel 6.2+ |

If your card is Intel or Realtek, this driver is not for you.

## Install

```shell
git clone https://github.com/schzophree/vivobook-network-fix.git
cd vivobook-network-fix
./setup.sh --dry-run    # optional: detect the card, change nothing
sudo ./setup.sh
```

`setup.sh` reads the PCI ID, prints the chip, asks once, installs the missing
build tools, runs `install-driver.sh`, then runs `check-driver.sh`.
On this laptop it prints:

```
======================================================
 MediaTek mt76 WiFi Driver Setup
 ASUS Vivobook / MT7902
 Check the card, install the driver, verify the result
======================================================

[OK]   WiFi card found: MT7902 (14c3:7902)
```

![setup.sh detects the card](setup-detect.webp)

Then reboot:

```shell
sudo reboot
```

### Without the wrapper

The wrapper only saves typing. The same steps by hand:

```shell
sudo apt install dkms build-essential bc git iw
git clone https://github.com/schzophree/vivobook-network-fix.git
cd vivobook-network-fix
sudo ./install-driver.sh
```

Then open the network menu and connect.

## Check the result

```shell
./check-driver.sh
```

Expected: the card is listed, `mt7921e_git` is in use, an interface exists and
reports three bands.

## Proof from the test machine

`ip a` after the fix:

```
wlp1s0: flags=4163<UP,BROADCAST,RUNNING,MULTICAST>  mtu 1500
        inet 10.10.10.247  netmask 255.255.255.0  broadcast 10.10.10.255
        ether 94:bb:43:xx:xx:xx  txqueuelen 1000  (Ethernet)
        RX packets 93291  bytes 89933479 (89.9 MB)
        RX errors 0  dropped 1032  overruns 0  frame 0
        TX packets 47480  bytes 15748267 (15.7 MB)
        TX errors 0  dropped 0 overruns 0  carrier 0  collisions 0
```

![ip a output](ip-a.webp)

The network menu lists nearby networks and connects:

![network menu](network-menu.webp)

SSID names and the MAC address are hidden in these files.

## Troubleshooting

**No WiFi interface after reboot**

```shell
cd ~/mt76-driver && ./check-driver.sh
dmesg | grep -iE 'mt79|firmware'
sudo dkms status
```

**Driver loaded, no firmware**

```shell
ls /lib/firmware/mediatek | grep 7902
```

Copy them again if missing:

```shell
sudo cp ~/mt76-driver/firmware/*MT7902* /lib/firmware/mediatek/
sudo update-initramfs -u
sudo modprobe -r mt7921e_git && sudo modprobe mt7921e_git
```

**Scans but WPA2 fails to connect**

Power saving is the usual cause:

```shell
sudo tee /etc/modprobe.d/mt7921e-power.conf <<'EOF'
options mt7921_common_git disable_pm=Y
EOF
sudo update-initramfs -u
```

Then reboot.

**`module verification failed: signature and/or required key missing`**

Harmless. Secure Boot is off and the module is unsigned.

## Bluetooth

The MT7902 Bluetooth side shares the card. `BT_RAM_CODE_MT7902_1_1_hdr.bin` is
installed too, but this page does not cover pairing. If `bluetoothctl` shows no
controller, check `rfkill list` and `dmesg | grep -i bluez`.

## When you no longer need this

On kernel 7.1 or newer the mainline driver supports MT7902:

```shell
sudo ./uninstall-driver.sh
```

Or keep the out-of-tree driver. Both work.

## Credits

- Driver and firmware: [morrownr/mt76](https://github.com/morrownr/mt76)
  (GPL-2.0, based on [openwrt/mt76](https://github.com/openwrt/mt76))
- Written because no clear MT7902 recipe for this laptop was easy to find
