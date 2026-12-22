extract_installers() {
    note "Checking Android installers"
    busybox unzip -p "$systemzip" META-INF/com/google/android/update-binary >"$dir/sysup" || stop "extract SYSTEM installer"
    verify "$dir/sysup" 52e3623af395fc18db99a5a9b866da35c5b9de9417120faf3c41658014b19270
    busybox unzip -p "$vendorzip" META-INF/com/google/android/installer-binary >"$dir/venup" || stop "extract VENDOR installer"
    verify "$dir/venup" 5a2706c9825558f91f45b4db5dc0cd9a82971128cadfad7cceed6153eb5d1d45
    busybox unzip -p "$vendorzip" META-INF/com/google/android/installer-core/tools/device_check.sh >"$dir/model.sh" || stop "extract model check"
    verify "$dir/model.sh" e1fdf8f6b25e2bb258ffe4d4deb360e3e367e2f4a24e7f12eb27e1eea1bb3674
    must chmod 700 "$dir/sysup" "$dir/venup"
}
