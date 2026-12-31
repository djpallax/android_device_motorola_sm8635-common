#!/vendor/bin/sh
# Select the stock suspend mode while preserving ROM-owned CPU and VM tuning.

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
