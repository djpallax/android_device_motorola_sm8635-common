#!/vendor/bin/sh
# SPDX-License-Identifier: Apache-2.0

export PATH=/vendor/bin

case "$1" in
    gki)
        directory=/system_dlkm/lib/modules
        status_prop=vendor.sm8635.gki_modules.status
        ;;
    vendor)
        directory=/vendor_dlkm/lib/modules
        [ -r "$directory/modules.load" ] || directory=/vendor/lib/modules
        status_prop=vendor.sm8635.vendor_modules.status
        audio=legacy
        [ "$(getprop ro.boot.audio)" != audioreach ] || audio=ar
        ;;
    *) exit 1 ;;
esac

fail() {
    echo "sm8635-module-loader: $*" > /dev/kmsg
    setprop "$status_prop" failed
    exit 1
}

wait_for_jobs() {
    for job in $jobs; do
        if wait "${job%%:*}"; then
            continue
        else
            status=$?
            echo "sm8635-module-loader: wait for ${job#*:} returned $status" > /dev/kmsg
            failed=1
        fi
    done
    jobs=
    job_count=0
}

setprop "$status_prop" loading || fail "cannot publish loading status"
[ -r "$directory/modules.load" ] || fail "missing $directory/modules.load"

# Keep the first request serial and the rest parallel, as in the stock loaders.
seen=' '
jobs=
job_count=0
first=1
failed=0
while read -r module rest || [ -n "$module" ]; do
    case "$module" in ''|\#*) continue ;; esac
    case "$seen" in *" $module "*) continue ;; esac
    seen="$seen$module "
    if [ "$1" = vendor ] && [ -r "$directory/modules.audio.$audio.blocklist" ]; then
        name=$(printf '%s' "${module%.ko}" | tr '-' '_')
        if tr '-' '_' < "$directory/modules.audio.$audio.blocklist" |
            grep -Fqx "blocklist $name"; then
            continue
        fi
    fi
    if [ "$first" = 1 ]; then
        first=0
        /vendor/bin/modprobe -b -s -d "$directory" -a "$module" ||
            fail "bootstrap module $module failed"
    else
        /vendor/bin/modprobe -b -d "$directory" -a "$module" &
        jobs="$jobs $!:$module"
        job_count=$((job_count + 1))
        # mksh can discard completed job statuses once its retained job table fills.
        [ "$job_count" -lt 16 ] || wait_for_jobs
    fi
done < "$directory/modules.load"

wait_for_jobs
[ "$first" = 0 ] || fail "$1 module list is empty"
# QSEECom checks its own device nodes. An optional driver must not stop boot.
[ "$failed" = 0 ] ||
    echo "sm8635-module-loader: continuing with failed $1 modules" > /dev/kmsg

if [ "$1" = vendor ]; then
    [ "$(getprop vendor.sm8635.gki_modules.status)" = ready ] ||
        fail "GKI module load did not complete successfully"
    setprop vendor.all.modules.ready 1 || fail "cannot publish vendor module readiness"
fi
setprop "$status_prop" ready || fail "cannot publish ready status"
