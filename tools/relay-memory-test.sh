#!/bin/bash
# Does the relay leak memory? Opens and closes the camera through the loopback
# device again and again, and prints the relay's own memory (RssAnon + VmSwap,
# so swapping does not hide it) after each cycle.
#
# A leak keeps growing by about the same amount per cycle; a plateau is only
# memory the relay holds on to. The last lines compare the two halves of the run.
#
# Uses the camera (its LED blinks) for about 10 s per cycle. Close every app
# that uses it first. Nothing is recorded, and root is not needed.
#
# Usage: relay-memory-test.sh [cycles, default 20] [frames per cycle, default 60]
#   SETTLE=<s>       wait after each close, default 4
#   LABEL=<name>     loopback device, default "Virtual Camera"
#   UNIT=<service>   default v4l2-relayd@sc200pc.service
set -euo pipefail

cycles=${1:-20}
frames=${2:-60}
SETTLE=${SETTLE:-4}
LABEL=${LABEL:-Virtual Camera}
UNIT=${UNIT:-v4l2-relayd@sc200pc.service}

if ! [[ $cycles =~ ^[1-9][0-9]*$ && $frames =~ ^[1-9][0-9]*$ ]]; then
    echo "Usage: $0 [cycles] [frames per cycle]" >&2
    exit 1
fi

name=$(grep -lxF -m1 "$LABEL" /sys/devices/virtual/video4linux/*/name | head -n1) || true
if [[ -z $name ]]; then
    echo "No loopback device called \"$LABEL\"." >&2
    exit 1
fi
device=/dev/$(basename "$(dirname "$name")")

pid=$(systemctl show -P MainPID "$UNIT")
if [[ $pid == 0 ]]; then
    echo "$UNIT is not running." >&2
    exit 1
fi

memory() {  # prints "RssAnon VmSwap sum" in kB
    awk '/^RssAnon:/ { r = $2 } /^VmSwap:/ { s = $2 } END { print r, s, r + s }' \
        "/proc/$pid/status"
}

samples=()
sample() {  # cycle
    local rss swap sum last
    if [[ $(systemctl show -P MainPID "$UNIT") != "$pid" ]]; then
        echo "The relay restarted during the test; the numbers are not comparable." >&2
        exit 1
    fi
    read -r rss swap sum < <(memory)
    last=$sum
    [[ ${#samples[@]} == 0 ]] || last=${samples[-1]}
    printf '%5s %10s %10s %10s %+10d\n' "$1" "$rss" "$swap" "$sum" $((sum - last))
    samples+=("$sum")
}

echo "$UNIT, PID $pid, $device, $cycles cycles of $frames frames"
printf '%5s %10s %10s %10s %10s\n' cycle RssAnon VmSwap "sum (kB)" change
sample 0
for ((i = 1; i <= cycles; i++)); do
    # v4l2-ctl exits 0 even when streaming could not start, so count the "<" it
    # prints for each frame.
    got=$({ timeout 30 v4l2-ctl -d "$device" --stream-mmap --stream-count="$frames" \
        2>&1 || true; } | tr -cd '<' | wc -c)
    if ((got < frames)); then
        echo "Cycle $i got $got of $frames frames in 30 s: is the camera in use or failing?" >&2
        echo "See: journalctl -u $UNIT" >&2
        exit 1
    fi
    sleep "$SETTLE"
    sample "$i"
done

# The first cycle loads libraries and tuning, so growth is counted from there.
if ((cycles < 5)); then
    echo "Too few cycles to tell a leak from a plateau."
    exit
fi
half=$(((cycles + 1) / 2))
echo
echo "Average growth per cycle:"
echo "  cycles 1 to $half: $(((samples[half] - samples[1]) / (half - 1))) kB"
echo "  cycles $half to $cycles: $(((samples[cycles] - samples[half]) / (cycles - half))) kB"
echo "Similar numbers mean a leak; a second number near zero means a plateau."
