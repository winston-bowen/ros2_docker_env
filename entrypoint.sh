#!/bin/bash

set -e

source /opt/ros/"$DOCKER_BUILD_ROS_DISTRO"/setup.bash
# camera_ros with Raspberry Pi's libcamera, in the Raspberry Pi image
if [ -f /opt/camera_ws/install/setup.bash ]; then source /opt/camera_ws/install/setup.bash; fi

echo "Provided arguments: $@"

# Start in the user's home directory when available.
if [ -n "$HOME" ] && [ -d "$HOME" ]; then
  cd "$HOME"
fi

exec "$@"
