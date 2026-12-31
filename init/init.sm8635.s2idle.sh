#!/vendor/bin/sh
# Select the stock suspend mode and enable Qualcomm idle selection.

if ! printf '%s\n' s2idle > /sys/power/mem_sleep; then
    echo 'sm8635-s2idle: failed to select s2idle' > /dev/kmsg
    exit 1
fi

if ! IFS= read -r modes < /sys/power/mem_sleep; then
    echo 'sm8635-s2idle: failed to read suspend mode' > /dev/kmsg
    exit 1
fi
case " $modes " in
    *' [s2idle] '*) echo 'sm8635-s2idle: selected s2idle' > /dev/kmsg ;;
    *) echo 'sm8635-s2idle: s2idle readback failed' > /dev/kmsg; exit 1 ;;
esac

sleep_disabled=/sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled
if ! printf '%s\n' N > "$sleep_disabled"; then
    echo 'sm8635-s2idle: failed to enable idle selection' > /dev/kmsg
    exit 1
fi

if ! IFS= read -r disabled < "$sleep_disabled"; then
    echo 'sm8635-s2idle: failed to read idle selection' > /dev/kmsg
    exit 1
fi
case "$disabled" in
    0) echo 'sm8635-s2idle: idle selection enabled' > /dev/kmsg ;;
    *) echo 'sm8635-s2idle: idle selection readback failed' > /dev/kmsg; exit 1 ;;
esac
