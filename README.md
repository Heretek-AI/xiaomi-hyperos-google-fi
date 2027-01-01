# Google Fi on Xiaomi HyperOS (China ROM) — Fix Guide & Root-Cause Analysis

A practical, verified guide and ADB toolkit for getting **Google Fi** (5G/LTE data, VoLTE/VoNR calls, SMS, MMS, and RCS) working reliably on **Xiaomi phones running HyperOS China ROM** with a **locked bootloader** — specifically addressing **Error `T090` / Error `90` (`"Can't activate service"` / `Cannot read primary SIM identifiers.`)**.

> **Tested & Verified On:** Xiaomi 15 Pro (`2410DPN6CC` / `haotian`), HyperOS `OS4.0.5.0.XOBCNXM` (Android 17), locked bootloader (`ro.boot.verifiedbootstate=green`), Google Fi physical SIM + dual-SIM setup, Google Fi app `V172-allabi-universal` (`versionCode=5966558`).

---

## TL;DR — Why This Happens & How the Fix Works

1. **It is NOT a carrier-privileges or SIM APDU failure:** Even on an unrooted China ROM, `com.google.android.apps.tycho` has `hasCarrierPrivileges() == true` and the modem opens UICC logical channels (`A000000476F110FFF1FFFF8900000100`) cleanly.
2. **Error `90` (`T090`) is a flag/capability collision inside Google Fi:** Google Play Services Phenotype pushes `ActivationFlow__use_multi_sim_modify = true`, which routes activation into `hsp.a()` (the Designed-for-Fi multi-SIM switching path) instead of `hsp.b()` (the BYOD T-Mobile IMSI/ICCID fallback). Because Google Fi's `device_capabilities` RPC returns `supportedDevice = false` for China-ROM Xiaomi hardware, `qth.j()` immediately returns `null` without talking to the SIM and throws Error `90`. See [`docs/root-cause-analysis.md`](docs/root-cause-analysis.md) for the full bytecode trace.
3. **Why messages break if you leave the unactivated Fi app running:** Because `com.google.android.apps.tycho` still holds carrier privileges even when unactivated, its `CarrierMessagingService` (`MessagingService`) binds to Android Telephony and intercepts SMS/MMS (`User account not activated. Cannot send/download SMS/MMS.`).
4. **The Fix (No Root / No Bootloader Unlock Required):**
   - Activate the physical Google Fi SIM once in a supported phone (e.g., an older Pixel or iPhone) so the line provisions onto the SIM.
   - Insert the SIM into the Xiaomi phone and let Google Fi populate the official `h2g2` + MMSC + `ims` APNs into Android's telephony database (or add them manually from [`docs/manual-apn-settings.md`](docs/manual-apn-settings.md)).
   - Install **Google Carrier Services** (`com.google.android.ims`), exempt **Google Messages** and **Carrier Services** from HyperOS background/SMS restrictions, and **disable** the unactivated Google Fi app (`pm disable-user --user 0 com.google.android.apps.tycho`) so Android routes SMS, MMS, and RCS directly through the native carrier stack.

---

## Feature Compatibility Matrix (Locked Bootloader China ROM)

