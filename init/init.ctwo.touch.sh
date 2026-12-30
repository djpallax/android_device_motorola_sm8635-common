#!/vendor/bin/sh
# The Goodix controller stays asleep from boot (no interrupts) until the first screen off/on.
# A power cycle through the driver's pwr node wakes it up.
p=/sys/devices/virtual/touchscreen/primary/pwr
[ -e "$p" ] || exit 0
echo 0 > "$p"
sleep 1
echo 1 > "$p"
echo "init.ctwo.touch: touchscreen power cycled" > /dev/kmsg

# Curved edge touch suppression, as the stock Motorola touch HAL does.
# goodix_berlin_mmi "edge" node: "<mode> <rotation>". Mode 12 = NORMAL_BIG (area 0x88) avoids
# stray touches when holding the phone in portrait and landscape. Rotation is fixed at 0 (nothing
# tracks it; the top and bottom edges are thin). The driver reapplies it on resume.
e=/sys/devices/virtual/touchscreen/primary/edge
[ -e "$e" ] && echo "12 0" > "$e" && echo "init.ctwo.touch: edge mode 12 (0x88)" > /dev/kmsg
exit 0
