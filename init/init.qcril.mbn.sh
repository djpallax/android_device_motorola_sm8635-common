#!/vendor/bin/sh
# SPDX-License-Identifier: Apache-2.0

set -eu

firmware=/vendor/firmware_mnt
modem_pr="$firmware/image/modem_pr"
configs="$modem_pr/mcfg/configs"
version="$firmware/verinfo/ver_info.txt"
dest=/data/vendor/modem_config
pending="$dest/.qcril-mbn-pending"
radio=/data/vendor/radio
database=/vendor/etc/qcril_database/qcrilNr.db
support_marker="$radio/prebuilt_db_support"
support_tmp=
stage=setup

finish() {
    status=$1
    if [ "$status" -ne 0 ]; then
        message="init.qcril.mbn: $stage failed (status $status)"
        { printf '<3>%s\n' "$message" > /dev/kmsg; } 2>/dev/null ||
            printf '%s\n' "$message" >&2
    fi
    if [ -n "$support_tmp" ]; then
        rm -f "$support_tmp" || :
    fi
}
trap 'finish "$?"' EXIT

run_stage() {
    stage=$1
    shift
    "$@"
}

write_flag() {
    printf '%s' "$1" > "$2"
}

clear_legacy_mbn() {
    for dir in "$pending" "$dest/mcfg_hw" "$dest/mcfg_sw"; do
        if [ -d "$dir" ]; then
            chmod -R g+w "$dir"
        fi
    done
    rm -f "$dest/ver_info.txt" "$dest/mbn_ota.txt"
    rm -rf "$pending" "$dest/mcfg_hw" "$dest/mcfg_sw"
}

# Seed the stock NR module database before publishing radio readiness.
run_stage 'reset copy_complete' write_flag 0 "$radio/copy_complete"
run_stage 'chown copy_complete' chown radio:radio "$radio/copy_complete"
run_stage 'chmod copy_complete' chmod 0660 "$radio/copy_complete"
run_stage 'check stock qcrilNr.db' test -s "$database"
run_stage 'copy stock qcrilNr.db' cp "$database" "$radio/qcrilNr_prebuilt.db"
run_stage 'chown qcrilNr_prebuilt.db' chown radio:radio "$radio/qcrilNr_prebuilt.db"
run_stage 'chmod qcrilNr_prebuilt.db' chmod 0660 "$radio/qcrilNr_prebuilt.db"

# The existing marker belongs to radio and is read-only. Prepare its
# replacement in the same directory so readers only see the final file.
stage='create temporary prebuilt_db_support'
support_tmp=$(mktemp "$radio/.prebuilt_db_support.XXXXXX")
run_stage 'write prebuilt_db_support' write_flag 1 "$support_tmp"
run_stage 'chown prebuilt_db_support' chown radio:radio "$support_tmp"
run_stage 'chmod prebuilt_db_support' chmod 0400 "$support_tmp"
run_stage 'replace prebuilt_db_support' mv -fT "$support_tmp" "$support_marker"
support_tmp=

run_stage 'reset db_check_done' write_flag 0 "$radio/db_check_done"
run_stage 'chown db_check_done' chown radio:radio "$radio/db_check_done"
run_stage 'chmod db_check_done' chmod 0660 "$radio/db_check_done"

if [ ! -s "$version" ] || [ ! -d "$configs/mcfg_hw" ] || [ ! -d "$configs/mcfg_sw" ]; then
    # The verified CTWO 42-20-1 NON-HLOS layout has modem.mdt and modem_pr/so,
    # with no mcfg or verinfo trees. Reject missing mounts and partial legacy layouts.
    if [ ! -s "$firmware/image/modem.mdt" ] ||
        [ ! -s "$modem_pr/so/1143_0_0.mbn" ] || [ ! -s "$modem_pr/so/670_0_0.mbn" ] ||
        [ -e "$modem_pr/mcfg" ] || [ -e "$firmware/verinfo" ]; then
        stage='validate modem firmware layout: unsupported layout'
        exit 1
    fi
    run_stage 'clear legacy MBN files' clear_legacy_mbn
elif [ ! -d "$dest/mcfg_hw" ] || [ ! -d "$dest/mcfg_sw" ] ||
    [ ! -s "$dest/ver_info.txt" ] || [ "$(cat "$version")" != "$(cat "$dest/ver_info.txt")" ]; then
    if [ -d "$pending" ]; then
        run_stage 'prepare stale MBN staging directory' chmod -R g+w "$pending"
        run_stage 'remove stale MBN staging directory' rm -rf "$pending"
    fi
    run_stage 'create MBN staging directory' mkdir "$pending"
    run_stage 'stage modem MBN configs' cp -dR --preserve=m "$configs/mcfg_hw" "$configs/mcfg_sw" "$pending/"
    if [ -f "$modem_pr/mbn_ota.txt" ]; then
        run_stage 'stage mbn_ota.txt' cp -d --preserve=m "$modem_pr/mbn_ota.txt" "$pending/"
    fi
    run_stage 'stage ver_info.txt' cp -d --preserve=m "$version" "$pending/"
    run_stage 'chown staged MBN files' chown -hR radio:root "$pending"/*

    # Publish the version marker last so an interrupted copy is retried.
    run_stage 'remove old MBN markers' rm -f "$dest/ver_info.txt" "$dest/mbn_ota.txt"
    for dir in "$dest/mcfg_hw" "$dest/mcfg_sw"; do
        if [ -d "$dir" ]; then
            run_stage "prepare old ${dir##*/} directory" chmod -R g+w "$dir"
        fi
    done
    run_stage 'remove old MBN configs' rm -rf "$dest/mcfg_hw" "$dest/mcfg_sw"
    run_stage 'install staged MBN configs' mv "$pending/mcfg_hw" "$pending/mcfg_sw" "$dest/"
    if [ -f "$pending/mbn_ota.txt" ]; then
        run_stage 'install mbn_ota.txt' mv "$pending/mbn_ota.txt" "$dest/"
    fi
    run_stage 'install ver_info.txt' mv "$pending/ver_info.txt" "$dest/"
    run_stage 'remove empty MBN staging directory' rmdir "$pending"
fi

# CTWO's slot triggers watch the property. Publish it only after the file is ready.
run_stage 'mark copy_complete' write_flag 1 "$radio/copy_complete"
stage='publish ro.vendor.ril.mbn_copy_completed'
setprop ro.vendor.ril.mbn_copy_completed 1 || {
    status=$?
    write_flag 0 "$radio/copy_complete" || :
    exit "$status"
}
