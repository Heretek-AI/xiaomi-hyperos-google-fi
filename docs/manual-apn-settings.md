# Manual Google Fi APN Settings for Xiaomi HyperOS

If you never installed the Google Fi app (so `Tycho.qpr` did not auto-populate the 74 carrier rows), or if a HyperOS OTA update resets your APNs, configure the following APNs manually in:

**Settings → Mobile networks → Google Fi SIM → Access Point Names (APNs)**

---

## 1. Primary Internet & MMS APN (`h2g2`)

These exact values are what Google Fi `V172` inserts into `content://telephony/carriers` for T-Mobile (`310260`) and Google Fi (`310240`):

| Field | Value |
| --- | --- |
| **Name** | `Google Fi - Tm` |
| **APN** | `h2g2` |
| **Proxy** | *(Not set)* |
| **Port** | *(Not set)* |
| **Username** | *(Not set)* |
| **Password** | *(Not set)* |
| **Server** | *(Not set)* |
| **MMSC** | `http://mmsc1.g-mms.com/mms/wapenc` |
| **MMS proxy** | *(Not set)* |
| **MMS port** | *(Not set)* |
| **MCC** | `310` |
| **MNC** | `240` *(or `260` — match whatever your phone auto-fills for the SIM)* |
| **Authentication type** | *(Not set)* |
| **APN type** | `default,supl,mms,fota,cbs,ia` |
| **APN protocol** | `IPv4/IPv6` |
| **APN roaming protocol** | `IPv4/IPv6` |
| **MVNO type** | `None` *(leave default if auto-populated)* |

> **Alternative MMSC:** If MMS fails to send or download with `http://mmsc1.g-mms.com/mms/wapenc`, try `http://m.fi.goog/mms/wapenc` or `https://m.google.com/mms/wapenc`.

---

## 2. IMS APN (VoLTE / VoNR Calling)

Usually auto-provisioned by the modem, but if VoLTE/VoNR does not register, verify an IMS APN exists:

| Field | Value |
| --- | --- |
| **Name** | `Google Fi - IMS` |
| **APN** | `ims` |
| **MCC** | `310` |
| **MNC** | `240` *(or `260` to match the SIM)* |
| **APN type** | `ims` |
| **APN protocol** | `IPv4/IPv6` |
| **APN roaming protocol** | `IPv4/IPv6` |

---

## 3. Tethering / Hotspot APN (`h2g2-T`) *(Optional)*

| Field | Value |
| --- | --- |
| **Name** | `Google Fi - DUN` |
| **APN** | `h2g2-T` |
| **MCC** | `310` |
| **MNC** | `240` *(or `260` to match the SIM)* |
| **APN type** | `dun` |
| **APN protocol** | `IPv4/IPv6` |
| **APN roaming protocol** | `IPv4/IPv6` |

---

## Verify Active APNs via ADB

```bash
adb shell "content query --uri content://telephony/carriers --projection name:apn:mmsc:mcc:mnc:type" | grep -i "h2g2\|Google Fi"
```

After saving a manual APN, select it, toggle **Airplane mode** on for 5 seconds and back off (or reboot), and verify `h2g2` shows `CONNECTED` and `IS_VALIDATED` in `adb shell dumpsys connectivity`.
