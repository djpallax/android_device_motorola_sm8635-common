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
printf '0' > "$radio/copy_complete"
chown radio:radio "$radio/copy_complete"
chmod 0660 "$radio/copy_complete"
[ -s "$database" ]
cp "$database" "$radio/qcrilNr_prebuilt.db"
chown radio:radio "$radio/qcrilNr_prebuilt.db"
chmod 0660 "$radio/qcrilNr_prebuilt.db"
printf '1' > "$radio/prebuilt_db_support"
chown radio:radio "$radio/prebuilt_db_support"
chmod 0400 "$radio/prebuilt_db_support"
printf '0' > "$radio/db_check_done"
chown radio:radio "$radio/db_check_done"
chmod 0660 "$radio/db_check_done"

if [ ! -s "$version" ] || [ ! -d "$configs/mcfg_hw" ] || [ ! -d "$configs/mcfg_sw" ]; then
    # The verified CTWO 42-20-1 NON-HLOS layout has modem.mdt and modem_pr/so,
    # with no mcfg or verinfo trees. Reject missing mounts and partial legacy layouts.
    if [ ! -s "$firmware/image/modem.mdt" ] ||
        [ ! -s "$modem_pr/so/1143_0_0.mbn" ] || [ ! -s "$modem_pr/so/670_0_0.mbn" ] ||
        [ -e "$modem_pr/mcfg" ] || [ -e "$firmware/verinfo" ]; then
        echo "init.qcril.mbn: unsupported modem firmware layout" > /dev/kmsg
        exit 1
    fi
    clear_legacy_mbn
elif [ ! -d "$dest/mcfg_hw" ] || [ ! -d "$dest/mcfg_sw" ] ||
    [ ! -s "$dest/ver_info.txt" ] || [ "$(cat "$version")" != "$(cat "$dest/ver_info.txt")" ]; then
    if [ -d "$pending" ]; then
        chmod -R g+w "$pending"
        rm -rf "$pending"
    fi
    mkdir "$pending"
    cp -dR --preserve=m "$configs/mcfg_hw" "$configs/mcfg_sw" "$pending/"
    if [ -f "$modem_pr/mbn_ota.txt" ]; then
        cp -d --preserve=m "$modem_pr/mbn_ota.txt" "$pending/"
    fi
    cp -d --preserve=m "$version" "$pending/"
    chown -hR radio:root "$pending"/*

    # Publish the version marker last so an interrupted copy is retried.
    rm -f "$dest/ver_info.txt" "$dest/mbn_ota.txt"
    for dir in "$dest/mcfg_hw" "$dest/mcfg_sw"; do
        if [ -d "$dir" ]; then
            chmod -R g+w "$dir"
        fi
    done
    rm -rf "$dest/mcfg_hw" "$dest/mcfg_sw"
    mv "$pending/mcfg_hw" "$pending/mcfg_sw" "$dest/"
    if [ -f "$pending/mbn_ota.txt" ]; then
        mv "$pending/mbn_ota.txt" "$dest/"
    fi
    mv "$pending/ver_info.txt" "$dest/"
    rmdir "$pending"
fi

# CTWO's slot triggers watch the property. Publish it only after the file is ready.
printf '1' > "$radio/copy_complete"
setprop ro.vendor.ril.mbn_copy_completed 1
