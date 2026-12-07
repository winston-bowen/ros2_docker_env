# ros2_docker_env

A ROS 2 development container: Ubuntu with ROS 2 (Jazzy or Humble), Gazebo,
nav2 and ros2_control, build tools, and a non-root user with sudo. It is
built for desktops (x86_64, with Gazebo and RViz on the host's display) and
for the Raspberry Pi (arm64, without Gazebo).

## What is in the image

- **ROS 2**: `osrf/ros:<distro>-desktop-full` on the desktop; `ros:<distro>`
  plus `ros-<distro>-desktop` on the Raspberry Pi and the Jetson.
- **ROS packages**: ros2_control and ros2_controllers, nav2, robot_localization,
  twist_mux, joy and joy_teleop, key_teleop, xacro, rplidar_ros, PlotJuggler,
  Cyclone DDS, camera_ros, stereo_image_proc and the compressed image
  transports, MoveIt 2 (with its perception, setup assistant, pick_ik and moveit_py), laser_filters,
  RTAB-Map's odometry, SLAM and sync nodes, depth_image_proc,
  and the ros-dev-tools. On the desktop also Gazebo (`ros_gz`,
  `gz_ros2_control`). On the Raspberry Pi, camera_ros is built in
  `/opt/camera_ws` with Raspberry Pi's own libcamera, which its cameras need
  (the ROS repos' libcamera is upstream's). On the Jetson,
  camera_ros comes from the ROS repos, for USB cameras.
- **Python**: transforms3d, websockets.
- **Build tools**: build-essential, gcc/g++ 11, ninja, gdb and gdbserver, MinGW,
  and the latest CMake (from pip, in `/opt/cmake-env`). On the desktop also the
  multilib compilers and the armhf cross-compiler.
- **Everyday tools**: git, vim, nano, htop, tree, curl, wget, jq, ripgrep,
  joystick tools, hstr and bash completion.
- **Node.js 22** with the Copilot, Claude Code, Gemini and Codex CLIs, installed
  where the user can update them without sudo.
- **A user** `ros` (UID and GID 1000, passwordless sudo, in the video group for
  cameras) whose shell sources ROS on start.

## Build

Desktop:

    docker build --build-arg DOCKER_BUILD_ROS_DISTRO=jazzy -t ros2_docker_env:desktop_jazzy .
    docker build --build-arg DOCKER_BUILD_ROS_DISTRO=humble -t ros2_docker_env:desktop_humble .

Raspberry Pi, built on the Pi:

    docker build --build-arg DOCKER_BUILD_ROS_DISTRO=jazzy --build-arg DOCKER_BUILD_VARIANT=rpi -t ros2_docker_env:rpi_jazzy .

Jetson (JetPack 7), built on the Jetson: the Raspberry Pi's arm64 ROS, with
camera_ros from the ROS repos for USB cameras instead of the Raspberry Pi's own
camera stack. It has the GPU stack JetPack 7.2 has, from JetPack's apt repository: the CUDA 13.2
toolkit, cuDNN 9.20 and TensorRT 10.16 (the JetPack 7.2.1 versions). It also has what the HP60C depth camera's
ascamera driver builds against.

    docker build --build-arg DOCKER_BUILD_ROS_DISTRO=jazzy --build-arg DOCKER_BUILD_VARIANT=jetson -t ros2_docker_env:jetson_jazzy .

Jetson on NVIDIA's CUDA image (JetPack 7), built on the Jetson: the same, but on
`nvcr.io/nvidia/cuda:13.2.1-cudnn-devel-ubuntu24.04` (CUDA and cuDNN from NVIDIA's
image, TensorRT from JetPack's repository, ROS 2 installed on top). NVIDIA
publishes no JetPack 7 container (`l4t-jetpack` ends at JetPack 6) and points
JetPack 7 users to its CUDA images.

    docker build --build-arg DOCKER_BUILD_ROS_DISTRO=jazzy --build-arg DOCKER_BUILD_VARIANT=jetpack -t ros2_docker_env:jetpack_jazzy .

Either needs NVIDIA's runtime to reach the GPU: run it with
`--runtime nvidia --gpus all` (the NVIDIA Container Toolkit comes with JetPack).

Raspberry Pi, cross-built on an x86_64 Linux host:

    # register the arm64 QEMU interpreter (again after a reboot if it does not persist)
    docker run --privileged --rm tonistiigi/binfmt --install arm64
    # check that the builder lists linux/arm64
    docker buildx inspect --bootstrap

    docker build --platform linux/arm64 \
      --build-arg DOCKER_BUILD_ROS_DISTRO=jazzy \
      --build-arg DOCKER_BUILD_VARIANT=rpi \
      -t ros2_docker_env:rpi_jazzy .

`USERNAME`, `USER_UID` and `USER_GID` are build arguments too; set the UID and
GID to your own (`id -u`, `id -g`) so files in mounted folders keep your
ownership.

## Run

With the host's display and GPU, and a folder of your code mounted:

    xhost +local:docker
    docker run -it --name ros2_dev \
      --net=host --ipc=host \
      -e DISPLAY="$DISPLAY" -v /tmp/.X11-unix:/tmp/.X11-unix \
      --device /dev/dri \
      --group-add video --group-add "$(getent group render | cut -d: -f3)" \
      -v "$HOME/code:/home/ros/code" \
      ros2_docker_env:desktop_jazzy bash

- `--net=host` lets ROS 2 nodes find others on the host and the network;
  `--ipc=host` gives DDS the host's shared memory.
- `--device /dev/dri` and the two groups give Gazebo and RViz the GPU through
  Mesa (Intel and AMD). Inside the container `ls -l /dev/dri` should list
  `card*` and `renderD*`. Without them Gazebo and RViz render in software
  ("MESA: error: Failed to query drm device"), which is far slower: a
  simulation with cameras can drop to a few percent of real time.
- On the Raspberry Pi, its cameras need the devices and udev's database:
  `-v /dev:/dev --device-cgroup-rule='c *:* rmw' -v /run/udev:/run/udev:ro`.
  libcamera only uses cameras that udev has set up.
- An NVIDIA GPU needs the NVIDIA Container Toolkit on the host and
  `--gpus all -e NVIDIA_DRIVER_CAPABILITIES=all`; that is not covered here yet.
- To keep settings across containers, mount them too, for example a folder for
  `/home/ros/.claude` or a file for `/home/ros/.bash_history`.

Later sessions: `docker start -ai ros2_dev`, or a second shell with
`docker exec -it ros2_dev bash`.

## License

[MIT](LICENSE)
