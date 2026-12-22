@PLAN@
[ "$state" = stock ] || stop "already TARGET - never repartition again"
current
[ "$origin" = stock ] && [ "$phase" = checked ] && [ "$id" = "$boot" ] || stop "run 01 first in this boot"
verify_backup
check_service
release_mounts || stop "disable MTP and unmount Data / Cache"
idle
power
note "ERASE internal storage. Do not disconnect."
partition_plan
sync
gpt target
note "GPT verified. Reboot RECOVERY only. Then 03."