| Feature | Status | Notes |
| --- | --- | --- |
| 5G NR / LTE Mobile Data | Works | Verified `MOBILE[NR] CONNECTED` & `IS_VALIDATED` on APN `h2g2` |
| Voice Calls (VoLTE / VoNR) | Works | Verified `IMS&MMTEL` registered on APN `ims` |
| SMS (Send & Receive) | Works | Handled natively by Google Messages once unactivated Fi app is disabled |
| MMS (Photo & Group Texts) | Works | Uses `h2g2` + `mmsc=http://mmsc1.g-mms.com/mms/wapenc` |
| RCS Chats | Works | Supported via Google Messages + Carrier Services (`com.google.android.ims`) |
| Account / Plan Management | Works | Use [fi.google.com](https://fi.google.com) in any browser |
| Fi App VPN / Fi OTT Wi-Fi Calling | Unavailable without root/ROM change | Requires `com.google.android.apps.tycho` in-app activation |

---

## Prerequisites

- A **physical Google Fi SIM card** (China-ROM Xiaomi models generally do not expose Google Fi eSIM provisioning).
- Access to **any supported phone** (older Pixel, iPhone, or US-market Android) for one-time SIM activation.
- **ADB (`adb`)** installed on Windows, macOS, or Linux.
- On your Xiaomi phone:
  1. Enable **Basic Google Services** (**Settings → Accounts & sync → Basic Google Services**).
  2. Enable **Developer options** (tap **OS version** 7 times in **Settings → About phone**).
  3. Enable **USB debugging** AND **USB debugging (Security settings)** in **Settings → Additional settings → Developer options** (required for `cmd appops set` over ADB on HyperOS).
  4. Install **Google Messages** (`com.google.android.apps.messaging`) and set it as your default SMS app.
  5. Install **Google Carrier Services** (`com.google.android.ims`) from the Play Store.

---

## Step-by-Step Guide

### Step 1 — Provision the Physical Google Fi SIM on a Supported Device

1. Insert your physical Google Fi SIM into a supported device (for example, an older Google Pixel or an iPhone).
2. Sign in to the **Google Fi** app with your Google account and complete activation until the line is active and shows your phone number.
   - *Optional ADB check on an Android donor phone:*
     ```bash
     adb shell "dumpsys isub | grep -E 'displayName=Google Fi|number='"
     ```
     Confirm the `number=` field is populated (non-empty).
3. Power off or eject the SIM and move it into your Xiaomi phone.

### Step 2 — Ensure Official Google Fi APNs Are Populated

You have two options:

- **Automatic (easiest):** Have the **Google Fi** app (`com.google.android.apps.tycho`) installed and launched once with the Fi SIM inserted. Even though activation fails at Error `90`, `Tycho.qpr` automatically inserts all 74 official Google Fi APN rows (including `h2g2`, `h2g2-T`, and `ims` with `mmsc=http://mmsc1.g-mms.com/mms/wapenc`) into `content://telephony/carriers`. Those rows **remain intact** after disabling the app in Step 4.
- **Manual:** Enter the APN settings directly in **Settings → Mobile networks → Google Fi SIM → Access Point Names** using [`docs/manual-apn-settings.md`](docs/manual-apn-settings.md).

### Step 3 — Configure SIM Defaults on Your Xiaomi Phone

In **Settings → Mobile networks** (or **SIM cards & mobile networks**):

1. Enable **Mobile data** (and **Data roaming** if needed).
2. Set **Default for calls** to your Google Fi SIM.
3. Set **Default for data** to your Google Fi SIM.
4. Set **Default for SMS** to your Google Fi SIM (or select the Fi SIM per conversation in Google Messages).

### Step 4 — Apply HyperOS Exemptions & Disable the Unactivated Fi App

Connect your Xiaomi phone via USB, accept the **Allow USB debugging** prompt, and run the helper script (or run the commands manually below).

#### Option A: Run the Helper Script

- **Windows (PowerShell):**
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\scripts\setup-hyperos-fi.ps1
  ```
- **macOS / Linux (Bash):**
  ```bash
  chmod +x ./scripts/setup-hyperos-fi.sh
  ./scripts/setup-hyperos-fi.sh
  ```

Both scripts also support read-only verification (`-VerifyOnly` / `--verify-only`) and reversing the change (`-RestoreFiApp` / `--restore-fi-app`).

#### Option B: Run the ADB Commands Manually

```bash
# 1. Disable the unactivated Google Fi app (preserves APNs, stops CarrierMessagingService interception)
#    Reversible anytime with: adb shell pm enable com.google.android.apps.tycho
adb shell pm disable-user --user 0 com.google.android.apps.tycho

# 2. Exempt Google Carrier Services from HyperOS background/autostart limits
adb shell cmd appops set com.google.android.ims 10008 allow
adb shell cmd appops set com.google.android.ims READ_DEVICE_IDENTIFIERS allow
adb shell dumpsys deviceidle whitelist +com.google.android.ims

# 3. Ensure Google Messages is unrestricted by HyperOS (SMS write, Autostart, background start, Doze)
adb shell cmd appops set com.google.android.apps.messaging WRITE_SMS allow
adb shell cmd appops set com.google.android.apps.messaging 10008 allow
adb shell cmd appops set com.google.android.apps.messaging 10021 allow
adb shell dumpsys deviceidle whitelist +com.google.android.apps.messaging
```

> **Note:** Also verify in **Settings → Apps → Manage apps** that **Google Play Services** (`com.google.android.gms`) and **Google Messages** have **Battery saver → No restrictions** and **Autostart → On**.

### Step 5 — Verify Everything Works

Run the automated checks (`powershell -ExecutionPolicy Bypass -File .\scripts\setup-hyperos-fi.ps1 -VerifyOnly` or `./scripts/setup-hyperos-fi.sh --verify-only`), then manually test:

1. **Mobile Data:** Temporarily turn off Wi-Fi and load a web page. In `dumpsys connectivity`, look for `MOBILE[NR] CONNECTED extra: h2g2` (or `MOBILE[LTE]`) with `IS_VALIDATED`.
2. **Voice / IMS:** Place and receive a call on the Google Fi SIM. In `dumpsys connectivity`, look for `CONNECTED extra: ims` with `IMS&MMTEL`.
3. **SMS:** Send and receive a standard text in Google Messages on the Google Fi SIM.
4. **MMS:** With Wi-Fi turned off, send and receive a photo or group text.
5. **RCS:** Open **Google Messages → Profile icon → Messages settings → RCS chats** and confirm your Google Fi SIM shows **Connected**.

---

## Troubleshooting & FAQ

### Why didn't the `V97` APK downgrade workaround work?
Older community posts (such as on `xiaomi.eu` and Reddit) recommended downgrading Google Fi to `V97`, activating, and updating to the latest build. As of late 2026:
- Google Fi's servers reject `V97` (`versionCode=2728619`) with a mandatory **"Update Google Fi"** screen before activation can complete.
- Updating `V97` in-place to `V172` retains the Phenotype flags committed by Google Play Services (`use_multi_sim_modify = true`) and immediately hits Error `90` again.
- Moreover, `V97` itself already contains the `use_multi_sim_modify` / `Cannot read primary SIM identifiers.` code path (`Lexc;->a`).

### What if I *do* have an unlocked bootloader / root / `xiaomi.eu`?
If you want the **Google Fi app itself** activated (for Fi VPN or Fi OTT Wi-Fi calling), see the root/custom-ROM section in [`docs/root-cause-analysis.md`](docs/root-cause-analysis.md):
- Either spoof a Designed-for-Fi Pixel device profile (so `device_capabilities` returns `supportedDevice = true`), **or**
- Override `ActivationFlow__use_multi_sim_modify = false` while keeping `Beyond__use_t_mobile_imsi_as_sim_identifier = true` so `ModifyAccountStep` routes through `hsp.b()` → `ehl.t()`.

### Will a HyperOS OTA update reset my APNs or re-enable anything?
- `pm disable-user --user 0` persists across reboots.
- If a major HyperOS OTA resets your telephony carrier database, either re-enter the APN manually from [`docs/manual-apn-settings.md`](docs/manual-apn-settings.md) or temporarily run `adb shell pm enable com.google.android.apps.tycho`, open Google Fi once so it re-inserts the 74 APNs, and disable it again.

---

## Repository Contents

- [`README.md`](README.md) — Complete user guide and verification steps
- [`docs/root-cause-analysis.md`](docs/root-cause-analysis.md) — Bytecode-level root-cause analysis of Error `90` / `T090` in Google Fi `V172`
- [`docs/manual-apn-settings.md`](docs/manual-apn-settings.md) — Official Google Fi APN & MMSC values (`h2g2`, `h2g2-T`, `ims`)
- [`scripts/setup-hyperos-fi.ps1`](scripts/setup-hyperos-fi.ps1) — Windows PowerShell ADB helper & verifier
- [`scripts/setup-hyperos-fi.sh`](scripts/setup-hyperos-fi.sh) — macOS/Linux Bash ADB helper & verifier

## License

MIT License — see [`LICENSE`](LICENSE).
