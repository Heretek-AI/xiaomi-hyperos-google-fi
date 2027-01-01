# Root-Cause Analysis: Google Fi Error `90` (`T090`) on Xiaomi HyperOS China ROM

This document records the bytecode-level diagnosis performed on a **Xiaomi 15 Pro** (`2410DPN6CC` / `haotian`) running locked-bootloader HyperOS China ROM (`OS4.0.5.0.XOBCNXM`, Android 17) with **Google Fi `V172-allabi-universal`** (`versionCode=5966558`, `targetSdk=37`).

---

## 1. Symptoms Observed in `logcat`

Every activation attempt in `com.google.android.apps.tycho/.activation.ActivationActivity` failed at `ModifyAccountStep` with Error `90` (displayed in UI as *"Can't activate service"* / Error `T090`):

```text
I/Tycho.A  : Next step: ModifyAccountStep
I/Tycho.hkq: Executing step: ModifyAccountStep
I/Tycho.qth: UICC switching API is reset, isPrimarySim = false.
E/Tycho.hkv: Cannot get the request.
E/Tycho.hkv: het: Cannot read primary SIM identifiers.
E/Tycho.hkv:   at hsp.a(PG:483)
E/Tycho.hkv:   at hsm.b(PG:410)
E/Tycho.hkv:   at hsk.b(PG:15)
I/Tycho.A  : Error result code: 90
I/Tycho.A  : Error Code '90' is not an activation anomaly.
```

---

## 2. Myths Disproved During Investigation

### Myth 1: "HyperOS blocks Google Fi's carrier privileges or SIM APDU access"
**Disproved by live device output:**
- `adb shell cmd phone has-carrier-privileges com.google.android.apps.tycho` returned `true`.
- `Tycho.qtc` logged `First call to TelephonyManager.hasCarrierPrivileges in process returned true`.
- `dumpsys isub` confirmed the physical SIM's `carrierConfigAccessRules` contain Google Fi's SHA-256 certificate (`4C36AF4A5BDAD97C1F3D8B283416D244496C2AC5EAFE8226079EF6F676FD1859:com.google.android.apps.tycho`).
- `adb logcat -b radio` confirmed that when `iccOpenLogicalChannel` *is* invoked (observed during a fresh `V97` run prior to `SyncExperimentStep`), the modem successfully opens a logical channel to Google's Fi UICC applet (`A000000476F110FFF1FFFF8900000100`) and completes `SIM_TRANSMIT_APDU_CHANNEL` exchanges cleanly.

### Myth 2: "`USE_ICC_AUTH_WITH_DEVICE_IDENTIFIER` app-op rejection is the cause"
**Disproved by `dumpsys appops` and `radio` logcat:**
- `cmd appops get com.google.android.apps.tycho` shows `USE_ICC_AUTH_WITH_DEVICE_IDENTIFIER: default; rejectTime=...` right around activation.
- However, `dumpsys appops` shows the exact same rejection across dozens of unrelated apps whenever Android's `SubscriptionManager.getActiveSubscriptionInfoList()` checks subscriber-identifier access to decide whether to redact ICCIDs for *other* SIM slots (or empty slots) where the caller lacks carrier privileges.
- Crucially, during `V172`'s `ModifyAccountStep`, **zero** `iccOpenLogicalChannel` requests ever reached `RILJ` — the app aborted in Java *before* attempting any SIM I/O.

### Myth 3: "Downgrading to `V97` bypasses the bug"
**Disproved by APK inspection and live test:**
- `V97` (`versionCode=2728619`) is rejected server-side with a mandatory *"Update Google Fi"* prompt before activation completes.
- Updating `V97` in-place to `V172` retains the Phenotype flags committed by Google Play Services and hits the same Error `90`.
- Bytecode inspection of `V97` confirmed it already contains the exact same `use_multi_sim_modify` / `Cannot read primary SIM identifiers.` code path (`Lexc;->a`).

---

## 3. Exact Bytecode Root Cause (`tycho_v172.apk`)

Disassembling the obfuscated classes in `V172` (`classes.dex` and `classes2.dex`) reveals a clean logical trap:

### Step A — `ModifyAccountStep` chooses between two paths (`Lhsm;->b`)

```java
// Lhsm.b (ModifyAccountStep)
if (Lhsp.c()) {
    // Multi-SIM UICC Switching path
    request.setMultiSim(Lhsp.a(context));
} else {
    // Single-SIM / BYOD fallback path (reads T-Mobile IMSI & ICCID directly)
    request.setSingleSim(Lhsp.b(context));
}
```

Where `Lhsp.c()` is literally a single Phenotype flag read:

```java
// Lhsp.c
static boolean c() {
    return ActivationFlowFlags.useMultiSimModify.get(); // default = false
}
```

### Step B — `Lhsp.a()` unconditionally requires `UiccSwitchingApi` (`Lqth.d()`)

```java
// Lhsp.a
List<UiccSwitchingApi> apis = Lqth.d(context);
if (apis.isEmpty()) {
    throw new het("Cannot read primary SIM identifiers.", 90); // Error 90 / T090
}
// T-Mobile IMSI (Lqtc.c) and ICCID (Lqtc.b) are only read AFTER this check!
```

### Step C — `Lqth.j()` immediately returns `null` on unsupported devices

`Lqth.d()` calls `Lqth.j()` to initialize the primary SIM's `UiccSwitchingApi`. Inside `Lqth.j()`:

