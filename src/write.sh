gpt stock
    idle
    power
    mark "$run/phase" moving
    note "Writing GPT once"
    "$sg" "$@" "$disk" >>"$log" 2>&1 || stop "GPT result uncertain. Do NOT repeat. Inspect SD log."
    sync
