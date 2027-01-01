#!/usr/bin/env bash
set -euo pipefail

# Configure Xiaomi HyperOS (China ROM) for Google Fi via ADB.
# Usage:
#   ./scripts/setup-hyperos-fi.sh [--serial <id>] [--verify-only | --restore-fi-app]

SERIAL=""
VERIFY_ONLY=0
RESTORE_FI=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -s|--serial)
      SERIAL="${2:?missing serial argument}"
      shift 2
      ;;
    --verify-only)
      VERIFY_ONLY=1
      shift
      ;;
    --restore-fi-app)
      RESTORE_FI=1
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--serial <id>] [--verify-only | --restore-fi-app]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

ADB=(adb)
if [[ -n "$SERIAL" ]]; then
  ADB+=(-s "$SERIAL")
fi

if ! command -v adb >/dev/null 2>&1; then
  echo "Error: adb not found in PATH. Install Android Platform Tools first." >&2
  exit 1
fi

if ! "${ADB[@]}" devices | grep -q $'\tdevice$'; then
  echo "Error: No authorized ADB device detected. Enable USB debugging and accept the prompt." >&2
  exit 1
fi

echo "=== Device Info ==="
MODEL="$("${ADB[@]}" shell getprop ro.product.model | tr -d '\r')"
OS_VER="$("${ADB[@]}" shell getprop ro.mi.os.version.name | tr -d '\r')"
ANDROID_VER="$("${ADB[@]}" shell getprop ro.build.version.release | tr -d '\r')"
SIM_OPS="$("${ADB[@]}" shell getprop gsm.operator.alpha | tr -d '\r')"
NET_TYPES="$("${ADB[@]}" shell getprop gsm.network.type | tr -d '\r')"
echo "Model: ${MODEL} | HyperOS: ${OS_VER} | Android: ${ANDROID_VER}"
echo "Operators: ${SIM_OPS} | Network: ${NET_TYPES}"

if [[ "$RESTORE_FI" -eq 1 ]]; then
  echo ""
  echo "=== Re-enabling Google Fi App ==="
  "${ADB[@]}" shell pm enable com.google.android.apps.tycho
  echo "Done. com.google.android.apps.tycho is re-enabled."
  exit 0
fi

if [[ "$VERIFY_ONLY" -eq 0 ]]; then
  echo ""
  echo "=== Applying HyperOS Google Fi Configuration ==="

  if "${ADB[@]}" shell pm list packages com.google.android.apps.tycho | grep -q "package:com.google.android.apps.tycho"; then
    echo "[1/3] Disabling unactivated com.google.android.apps.tycho (reversible)..."
    "${ADB[@]}" shell pm disable-user --user 0 com.google.android.apps.tycho
  else
    echo "[1/3] com.google.android.apps.tycho is not installed (skipping disable)."
  fi

  if "${ADB[@]}" shell pm list packages com.google.android.ims | grep -q "package:com.google.android.ims"; then
    echo "[2/3] Exempting Google Carrier Services (com.google.android.ims)..."
    "${ADB[@]}" shell cmd appops set com.google.android.ims 10008 allow
    "${ADB[@]}" shell cmd appops set com.google.android.ims READ_DEVICE_IDENTIFIERS allow
    "${ADB[@]}" shell dumpsys deviceidle whitelist +com.google.android.ims
  else
    echo "Warning: com.google.android.ims (Google Carrier Services) is not installed. Install it from the Play Store for best RCS/IMS support." >&2
  fi

  if "${ADB[@]}" shell pm list packages com.google.android.apps.messaging | grep -q "package:com.google.android.apps.messaging"; then
    echo "[3/3] Exempting Google Messages (com.google.android.apps.messaging)..."
    "${ADB[@]}" shell cmd appops set com.google.android.apps.messaging WRITE_SMS allow
    "${ADB[@]}" shell cmd appops set com.google.android.apps.messaging 10008 allow
    "${ADB[@]}" shell cmd appops set com.google.android.apps.messaging 10021 allow
    "${ADB[@]}" shell dumpsys deviceidle whitelist +com.google.android.apps.messaging
  else
    echo "Warning: com.google.android.apps.messaging (Google Messages) is not installed." >&2
  fi
fi

echo ""
echo "=== Verification ==="

echo ""
echo "-- Default SIM Subscriptions --"
"${ADB[@]}" shell dumpsys isub | grep -E 'defaultVoiceSubId|defaultDataSubId|activeDataSubId|defaultSmsSubId' || true

echo ""
echo "-- Default SMS App --"
"${ADB[@]}" shell cmd role get-role-holders android.app.role.SMS || true

echo ""
echo "-- Google Fi APNs in Telephony DB --"
"${ADB[@]}" shell "content query --uri content://telephony/carriers --projection name:apn:mmsc:mcc:mnc:type" | grep -E 'h2g2|Google Fi - Tm' | head -n 6 || echo "Warning: No h2g2 APNs found! Add them manually per docs/manual-apn-settings.md."

echo ""
echo "-- Active Cellular & IMS Networks --"
"${ADB[@]}" shell dumpsys connectivity | grep -E 'ni\{MOBILE\[.*extra: (h2g2|ims)\}' || true

echo ""
echo "-- Doze Whitelist (Google Messaging / IMS / GMS) --"
"${ADB[@]}" shell dumpsys deviceidle whitelist | grep -E 'messaging|com\.google\.android\.ims|com\.google\.android\.gms' || true

echo ""
echo "-- Google Fi Running Services (should be empty when disabled) --"
if "${ADB[@]}" shell dumpsys activity services com.google.android.apps.tycho | grep -q "ServiceRecord"; then
  "${ADB[@]}" shell dumpsys activity services com.google.android.apps.tycho | grep "ServiceRecord"
else
  echo "None (clean — no unactivated CarrierMessagingService running)."
fi
