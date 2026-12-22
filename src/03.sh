[ "$state" = target ] || stop "stock layout needs 02"
current
case "$origin/$phase" in
  stock/moving) [ "$boot" != "$id" ] || stop "reboot recovery after 02" ;;
  target/checked) [ "$boot" = "$id" ] || stop "run 01 this boot" ;;
  *) stop "no fresh authorization. Check SD log" ;;
esac
for cmd in mkfs.f2fs mke2fs blkid; do command -v "$cmd" >/dev/null || stop "$cmd missing"; done
power
release_mounts || stop "disable MTP and unmount Data / Cache"
idle
verify_backup
if [ "$origin" = stock ]; then
    for item in OMR NAD_FW NAD_REFER; do
        must cp "$run/$item.img" "$dir/$item.img"
        verify "$dir/$item.img" "$(readval "$run/$item.sha256")"
    done
    [ "$(stat -c %s "$dir/OMR.img")" = 10485760 ] &&
    [ "$(stat -c %s "$dir/NAD_FW.img")" = 20971520 ] &&
    [ "$(stat -c %s "$dir/NAD_REFER.img")" = 1048576 ] || stop "service size"
else check_service; fi
mark "$run/phase" formatting
idle
if [ "$origin" = stock ]; then
    note "Restoring OMR and NAD only"
    must dd if="$dir/OMR.img" of=/dev/block/sda19 bs=4096 2>>"$log"
    must dd if="$dir/NAD_FW.img" of=/dev/block/sda21 bs=4096 2>>"$log"
    must dd if="$dir/NAD_REFER.img" of=/dev/block/sda22 bs=4096 2>>"$log"
    sync
fi
check_service
format_ext() {
    idle
    note "Creating ext4 on sda$1"
    mke2fs -t ext4 -F "$disk$1" >>"$log" 2>&1 || stop "ext4 sda$1"
    sync
    blkid "$disk$1" | grep -q 'TYPE="ext4"' || stop "verify sda$1"
}
format_ext 16
format_ext 18
format_ext 17
format_ext 20
idle
note "Creating F2FS on USERDATA"
mkfs.f2fs /dev/block/sda23 >>"$log" 2>&1 || stop "mkfs.f2fs"
sync
blkid /dev/block/sda23 | grep -q 'TYPE="f2fs"' || stop "verify USERDATA"
for part in 16 17 18 20; do
    grep -qx "Creating ext4 on sda$part" "$log" && blkid "$disk$part" | grep -q 'TYPE="ext4"' || stop "final sda$part"
done
check_service
mark "$run/format-boot" "$boot"
mark "$run/phase" prepared
note "Reboot RECOVERY only. Then install 04."