1. **Line 0 calls `Lppf.b()`:**
   ```java
   // Lppf.b
   static boolean b() {
       if (!BeyondFlags.useTMobileImsiAsSimIdentifier.get()) return true; // default = false
       if (accountConfigured && configuredSimType != 0) return true;
       if (switchingSupported) return true;        // from device_capabilities RPC
       if (listingProfilesSupported) return true;  // from device_capabilities RPC
       return false;
   }
   ```
   When `Lppf.b()` returns `false`, `Lqth.j()` immediately jumps to its tail (`offset 778`) and returns an empty `Lqti(null)` without logging or touching the SIM.

2. **Even if `Lppf.b()` passed, `Lqth.n()` calls `Lqtc.h()`:**
   ```java
   // Lqtc.h
   static boolean h(Context ctx) {
       if (!supportedDevice) { // Lppf.b pref, set by device_capabilities RPC
           return false;
       }
       return Lqtc.g(ctx); // TelephonyManager.hasCarrierPrivileges()
   }
   ```
   Because `device_capabilities` (`Livj.a`) returns `supportedDevice = false`, `switchingSupported = false`, and `listingProfilesSupported = false` for `2410DPN6CC` (`haotian`), **both** gates force `Lqth.j()` to return `null`.

3. `Lqth.d()` receives `Lqti(null)`, logs `UICC switching API is reset, isPrimarySim = false.`, filters out `null`, and returns an empty list `[]` → `Lhsp.a()` throws Error `90`.

### Flowchart

```mermaid
flowchart TD
    A["ModifyAccountStep (hsm.b)"] --> B{"ActivationFlow__use_multi_sim_modify<br/>(from GMS Phenotype)"}
    B -- "false" --> C["hsp.b() → ehl.t()"]
    C --> D["Lqth.f() returns '' (non-fatal)<br/>Falls back to T-Mobile IMSI (qtc.c) & ICCID (qtc.b)<br/>Activation succeeds"]
    B -- "true" --> E["hsp.a() → qth.d() → qth.j()"]
    E --> F{"ppf.b() & qtc.h()<br/>(supportedDevice / switchingSupported)"}
    F -- "false (non-Designed-for-Fi hardware)" --> G["qth.j() returns Lqti(null)<br/>qth.d() logs reset & returns []"]
    G --> H["hsp.a() throws het (Error 90 / T090)<br/>Cannot read primary SIM identifiers"]
```

### 2×2 Flag Truth Table for Unsupported Devices (`supportedDevice = false`)

| `ActivationFlow__use_multi_sim_modify` | `Beyond__use_t_mobile_imsi_as_sim_identifier` | Result in `ModifyAccountStep` |
| --- | --- | --- |
| `true` *(pushed by GMS Phenotype)* | `true` *(pushed by GMS Phenotype)* | `hsp.a()` → `ppf.b() == false` → **Error `90` (`T090`)** |
| `true` | `false` | `hsp.a()` → `qtc.h() == false` → **Error `90` (`T090`)** |
| `false` | `false` | `hsp.b()` → `ehl.t()` gets empty SIM ID, skips IMSI/ICCID → **Error `91`** |
| **`false`** | **`true`** | `hsp.b()` → `ehl.t()` reads T-Mobile IMSI & ICCID → **Succeeds** |

---

## 4. Why Unactivated `com.google.android.apps.tycho` Breaks SMS/MMS

Even when activation fails, `com.google.android.apps.tycho` remains registered as the `CarrierMessagingService` (`com.google.android.apps.tycho/.messaging.MessagingService`) for the Google Fi SIM because `hasCarrierPrivileges() == true`.

In live `logcat`, incoming/outbound SMS events hit `Tycho.mdt` / `Tycho.mgu` / `Tycho.mfb`:

```text
I/Tycho.mdt: onReceiveTextSms, format: 3gpp.
I/Tycho.mgu: Filtering out SMS if needed.
W/Tycho.mfb: User account not activated. Cannot send/download SMS/MMS.
W/Tycho.mfb: Not activated. Unable to send SMS over IP.
```

Disabling the unactivated app (`pm disable-user --user 0 com.google.android.apps.tycho`) unbinds `MessagingService` while leaving the 74 Google Fi APNs already inserted by `Tycho.qpr` in `content://telephony/carriers`, allowing Android's native T-Mobile (`310260`) carrier stack + Google Messages + Carrier Services (`com.google.android.ims`) to handle SMS, MMS, and RCS directly.

---

## 5. Why Locked-Bootloader Non-Root ADB Cannot Patch `V172` In-App Activation

- **APK patching / re-signing:** Changing the APK signature breaks `hasCarrierPrivileges()` (pinned by the SIM's ARA-M rules to Google's SHA-256 certificate).
- **GMS Phenotype override broadcast (`com.google.android.gms.phenotype.FLAG_OVERRIDE`):** Guarded by `com.google.android.gms.permission.PHENOTYPE_OVERRIDE_FLAGS` (`protectionLevel=signature`).
- **Direct `SharedPreferences` edit (`device_capabilities.xml` / `tycho.xml`):** Blocked by Android app sandboxing (`debuggable=false`, `allowBackup=false`, locked bootloader).

### Path for Rooted / Unlocked-Bootloader Devices

If your device is rooted (Magisk/KernelSU) or running a custom ROM (`xiaomi.eu`):
1. Spoofing a Designed-for-Fi Pixel fingerprint/model causes `device_capabilities` to return `supportedDevice = true`, unblocking `qth.j()`.
2. Alternatively, with root access to GMS `phenotype.db` or `tycho`'s `SharedPreferences`, setting `ActivationFlow__use_multi_sim_modify = false` while keeping `Beyond__use_t_mobile_imsi_as_sim_identifier = true` routes `ModifyAccountStep` into `hsp.b()` → `ehl.t()`, allowing activation to complete cleanly.
