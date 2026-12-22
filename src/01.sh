save_part() {
    note "Saving $1"
    must dd if="$2" of="$run/$1.img" bs=4096 2>>"$log"
    [ "$(stat -c %s "$run/$1.img")" = "$3" ] || stop "short backup $1"
    sync
    sum=$(digest "$2") || stop "read $1"
    verify "$run/$1.img" "$sum"
    printf '%s\n' "$sum" >"$run/$1.sha256" || stop "SD write"
}
save_gpt() {
    must dd if="$disk" of="$run/$1.img" bs=4096 skip="$2" count=64 2>>"$log"
    must dd if="$disk" of="$dir/copy" bs=4096 skip="$2" count=64 2>>"$log"
    [ "$(stat -c %s "$dir/copy")" = 262144 ] || stop "short GPT"
    sum=$(digest "$dir/copy") || stop "GPT digest"
    verify "$run/$1.img" "$sum"
    printf '%s\n' "$sum" >"$run/$1.sha256" || stop "SD write"
}
@PLAN@
if [ -e "$root/current" ]; then
    current
    case "$phase" in
      checked|done) : ;;
      moving) stop "GPT transition pending. If target after reboot use 03" ;;
      prepared|installing) stop "pending install: check logs before step 04" ;;
      *) stop "previous run incomplete. Check logs" ;;
    esac
fi
power
radio_idle
roms
extract_installers
space=$(df -k "$sd" | awk 'END {print $(NF-2)}')
[ "$space" -ge 307200 ] || stop "need at least 300 MiB free on SD"
run=$root/run-$boot
[ ! -e "$run" ] || stop "backup exists this boot. Use next step or reboot recovery"
must mkdir "$run"
save_part EFS /dev/block/sda3 20971520
save_part CPEFS /dev/block/sdd1 6291456
save_part RADIO /dev/block/sda10 44040192
save_part BOOT /dev/block/sda7 41943040
save_part OMR /dev/block/sda19 10485760
save_part NAD_FW /dev/block/sda21 20971520
save_part NAD_REFER /dev/block/sda22 1048576
save_part CP_DEBUG /dev/block/sda20 5242880
if [ "$state" = stock ]; then save_part HIDDEN /dev/block/sda18 10485760; fi
save_gpt head 0
save_gpt tail 15617984
sync
verify_backup
check_service
if [ "$state" = stock ]; then partition_plan; fi
mark "$run/origin" "$state"
mark "$run/phase" checked
mark "$root/current" "$boot"
note "Backup OK. Personal files NOT included. Safe to stop."
if [ "$state" = stock ]; then note "STOCK: next 02 ERASE in same recovery session"
else note "TARGET: skip 02. For clean reinstall only use 03 ERASE now"; fi
