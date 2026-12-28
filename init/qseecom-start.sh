#!/vendor/bin/sh
# SPDX-License-Identifier: Apache-2.0

export PATH=/vendor/bin
trace_enabled=0
if [ "$1" = --trace ]; then
    trace_enabled=1
    shift
fi

log_error() {
    echo "qseecom-start: $*" > /dev/kmsg
}

trace_status() {
    if [ "$trace_enabled" = 1 ]; then
        setprop vendor.sm8635.qseecom.status "$1" || :
    fi
}

start_service() {
    if setprop ctl.start "$1"; then
        return 0
    else
        status=$?
        trace_status "start-failed:$1:$status"
        log_error "Failed to start $1: $status"
        return 1
    fi
}

start_clients() {
    start_service vendor.qseecom-service &&
        start_service vendor.keymint-qti || return 1

    # Retain the stock backend selection; never start an SPU replacement.
    backend=$(getprop vendor.gatekeeper.is_security_level_spu)
    if [ "$backend" = 0 ]; then
        start_service vendor.gatekeeper_default || return 1
    fi
    trace_status "clients-requested:gatekeeper-spu=${backend:-unset}"
}

listeners_ready() {
    [ "$(getprop vendor.sys.listeners.registered)" = true ]
}

modules_ready() {
    [ "$(getprop vendor.all.modules.ready)" = 1 ]
}

if [ "$1" = --wait-for-modules ]; then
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
    exit 0
fi

if [ "$1" = --start-deferred-clients ]; then
    # Recheck both properties when init executes the queued action.
    if [ "$(getprop vendor.qseecom.start_deferred)" = 1 ] && listeners_ready; then
        trace_status deferred-listeners-ready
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
    trace_status modules-not-ready
    exit 1
fi
for node in /dev/smcinvoke /dev/dma_heap/qcom,qseecom /dev/dma_heap/qcom,qseecom-ta; do
    if [ ! -c "$node" ]; then
        trace_status "missing-node:$node"
        log_error "Missing kernel interface: $node"
        exit 1
    fi
done

if [ "$(getprop vendor.qseecom.modules_pending)" = 1 ]; then
    if ! setprop vendor.qseecom.modules_pending 0; then
        trace_status module-defer-clear-failed
        exit 1
    fi
fi
trace_status nodes-ready
start_service vendor.qseecomd || exit 1
if [ "$trace_enabled" = 1 ]; then
    daemon_at_start=$(getprop init.svc.vendor.qseecomd)
    trace_status "daemon-start-requested:${daemon_at_start:-unset}"
fi

# Give the stock listeners up to five seconds before starting TEE clients.
attempts=0
until listeners_ready; do
    if [ "$attempts" -ge 50 ]; then
        log_error "Timed out waiting for vendor.sys.listeners.registered=true"
        if ! setprop vendor.qseecom.start_deferred 1; then
            log_error "Failed to defer QSEECom client startup"
            trace_status "listener-timeout-defer-failed:initial=${daemon_at_start:-unset}"
        else
            trace_status "listener-timeout-deferred:initial=${daemon_at_start:-unset}"
        fi
        exit 1
    fi
    sleep 0.1
    attempts=$((attempts + 1))
done

trace_status listeners-ready
start_clients
