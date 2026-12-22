#!/sbin/sh
# Local recovery tool for a single SM-N935S. No eval or shell sourcing from SD.
PATH=/sbin
export PATH
umask 077
stage=@STAGE@
fd=/proc/self/fd/$2
package=$3
sd=/external_sd
root=$sd/N935S-v2
disk=/dev/block/sda
sys=/sys/block/sda
dir=/tmp/n935-v2-$stage-$$
boot=$(cat /proc/sys/kernel/random/boot_id)
log=/dev/null
msg() { printf 'ui_print %s\nui_print\n' "$*" > "$fd"; }
stop() {
    msg "STOP $stage: $*"
    echo "STOP $stage: $*" >>"$log"
    sync
    exit 1
}
note() { msg "$*"; echo "$*" >>"$log" || stop "SD log write"; }
must() { "$@" || stop "command failed: $1"; }
readval() { cat "$1" 2>/dev/null; }
digest() (
    result=$(busybox sha256sum "$1") || exit 1
    printf '%s\n' "${result%% *}"
)
verify() {
    [ "${#2}" = 64 ] && [ "$(digest "$1")" = "$2" ] || stop "SHA256 mismatch: $1"
}
isolated() (
    test -r /proc/self/mountinfo && test -r /proc/swaps || exit 1
    for part in "$@"; do
        dev=$(cat /sys/class/block/"$part"/dev) || exit 1
        [ -n "$dev" ] || exit 1
        grep -q " $dev " /proc/self/mountinfo
        [ "$?" = 1 ] || exit 1
        used=$(ls -A /sys/class/block/"$part"/holders) || exit 1
        [ -z "$used" ] || exit 1
    done
    grep -q '/dev/block/sd' /proc/swaps
    [ "$?" = 1 ]
)
release_mounts() (
    # Normal unmount only. Refuse active users or backend mounts.
    for mp in /sdcard /data /cache /system_root /system /vendor; do
        if grep -Eq "^/dev/block/[^ ]+ $mp " /proc/mounts; then
            umount "$mp" || exit 1
        fi
    done
)
idle() {
    isolated sda16 sda17 sda18 sda19 sda20 sda21 sda22 sda23 || stop "busy: disable MTP, unmount Data Cache System Vendor"
}
radio_idle() { isolated sda3 sdd1 sda10 || stop "unmount EFS / CPEFS / RADIO"; }
power() {
    [ "$(readval /sys/class/power_supply/battery/capacity)" -ge 60 ] || stop "charge to 60%"
    [ "$(readval "$sys/ro")" = 0 ] || stop "disk read only"
}
match() (
    f=$sys/sda$1
    [ "$(readval "$f/start")" = "$3" ] && [ "$(readval "$f/size")" = "$4" ] &&
    grep -qx "PARTNAME=$2" "$f/uevent" &&
    [ "$(readlink -f "/dev/block/by-name/$2")" = "$disk$1" ] &&
    [ "$(readlink -f "/dev/block/platform/155a0000.ufs/by-name/$2")" = "$disk$1" ] &&
    [ -b "$disk$1" ]
)
stock() {
@STOCK@
}
target() {
@TARGET@
}
checksd() {
    grep -Eq '^/dev/block/mmcblk0p1 /external_sd (vfat|exfat|texfat|ext4) rw,' /proc/mounts || stop "mount writable Micro SD at /external_sd"
    [ "$(readlink -f "$sd")" = "$sd" ] || stop "invalid SD path"
    [ ! -L "$root" ] || stop "unexpected SD link"
}
identity() {
    [ "$(getprop ro.boot.bootloader)" = N935SKSU4CVG1 ] || stop "wrong bootloader"
    [ "$(getprop ro.twrp.version)" = 3.7.0_9-AJ ] || stop "requires 3.7.0_9-AJ"
    grep -Eq '(^| )androidboot.revision=17( |$)' /proc/cmdline || stop "revision"
    [ "$(readval "$sys/size")" = 124944384 ] || stop "disk size"
    [ "$(readval "$sys/queue/logical_block_size")" = 4096 ] || stop "sector"
    [ "$(readval "$sys/queue/physical_block_size")" = 16384 ] || stop "alignment"
    [ "$(readlink -f /dev/block/by-name/CPEFS)" = /dev/block/sdd1 ] &&
    [ "$(readval /sys/class/block/sdd1/size)" = 12288 ] && [ -b /dev/block/sdd1 ] || stop CPEFS
    set -- "$sys"/sda[0-9]*
    [ "$#" = 23 ] || stop "partition count"
    if stock; then state=stock
    elif target; then state=target
    else stop "unknown partition map"; fi
}
gpt() {
    case "$1" in
      stock) map=@HASHSTOCK@ ;;
      target) map=@HASHTARGET@ ;;
      *) stop GPT ;;
    esac
    must dd if="$disk" of="$dir/main" bs=4096 skip=2 count=4 2>>"$log"
    must dd if="$disk" of="$dir/backup" bs=4096 skip=15618043 count=4 2>>"$log"
    verify "$dir/main" "$map"
    verify "$dir/backup" "$map"
    "$sg" --pretend --verify "$disk" >"$dir/report" 2>&1 || stop "sgdisk verify"
    valid_report "$dir/report"
}
valid_report() {
    must cat "$1" >>"$log"
    grep -q 'No problems found' "$1" || stop "GPT diagnostics"
    if grep -Ei 'warning|corrupt|invalid|caution|error|mismatch|damaged' "$1" >/dev/null; then stop "GPT warning"; fi
}
roms() {
    set -- "$sd"/Eylem*SYSTEM*.zip
    [ "$#" = 1 ] && [ -f "$1" ] && [ ! -L "$1" ] || stop "need one original Eylem SYSTEM ZIP in SD root"
    systemzip=$1
    set -- "$sd"/Eylem*VENDOR*.zip
    [ "$#" = 1 ] && [ -f "$1" ] && [ ! -L "$1" ] || stop "need one original Eylem VENDOR ZIP in SD root"
    vendorzip=$1
    note "Checking both original ZIPs. Allow several minutes."
    verify "$systemzip" 0341d5e1d72f78a519e29d411569e744a7e0f1924a40f7ba5f584bc8c1ea94e4
    verify "$vendorzip" 5d27052f7020bf01f97aef34d753978d91cfff8a5fccc51687d8f64a39f28b9e
}
token() {
    echo "$1" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' || stop "missing or invalid session"
}
mark() {
    checksd
    [ ! -L "$1" ] && [ ! -e "$1.new" ] && [ ! -L "$1.new" ] || stop "unsafe state path"
    printf '%s\n' "$2" >"$1.new" || stop "SD write"
    sync
    must mv -f "$1.new" "$1"
    sync
    [ "$(readval "$1")" = "$2" ] || stop "state readback"
}
current() {
    id=$(readval "$root/current")
    token "$id"
    run=$root/run-$id
    [ -d "$run" ] && [ ! -L "$run" ] || stop "backup folder"
    origin=$(readval "$run/origin")
    phase=$(readval "$run/phase")
}
verify_backup() {
    note "Checking service backup and phone binding"
    checksd
    radio_idle
    for item in EFS CPEFS RADIO OMR NAD_FW NAD_REFER BOOT head tail; do
        [ ! -L "$run/$item.img" ] || stop "symlink"
        verify "$run/$item.img" "$(readval "$run/$item.sha256")"
    done
    verify /dev/block/sdd1 "$(readval "$run/CPEFS.sha256")"
    verify /dev/block/sda10 "$(readval "$run/RADIO.sha256")"
}
check_service() {
    verify "$disk"19 "$(readval "$run/OMR.sha256")"
    verify "$disk"21 "$(readval "$run/NAD_FW.sha256")"
    verify "$disk"22 "$(readval "$run/NAD_REFER.sha256")"
}
# entry
msg "N935S v2.0 step $stage"
token "$boot"
checksd
case "$package" in /external_sd/*) : ;; *) stop "Install ZIP directly from Micro SD";; esac
must mkdir -p "$root"
[ ! -L "$root/.nomedia" ] || stop "unsafe media link"
[ -e "$root/.nomedia" ] || touch "$root/.nomedia" || stop "SD write"
must mkdir "$dir"
log=$root/log-$boot-$stage-$$.txt
[ ! -L "$log" ] && [ ! -e "$log" ] || stop "log collision"
note "N935S v2.0 step $stage $(date)"
identity
note "Detected $state"
sg=$dir/sgdisk
busybox unzip -p "$package" tools/sgdisk >"$sg" || stop "extract sgdisk"
verify "$sg" @SGHASH@
must chmod 700 "$sg"
export LD_LIBRARY_PATH=/sbin
gpt "$state"
@BODY@
sync
note "PASS $stage"
exit 0
