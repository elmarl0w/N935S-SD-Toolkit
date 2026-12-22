[ "$state" = target ] || stop "requires target"
current
[ "$phase" = prepared ] || stop "requires successful step 03"
prev=$(readval "$run/format-boot")
token "$prev"
[ "$prev" != "$boot" ] || stop "reboot recovery before 04"
power
verify_backup
check_service
isolated sda16 sda18 sda7 || stop "unmount SYSTEM VENDOR BOOT"
grep -Eq '^/dev/block/[^ ]+ /data f2fs rw,' /proc/mounts || stop "mount Data F2FS"
grep -Eq '^/dev/block/[^ ]+ /cache ext4 rw,' /proc/mounts || stop "mount Cache ext4"
grep -q " $(cat /sys/class/block/sda23/dev) / /data " /proc/self/mountinfo || stop "Data mapping"
grep -q " $(cat /sys/class/block/sda17/dev) / /cache " /proc/self/mountinfo || stop "Cache mapping"
roms
extract_installers
core=/tmp/installer-core
[ ! -e "$core" ] || stop "reboot recovery and retry 04"
must mkdir "$core"
must mkdir -p /vendor /system /efs
/sbin/sh "$dir/model.sh" >>"$log" 2>&1
[ "$?" = 1 ] && grep -qx 'device_id=N935' "$core/compatible.prop" && grep -qx 'device_id_alt=gnfe' "$core/compatible.prop" || stop "model check"
printf 'sound=1\nanim=lowend\n' > "$core/mods.prop" || stop preset
printf '1=1\n2=1\n3=1\n4=1\n6=1\n' > "$core/samsung_apps.prop" || stop preset
echo '3=1' >"$core/google_apps.prop" || stop preset
echo 'kernelmgr=1' >"$core/kernel.prop" || stop preset
echo 'blurs=2' >"$core/ui.prop" || stop preset
echo 'Boot_Animation=1' >"$core/bootanimation.prop" || stop preset
echo 'wallpaper_res=2' >"$core/wallpaper.prop" || stop preset
power
isolated sda16 sda18 sda7 || stop "busy"
mark "$run/phase" installing
install_one() {
    note "$1: installing. Wait several minutes. Do not reboot."
    result=$run/$1-$boot.txt
    [ ! -e "$result" ] && [ ! -L "$result" ] || stop "log exists"
    "$2" 3 1 "$3" >"$result" 2>&1 || stop "$1 failed. See SD log"
    sync
    grep -Fq "wrote $4 blocks; expected $4" "$result" || stop "$1 incomplete"
    grep -Fq 'script succeeded' "$result" || stop "$1 status"
    note "$1: $4 blocks OK"
}
install_one SYSTEM "$dir/sysup" "$systemzip" 1559805
isolated sda16 sda18 sda7 || stop "unexpected mount"
install_one VENDOR "$dir/venup" "$vendorzip" 114381
note "Checking BOOT, SYSTEM and VENDOR"
isolated sda16 sda18 sda7 || stop "filesystems still mounted"
must dd if=/dev/block/sda7 of="$dir/bootchunk" bs=4096 count=9330 2>>"$log"
head -c 38213648 "$dir/bootchunk" >"$dir/kernel" || stop "BOOT read"
verify "$dir/kernel" 06563fbf49f6dc3d93ff7fbba5bd1307fe827097fa3d6143fcac3b9c23b2163e
resize_checked() {
    isolated "sda$1" || stop "mounted sda$1"
    e2fsck -fn "$disk$1" >>"$log" 2>&1 || stop "check sda$1"
    e2fsck -fp "$disk$1" >>"$log" 2>&1
    [ "$?" -le 1 ] || stop "prep sda$1"
    resize2fs "$disk$1" >>"$log" 2>&1 || stop "resize sda$1"
    e2fsck -fn "$disk$1" >>"$log" 2>&1 || stop "postcheck sda$1"
    must dd if="$disk$1" of="$dir/super" bs=4096 count=1 2>>"$log"
    [ "$(hexdump -s 1028 -n 4 -e '1/4 "%u"' "$dir/super")" = "$2" ] || stop "filesystem size sda$1"
}
resize_checked 16 2075196
resize_checked 18 144044
inspect() (
    must mkdir "$dir/inspect"
    trap 'umount "$dir/inspect" 2>/dev/null || :' EXIT
    mount -t ext4 -o ro,noload /dev/block/sda16 "$dir/inspect" || exit 1
    test -f "$dir/inspect/system/bin/init" && grep -Fq 'S908BXXSNGZD7-Eylem-ROM-B-V1.0' "$dir/inspect/system/build.prop" || exit 1
    umount "$dir/inspect" || exit 1
    mount -t ext4 -o ro,noload /dev/block/sda18 "$dir/inspect" || exit 1
    test -s "$dir/inspect/etc/fstab.samsungexynos8890" && test -s "$dir/inspect/overlay/framework-res__auto_generated_rro_vendor.apk" || exit 1
    umount "$dir/inspect" || exit 1
    trap - EXIT
)
inspect || stop "build or gnfe overlay"
check_service
verify_backup
gpt target
mark "$run/phase" done
note "EylemROM B v1 installed. Reboot System."
