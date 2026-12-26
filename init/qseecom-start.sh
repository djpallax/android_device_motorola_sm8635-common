#!/vendor/bin/sh
# SPDX-License-Identifier: Apache-2.0

# Init continues past a failed wait. Verify the kernel character devices
# before asking init to start either QSEECom service.
kmsg() {
    echo "qseecom-start: $*" > /dev/kmsg 2>/dev/null
}

for node in /dev/smcinvoke /dev/dma_heap/qcom,qseecom /dev/dma_heap/qcom,qseecom-ta; do
    if [ ! -c "$node" ]; then
        kmsg "missing kernel interface: $node"
        /vendor/bin/log -t qseecom-start -p e "Missing kernel interface: $node"
        exit 1
    fi
done

# Stock starts qseecomd long before the TEE clients. Start it alone and wait
# until it has registered its listeners, then start the clients.
setprop ctl.start vendor.qseecomd || exit 1
kmsg "qseecomd requested, waiting for listeners"
i=0
while [ "$(getprop vendor.sys.listeners.registered)" != true ] && [ $i -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
done
if [ "$(getprop vendor.sys.listeners.registered)" = true ]; then
    kmsg "listeners registered after ${i}00 ms"
else
    kmsg "listeners NOT registered after 5000 ms, starting clients anyway"
fi

setprop ctl.start vendor.qseecom-service &&
    setprop ctl.start vendor.keymint-qti || exit 1
kmsg "qseecom-service and keymint-qti requested"

# Retain the stock backend selection; never start an SPU replacement.
if [ "$(getprop vendor.gatekeeper.is_security_level_spu)" = 0 ]; then
    setprop ctl.start vendor.gatekeeper_default
fi
