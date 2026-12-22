partition_plan() {
    set -- --set-alignment=4
    for idx in 16 17 18 19 20 21 22 23; do set -- "$@" "--delete=$idx"; done
@ARGS@
    "$sg" --pretend "$@" --print --verify "$disk" >"$dir/plan" 2>&1 || stop "preview failed"
    valid_report "$dir/plan"
@RANGES@
    note "PREVIEW OK: SYSTEM 8500 MB, VENDOR 590 MB"
@WRITE@
}
