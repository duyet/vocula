#!/bin/bash
# Wait until the machine is mostly idle. A simulator's first boot starts hundreds of services, and
# until they are done an app gets no time to draw and Xcode may not find the device.
for _ in $(seq 60); do
  idle=$(top -l 2 -s 5 -n 0 | awk '/^CPU usage/ {print int($7)}' | tail -1)
  ((idle >= 50)) && exit
  sleep 5
done
echo "The machine is still busy after ten minutes"
exit 1
