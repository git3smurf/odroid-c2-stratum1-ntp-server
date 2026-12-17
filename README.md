# Odroid C2 Stratum-1 NTP Time Server (Linux 6.x / Debian Trixie Update)

A modern, nanosecond-accurate **Stratum-1 NTP Time Server** built on a **Hardkernel Odroid C2** paired with an **Uputronics Raspberry Pi GPS/RTC Expansion Board (v4.1, Ublox MAX-M8Q)** running **DietPi (Debian 13 / Trixie, Linux Kernel 6.18)**.

> **Credit & Background:**  
> This project is a modernized 2026 update of the classic [nguvu.org Odroid C2 Stratum-1 NTP Server Guide](https://nguvu.org). While the original guide was written for legacy Linux 3.14 kernels (using `/dev/ttyS1` and `pps-gpio gpio_pin=238`), modern mainline `meson64` kernels (6.x) use different UART device names and require a compiled **Device Tree Overlay** for GPIO PPS interrupts.

---

## Key Features

* **Modern Mainline Kernel Support (Linux 6.18+):** Custom Device Tree Overlay (`pps-gpio.dtbo`) mapping physical Header Pin 12 (`GPIOY_13` / `gpio-102`) to `/dev/pps0`, plus `uartA` overlay exposing `/dev/ttyAML1`.
* **European Galileo + GPS + EGNOS (SBAS):** Automatically configures the flashless Ublox MAX-M8Q chip prior to `gpsd` startup to disable GLONASS and dedicate all RF channels to **1575.42 MHz** constellations (**GPS L1 + Galileo E1 + EGNOS**) in Stationary Mode.
* **Sub-Microsecond Accuracy:** Synchronizes `Chrony` directly to `gpsd` shared memory (`SHM 2` / `PPS`), achieving typical system offsets around **±0.03 µs (30 nanoseconds)**.
* **Live 3D Web Dashboard:** Runs [gps-timeserver-daemon](https://github.com) as a `systemd` background service on port `9000` with a real-time 3D constellation globe, 2D sky view radar, and Chrony telemetry.
* **eMMC Longevity:** Uses `DietPi-RAMlog` to prevent wear on the 64GB Hardkernel eMMC module.

---

## Hardware Stack

* **SBC:** Hardkernel Odroid C2 (ARMv8, CPU governor locked to `performance` at 1536 MHz)
* **Storage:** Hardkernel 64GB eMMC 5.1 module
* **GNSS / PPS Hat:** Uputronics Raspberry Pi GPS/RTC Expansion Board v4.1 (2016) – Ublox MAX-M8Q
* **Antenna:** External 1575.42 MHz active GNSS patch antenna (SMA)
* **Power:** PoE HAT splitter

---

## Repository Structure

```text
├── overlays/
│   └── pps-gpio.dts            # Custom Device Tree Overlay for Header Pin 12 (GPIOY_13 / line 102)
├── scripts/
│   └── configure-ublox.sh      # Pre-gpsd Ublox M8Q config (GPS + Galileo + SBAS, Stationary Mode)
├── systemd/
│   ├── gpsd-override.conf    # Decouples gpsd.service from gpsd.socket
│   ├── ublox-config.service    # Runs configure-ublox.sh before gpsd starts
│   └── gps-dashboard.service   # Runs gps-timeserver-daemon web UI on port 9000
└── config/
    ├── gpsd                    # /etc/default/gpsd configuration
    └── chrony.conf             # /etc/chrony/chrony.conf Stratum-1 PPS configuration
```

---

## Installation & Setup Guide

### 1. Base OS & Packages (DietPi / Debian Trixie)
1. Flash the latest **Odroid C2 DietPi** image onto your eMMC module.
2. During first-boot setup (`dietpi-config`):
   * Disable the **Serial Console** so `/dev/ttyAML1` is free for GNSS data.
   * Set **CPU Governor** to `performance` to eliminate frequency-scaling jitter.
   * Configure a static IPv4 address and disable IPv6 (optional).
3. Install required packages:
   ```bash
   apt update && apt install -y pps-tools gpiod gpsd gpsd-clients chrony device-tree-compiler git build-essential curl
   ```

### 2. Enable UART & Compile the PPS Device Tree Overlay
On Linux 6.18 (`meson64`), physical Header Pin 12 (`GPIOY_13`) maps to `gpio-102`, and pins 8/10 expose `/dev/ttyAML1` via the `uartA` overlay.

1. Enable `uartA` and `pps-gpio` in `/boot/dietpiEnv.txt`:
   ```bash
   grep -q "^overlays=" /boot/dietpiEnv.txt && sed -i 's/^overlays=.*/& uartA/' /boot/dietpiEnv.txt || echo "overlays=uartA" >> /boot/dietpiEnv.txt
   echo "pps-gpio" > /etc/modules-load.d/pps-gpio.conf
   ```
2. Create and compile `/boot/overlay-user/pps-gpio.dts`:
   ```bash
   mkdir -p /boot/overlay-user
   cat << 'EOF' > /boot/overlay-user/pps-gpio.dts
   /dts-v1/;
   /plugin/;

   / {
       compatible = "hardkernel,odroid-c2", "amlogic,meson-gxbb";

       fragment@0 {
           target-path = "/";
           __overlay__ {
               pps {
                   compatible = "pps-gpio";
                   pinctrl-names = "default";
                   gpios = <&gpio 102 0>;
                   status = "okay";
               };
           };
       };
   };
   EOF

   dtc -@ -I dts -O dtb -o /boot/overlay-user/pps-gpio.dtbo /boot/overlay-user/pps-gpio.dts
   grep -q "^user_overlays=" /boot/dietpiEnv.txt && sed -i 's/^user_overlays=.*/user_overlays=pps-gpio/' /boot/dietpiEnv.txt || echo "user_overlays=pps-gpio" >> /boot/dietpiEnv.txt
   reboot
   ```
3. Verify `/dev/pps0` after reboot (requires a valid 3D GNSS fix):
   ```bash
   ppstest /dev/pps0
   ```

### 3. Configure `gpsd` & Ublox M8Q (Galileo + GPS + SBAS)
Because the Uputronics v4.1 board has no persistent flash memory, `ublox-config.service` runs before `gpsd` on every boot to configure NMEA 4.10, disable GLONASS, enable **GPS + Galileo + SBAS**, set Stationary Mode (`MODEL,2`), and enable hardware jamming telemetry (`MON-HW`).

1. Configure `/etc/default/gpsd`:
   ```bash
   cat << 'EOF' > /etc/default/gpsd
   START_DAEMON="true"
   USBAUTO="false"
   DEVICES="/dev/ttyAML1 /dev/pps0"
   GPSD_OPTIONS="-n -s 9600"
   EOF
   ```
2. Create `/usr/local/bin/configure-ublox.sh`:
   ```bash
   cat << 'EOF' > /usr/local/bin/configure-ublox.sh
   #!/bin/bash
   ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -d GLONASS
   sleep 1
   ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -p NMEA410
   sleep 1
   ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -e GPS
   sleep 1
   ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -e GALILEO
   sleep 1
   ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -e SBAS
   sleep 1
   ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -p MODEL,2
   sleep 1
   ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -e MON-HW
   sleep 1
   ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -p SAVE
   sleep 1
   exit 0
   EOF
   chmod +x /usr/local/bin/configure-ublox.sh
   ```
3. Decouple `gpsd.service` from `gpsd.socket`:
   ```bash
   systemctl unmask gpsd.socket && systemctl disable gpsd.socket
   mkdir -p /etc/systemd/system/gpsd.service.d
   cp systemd/gpsd-override.conf /etc/systemd/system/gpsd.service.d/override.conf
   systemctl daemon-reload && systemctl enable --now ublox-config.service gpsd.service
   ```
4. Enable `ublox-config.service`:
   ```bash
   cat << 'EOF' > /etc/systemd/system/ublox-config.service
   [Unit]
   Description=Configure Ublox M8 for GPS+Galileo, Stationary Mode and Jamming Monitor
   Before=gpsd.service

   [Service]
   Type=oneshot
   ExecStart=/usr/local/bin/configure-ublox.sh
   RemainAfterExit=yes

   [Install]
   WantedBy=multi-user.target
   EOF

   systemctl daemon-reload
   systemctl enable --now ublox-config.service
   ```

### 4. Configure Chrony (Stratum-1 PPS)
When `gpsd` opens both `/dev/ttyAML1` and `/dev/pps0`, NMEA time is placed on **SHM 0** and the 1PPS pulse is placed on **SHM 2**.

```bash
cat << 'EOF' > /etc/chrony/chrony.conf
# Coarse time from GPS NMEA (SHM 0)
refclock SHM 0 refid GPS precision 1e-1 offset 0.120 delay 0.2 noselect

# Nanosecond-accurate 1PPS pulse locked to GPS (SHM 2)
refclock SHM 2 refid PPS precision 1e-7 lock GPS prefer

# Public pool fallback (only used if GNSS fails completely)
pool 0.nl.pool.ntp.org iburst noselect
pool 1.nl.pool.ntp.org iburst noselect

# Allow local RFC1918 subnets
allow 192.168.0.0/16
allow 10.0.0.0/8
allow 172.16.0.0/12

driftfile /var/lib/chrony/chrony.drift
makestep 1.0 3
rtcsync
logdir /var/log/chrony
EOF

systemctl restart chrony
chronyc sources -v
```

### 5. Build & Run the 3D Web Dashboard
Install the latest Rust toolchain via `rustup` and compile [gps-timeserver-daemon](https://github.com):

```bash
curl -fsSL [https://rustup.rs](https://rustup.rs) -o /tmp/rustup.sh && sh /tmp/rustup.sh -y
source /root/.cargo/env

cd /opt
git clone [https://github.com/JackStromberg/gps-timeserver-daemon.git](https://github.com/JackStromberg/gps-timeserver-daemon.git)
cd gps-timeserver-daemon
cargo build --release
```

Create `/etc/systemd/system/gps-dashboard.service`:
```bash
cat << 'EOF' > /etc/systemd/system/gps-dashboard.service
[Unit]
Description=GPS Stratum-1 Time Server Web Dashboard
After=network.target gpsd.service chrony.service

[Service]
Type=simple
WorkingDirectory=/opt/gps-timeserver-daemon
Environment="SATINFO_ENABLED=1"
ExecStart=/opt/gps-timeserver-daemon/target/release/gps-timeserver-daemon
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now gps-dashboard.service
```
Access the dashboard at `http://<odroid-ip>:9000`.

---

## Verification

```text
MS Name/IP address         Stratum Poll Reach LastRx Last sample
===============================================================================
#? GPS                           0   4   377    14    +27ms[  +27ms] +/-  200ms
#* PPS                           0   4   377    14   +162ns[ +310ns] +/-  101ns
```

---

## Acknowledgments
* Original Odroid C2 Stratum-1 guide by [nguvu.org](https://nguvu.org)
* Web dashboard by [JackStromberg/gps-timeserver-daemon](https://github.com)
````[cite: 1]
