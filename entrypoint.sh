#!/bin/bash

set -e

source /opt/ros/"$DOCKER_BUILD_ROS_DISTRO"/setup.bash

echo "Provided arguments: $@"

# Start in the user's home directory when available.
if [ -n "$HOME" ] && [ -d "$HOME" ]; then
  cd "$HOME"
fi

exec "$@"
