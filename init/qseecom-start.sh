#!/vendor/bin/sh
# SPDX-License-Identifier: Apache-2.0

export PATH=/vendor/bin

log_error() {
    echo "qseecom-start: $*" > /dev/kmsg
}

start_service() {
    echo "CTWO89 startup request=$1" > /dev/kmsg
    if setprop ctl.start "$1"; then
        echo "CTWO89 startup queued=$1" > /dev/kmsg
        return 0
    else
        status=$?
        log_error "Failed to start $1: $status"
        return 1
    fi
}

start_clients() {
    start_service vendor.qseecom-service || return 1

    # Retain the stock backend selection; never start an SPU replacement.
    backend=$(getprop vendor.gatekeeper.is_security_level_spu)
    if [ "$backend" = 0 ]; then
        start_service vendor.gatekeeper_default || return 1
    fi
}

listeners_ready() {
    [ "$(getprop vendor.sys.listeners.registered)" = true ]
}

modules_ready() {
    [ "$(getprop vendor.all.modules.ready)" = 1 ]
}

if [ "$1" = --wait-for-modules ]; then
    echo "CTWO security-start phase=modules_wait" > /dev/kmsg
    attempts=0
    until modules_ready; do
        if [ "$(getprop vendor.sm8635.vendor_modules.status)" = failed ]; then
            log_error "Module loader reported failure"
            exit 1
        fi
        if [ "$attempts" -ge 600 ]; then
            log_error "Timed out waiting for vendor.all.modules.ready=1"
            setprop vendor.qseecom.modules_pending 1 || log_error "Failed to defer module startup"
            exit 1
        fi
        sleep 0.1
        attempts=$((attempts + 1))
    done
    echo "CTWO security-start phase=modules_ready" > /dev/kmsg
    exit 0
fi

if [ "$1" = --start-deferred-clients ]; then
    # Recheck both properties when init executes the queued action.
    if [ "$(getprop vendor.qseecom.start_deferred)" = 1 ] && listeners_ready; then
        start_clients || exit 1
        setprop vendor.qseecom.start_deferred 0
        exit $?
    fi
    exit 0
fi

if [ "$1" = --after-module-timeout ] &&
    [ "$(getprop vendor.qseecom.modules_pending)" != 1 ]; then
    exit 0
fi

# Init continues past a failed wait. Verify the kernel character devices
# before asking init to start qseecomd.
if ! modules_ready; then
    log_error "Cannot start qseecomd before vendor modules are ready"
    exit 1
fi
for node in /dev/smcinvoke /dev/dma_heap/qcom,qseecom /dev/dma_heap/qcom,qseecom-ta; do
    if [ ! -c "$node" ]; then
        log_error "Missing kernel interface: $node"
        exit 1
    fi
done

echo "CTWO security-start phase=interfaces_ready" > /dev/kmsg

if [ "$(getprop vendor.qseecom.modules_pending)" = 1 ]; then
    if ! setprop vendor.qseecom.modules_pending 0; then
        log_error "Failed to clear pending QSEECom module startup"
        exit 1
    fi
fi
# Stock starts KeyMint at on init, without a listener-property prerequisite.
# Our modular kernel requires the checks above first. Queue KeyMint here,
# before the listener wait and late userdata mount; retain listener gating
# for the other clients. A queued start is not proof of HAL readiness.
echo "CTWO security-start phase=early_keymint" > /dev/kmsg
start_service vendor.keymint-qti || exit 1
start_service vendor.qseecomd || exit 1

# Give the stock listeners up to five seconds before starting remaining clients.
attempts=0
until listeners_ready; do
    if [ "$attempts" -ge 50 ]; then
        log_error "Timed out waiting for vendor.sys.listeners.registered=true"
        if ! setprop vendor.qseecom.start_deferred 1; then
            log_error "Failed to defer QSEECom client startup"
        fi
        exit 1
    fi
    sleep 0.1
    attempts=$((attempts + 1))
done

echo "CTWO89 startup listeners=aggregate_ready" > /dev/kmsg
start_clients
