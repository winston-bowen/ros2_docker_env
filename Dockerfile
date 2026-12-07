ARG DOCKER_BUILD_ROS_DISTRO="configure_ros_distro_here"
ARG DOCKER_BUILD_VARIANT="desktop"

FROM osrf/ros:$DOCKER_BUILD_ROS_DISTRO-desktop-full AS desktop_base

FROM ros:$DOCKER_BUILD_ROS_DISTRO AS rpi_base

ARG DOCKER_BUILD_ROS_DISTRO
RUN apt-get update \
    && apt-get upgrade -y \
    && apt-get install -y ros-$DOCKER_BUILD_ROS_DISTRO-desktop \
    && rm -rf /var/lib/apt/lists/*

# The Jetson (JetPack 7, Ubuntu 24.04): the Raspberry Pi's arm64 ROS, without the
# Raspberry Pi's own camera stack; CUDA, cuDNN and TensorRT come from JetPack's
# apt repository below
FROM rpi_base AS jetson_base

# The Jetson on NVIDIA's own CUDA image: NVIDIA publishes no JetPack 7 container
# (l4t-jetpack ends at JetPack 6) and points JetPack 7 users to its CUDA images,
# which run on the Jetson since JetPack 7.2 gave Orin the same (SBSA) driver as
# NVIDIA's arm64 servers. CUDA 13.2 to match JetPack 7.2 (13.2.1 is the newest
# 13.2 published for arm64), with cuDNN; ROS 2 installed as the ROS images do.
FROM nvcr.io/nvidia/cuda:13.2.1-cudnn-devel-ubuntu24.04 AS jetpack_base

ARG DOCKER_BUILD_ROS_DISTRO
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8 ROS_DISTRO=$DOCKER_BUILD_ROS_DISTRO
RUN apt-get update \
    && apt-get install -y curl gnupg2 lsb-release software-properties-common locales tzdata \
    && add-apt-repository -y universe \
    && ros_apt_source_version="$(curl -s https://api.github.com/repos/ros-infrastructure/ros-apt-source/releases/latest | grep -F tag_name | awk -F'"' '{print $4}')" \
    && curl -L -o /tmp/ros2-apt-source.deb \
       "https://github.com/ros-infrastructure/ros-apt-source/releases/download/${ros_apt_source_version}/ros2-apt-source_${ros_apt_source_version}.$(. /etc/os-release && echo $VERSION_CODENAME)_all.deb" \
    && apt-get install -y /tmp/ros2-apt-source.deb && rm /tmp/ros2-apt-source.deb \
    && apt-get update && apt-get upgrade -y \
    && apt-get install -y ros-$DOCKER_BUILD_ROS_DISTRO-desktop ros-dev-tools python3-rosdep \
    && rosdep init \
    && rm -rf /var/lib/apt/lists/*

FROM ${DOCKER_BUILD_VARIANT}_base

# links the image to its repository in GitHub's container registry
LABEL org.opencontainers.image.source=https://github.com/winston-bowen/ros2_docker_env

ARG DOCKER_BUILD_ROS_DISTRO
ARG DOCKER_BUILD_VARIANT
ENV DOCKER_BUILD_ROS_DISTRO=$DOCKER_BUILD_ROS_DISTRO
ENV DOCKER_BUILD_VARIANT=$DOCKER_BUILD_VARIANT

RUN echo "Building $DOCKER_BUILD_VARIANT image on ROS Distro: $DOCKER_BUILD_ROS_DISTRO"
RUN echo "--------------------------------------------"

# Full GPU use on the Jetson (both Jetson variants): the CUDA 13.2 toolkit, cuDNN
# 9.20 and TensorRT 10.16, the versions JetPack 7.2.1 has, from JetPack's own apt
# repository (the jetpack variant's base already has CUDA and cuDNN). An apt
# preferences file pins cuDNN and every TensorRT package: JetPack's repository
# also has TensorRT 11 for CUDA 13.4, and the CUDA image's repository others,
# which apt would otherwise mix in. (apt reads a preferences.d file only if its
# name has no dots or ends in .pref.) The container must be run with NVIDIA's
# runtime (--runtime nvidia --gpus all), which brings in the GPU devices and the
# driver; these variables tell it to bring all of it (compute, video, graphics).
ENV NVIDIA_VISIBLE_DEVICES=all NVIDIA_DRIVER_CAPABILITIES=all
RUN if [ "$DOCKER_BUILD_VARIANT" = "jetson" ] || [ "$DOCKER_BUILD_VARIANT" = "jetpack" ]; then \
      apt-get update && apt-get install -y curl ca-certificates gnupg \
      && curl -fsSL https://repo.download.nvidia.com/jetson/jetson-ota-public.asc \
         | gpg --dearmor -o /usr/share/keyrings/jetson-ota.gpg \
      && echo "deb [signed-by=/usr/share/keyrings/jetson-ota.gpg] https://repo.download.nvidia.com/jetson/common r39.2 main" \
         > /etc/apt/sources.list.d/nvidia-jetpack.list \
      && for packages in "tensorrt*" "libnvinfer*" "libnvonnxparsers*" "python3-libnvinfer*"; do \
           printf 'Package: %s\nPin: version 10.16.2.10-1*\nPin-Priority: 1001\n\n' "$packages"; \
         done > /etc/apt/preferences.d/jetpack.pref \
      && printf 'Package: libcudnn9*\nPin: version 9.20.0.46-1\nPin-Priority: 1001\n' >> /etc/apt/preferences.d/jetpack.pref \
      && apt-get update \
      && if [ "$DOCKER_BUILD_VARIANT" = "jetson" ]; then \
           apt-get install -y cuda-toolkit-13-2 libcudnn9-dev-cuda-13 tensorrt; \
         else \
           apt-get install -y tensorrt; \
         fi \
      && rm -rf /var/lib/apt/lists/*; \
    fi
ENV PATH=/usr/local/cuda/bin:$PATH

# basic tools
RUN apt-get update \
    && apt-get upgrade -y \
    && apt-get update \
    && apt-get install -y \
    build-essential \
    gdb \
    gdbserver \
    mingw-w64 \
    gcc-11  \
    g++-11  \
    git \
    nano \
    vim \
    ninja-build \
    htop \
    tree \
    wget \
    curl \
    file \
    xclip \
    iputils-ping \
    net-tools \
    lsb-release  \
    gnupg \
    libserial-dev \
    joystick \
    jstest-gtk \
    evince \
    # The gcc-multilib meta-package conflicts with cross-compilers, so install
    # the versioned packages it would pull in and recreate the one thing it
    # adds itself: the /usr/include/asm link that -m32 builds need. The armhf
    # cross-compiler builds firmware for 32-bit ARM Linux boards (BeagleBone).
    && if [ "$DOCKER_BUILD_VARIANT" = "desktop" ]; then \
      gcc_major="$(gcc -dumpversion | cut -d. -f1)" \
      && apt-get install -y \
        "gcc-${gcc_major}-multilib" \
        "g++-${gcc_major}-multilib" \
        g++-arm-linux-gnueabihf \
      && ln -sf x86_64-linux-gnu/asm /usr/include/asm; \
    fi \
    && rm -rf /var/lib/apt/lists/*


# install cmake
# 1. Install python3-venv
RUN apt-get update && apt-get install -y \
    python3-venv \
    python3-pip \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# 2. Create the virtual environment in a central location (e.g., /opt/cmake-env)
RUN python3 -m venv --system-site-packages /opt/cmake-env

# 3. Use the venv's pip to install cmake
RUN /opt/cmake-env/bin/pip install --no-cache-dir --upgrade cmake

# 4. Add the venv's bin directory to the PATH so 'cmake' works everywhere
ENV PATH="/opt/cmake-env/bin:$PATH"

RUN apt-get update
RUN apt-get upgrade -y

# install pip and tf_transform
RUN apt-get update && apt-get upgrade -y && apt-get update
RUN apt-get install -y  \
    python3-transforms3d -y \
    python3-websockets -y
RUN rm -rf /var/lib/apt/lists/*


# basic ROS
RUN apt-get update && apt-get upgrade -y && apt-get update
RUN apt install -y \
    ros-$DOCKER_BUILD_ROS_DISTRO-urdf-tutorial \
    ros-$DOCKER_BUILD_ROS_DISTRO-ros2-controllers \
    ros-$DOCKER_BUILD_ROS_DISTRO-ros2-control \
    ros-$DOCKER_BUILD_ROS_DISTRO-*-ros2-control \
    ros-$DOCKER_BUILD_ROS_DISTRO-joint-state-publisher-gui \
    ros-$DOCKER_BUILD_ROS_DISTRO-joy \
    ros-$DOCKER_BUILD_ROS_DISTRO-joy-teleop \
    ros-$DOCKER_BUILD_ROS_DISTRO-turtlesim \
    ros-$DOCKER_BUILD_ROS_DISTRO-robot-localization \
    ros-$DOCKER_BUILD_ROS_DISTRO-tf-transformations \
    ros-$DOCKER_BUILD_ROS_DISTRO-plotjuggler-ros \
    ros-$DOCKER_BUILD_ROS_DISTRO-key-teleop \
    ros-$DOCKER_BUILD_ROS_DISTRO-twist-mux \
    ros-dev-tools \
    ros-$DOCKER_BUILD_ROS_DISTRO-rplidar-ros \
    ros-$DOCKER_BUILD_ROS_DISTRO-xacro \
    ros-$DOCKER_BUILD_ROS_DISTRO-rmw-cyclonedds-cpp \
    ros-$DOCKER_BUILD_ROS_DISTRO-cyclonedds \
    && rm -rf /var/lib/apt/lists/*

# nav2 ROS
RUN apt-get update && apt-get upgrade -y && apt-get update
RUN apt install -y \
    ros-$DOCKER_BUILD_ROS_DISTRO-nav2* \
    && rm -rf /var/lib/apt/lists/*

# cameras and stereo vision ROS: stereo_image_proc (with image_proc) and the
# compressed image transports; camera_ros from the ROS repos on the desktop and
# the Jetson (USB cameras)
RUN apt-get update && apt-get upgrade -y && apt-get update
RUN apt install -y \
    ros-$DOCKER_BUILD_ROS_DISTRO-stereo-image-proc \
    ros-$DOCKER_BUILD_ROS_DISTRO-image-transport-plugins \
    && if [ "$DOCKER_BUILD_VARIANT" = "desktop" ] || [ "$DOCKER_BUILD_VARIANT" = "jetson" ] \
          || [ "$DOCKER_BUILD_VARIANT" = "jetpack" ]; then \
         apt install -y ros-$DOCKER_BUILD_ROS_DISTRO-camera-ros; \
       fi \
    && rm -rf /var/lib/apt/lists/*

# The X3 Plus's HP60C depth camera on the Jetson: Angstrong's ascamera ROS 2
# driver (romi_bot's workspace) builds against PCL, which the desktop image's
# desktop-full already has
RUN if [ "$DOCKER_BUILD_VARIANT" = "jetson" ] || [ "$DOCKER_BUILD_VARIANT" = "jetpack" ]; then \
      apt-get update && apt install -y \
        libpcl-dev \
        ros-$DOCKER_BUILD_ROS_DISTRO-pcl-conversions \
      && rm -rf /var/lib/apt/lists/*; \
    fi

# arm motion planning (MoveIt 2) and laser scan filtering
RUN apt-get update && apt install -y \
    ros-$DOCKER_BUILD_ROS_DISTRO-moveit \
    ros-$DOCKER_BUILD_ROS_DISTRO-moveit-ros-perception \
    ros-$DOCKER_BUILD_ROS_DISTRO-moveit-planners-chomp \
    ros-$DOCKER_BUILD_ROS_DISTRO-moveit-setup-assistant \
    ros-$DOCKER_BUILD_ROS_DISTRO-pick-ik \
    ros-$DOCKER_BUILD_ROS_DISTRO-moveit-py \
    ros-$DOCKER_BUILD_ROS_DISTRO-laser-filters \
    && rm -rf /var/lib/apt/lists/*

# visual odometry and mapping (RTAB-Map's nodes, without its viewers), and
# depth_image_proc to register a depth image to its color camera
RUN apt-get update && apt install -y \
    ros-$DOCKER_BUILD_ROS_DISTRO-rtabmap-odom \
    ros-$DOCKER_BUILD_ROS_DISTRO-rtabmap-slam \
    ros-$DOCKER_BUILD_ROS_DISTRO-rtabmap-sync \
    ros-$DOCKER_BUILD_ROS_DISTRO-depth-image-proc \
    && rm -rf /var/lib/apt/lists/*

# Raspberry Pi cameras: the ROS repos' libcamera is upstream's, which does not
# drive the cameras under the Raspberry Pi kernel, so the Raspberry Pi image
# builds Raspberry Pi's libcamera with camera_ros in a workspace, as camera_ros
# documents for Ubuntu. LIBCAMERA_VERSION matches Raspberry Pi OS's libcamera.
ARG LIBCAMERA_VERSION=v0.8.0+rpt20261104
ARG CAMERA_ROS_VERSION=0.8.1
RUN if [ "$DOCKER_BUILD_VARIANT" = "rpi" ]; then \
      apt-get update \
      && apt-get install -y \
        meson python3-ply python3-colcon-meson pkg-config python3-yaml python3-jinja2 \
        libyaml-dev libssl-dev libudev-dev libdw-dev libboost-dev nlohmann-json3-dev \
        ros-$DOCKER_BUILD_ROS_DISTRO-camera-info-manager \
      && mkdir -p /opt/camera_ws/src \
      && git clone --depth 1 --branch $LIBCAMERA_VERSION https://github.com/raspberrypi/libcamera.git /opt/camera_ws/src/libcamera \
      && git clone --depth 1 --branch $CAMERA_ROS_VERSION https://github.com/christianrauch/camera_ros.git /opt/camera_ws/src/camera_ros \
      && cd /opt/camera_ws \
      && . /opt/ros/$DOCKER_BUILD_ROS_DISTRO/setup.sh \
      && colcon build --event-handlers console_direct- \
        --cmake-args -DCMAKE_BUILD_TYPE=Release \
        --meson-args -Dpipelines=rpi/vc4,rpi/pisp -Dipas=rpi/vc4,rpi/pisp -Dv4l2=false -Dgstreamer=disabled \
          -Dtest=false -Dlc-compliance=disabled -Dcam=disabled -Dqcam=disabled -Ddocumentation=disabled -Dpycamera=disabled \
      && rm -rf /opt/camera_ws/build /opt/camera_ws/log; \
    fi \
    && rm -rf /var/lib/apt/lists/*


# Gazebo Sim
RUN if [ "$DOCKER_BUILD_VARIANT" = "desktop" ]; then \
      apt-get update \
      && apt-get upgrade -y \
      && apt-get install -y \
        ros-$DOCKER_BUILD_ROS_DISTRO-ros-gz \
        ros-$DOCKER_BUILD_ROS_DISTRO-gz-ros2-control; \
    fi \
    && rm -rf /var/lib/apt/lists/*


# Base utilities, bubblewrap is required for codex
RUN apt-get update \
      && apt-get install -y \
        ca-certificates \
        less \
        jq \
        ripgrep \
        procps \
        xz-utils \
        bubblewrap \
    && rm -rf /var/lib/apt/lists/*

# Install Node.js 22 (example method)
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
      && apt-get update \
      && apt-get install -y nodejs \
    && rm -rf /var/lib/apt/lists/*

# Give npm global installs a prefix that the dev user can write to, so CLIs
# like `codex` can self-update at runtime without needing root (avoids EACCES
# on /usr/lib/node_modules, which stays root-owned).
ENV NPM_CONFIG_PREFIX=/usr/local/share/npm-global
ENV PATH="${NPM_CONFIG_PREFIX}/bin:${PATH}"
RUN mkdir -p "${NPM_CONFIG_PREFIX}"

# Install Copilot CLI, Claude CLI, Gemini CLI, Codex CLI
RUN npm install -g \
        @github/copilot \
        @anthropic-ai/claude-code \
        @google/gemini-cli \
        @openai/codex

# Example of copying a file
COPY config/ /site_config/


# --- Remove default user to free UID 1000 ---
RUN userdel -r ubuntu || true

# --- Install sudo before user creation ---
RUN apt-get update && apt-get install -y sudo && rm -rf /var/lib/apt/lists/*

ENV DEV_CONTAINER_NAME=ros-dev

# --- Create non-root user ---
ARG USERNAME=ros
ARG USER_UID=1000
ARG USER_GID=$USER_UID

RUN set -eux; \
  if ! getent group "${USER_GID}" > /dev/null; then \
    groupadd --gid "${USER_GID}" "${USERNAME}"; \
  fi; \
  existing_user_by_uid="$(getent passwd "${USER_UID}" | cut -d: -f1 || true)"; \
  if id -u "${USERNAME}" > /dev/null 2>&1; then \
    usermod --uid "${USER_UID}" --gid "${USER_GID}" --shell /bin/bash "${USERNAME}"; \
  elif [ -n "${existing_user_by_uid}" ]; then \
    usermod --login "${USERNAME}" --home "/home/${USERNAME}" --move-home \
      --gid "${USER_GID}" --shell /bin/bash "${existing_user_by_uid}"; \
  else \
    useradd -s /bin/bash --uid "${USER_UID}" --gid "${USER_GID}" -m "${USERNAME}"; \
  fi; \
  mkdir -p "/home/${USERNAME}/.config"; \
  chown -R "${USER_UID}:${USER_GID}" "/home/${USERNAME}"

# --- Camera access: the Raspberry Pi 5's cameras need /dev/dma_heap, which
# belongs to the video group (GID 44 on Raspberry Pi OS and in the image) ---
RUN usermod -aG video "${USERNAME}"

# --- Let the dev user manage/update globally-installed npm CLIs without sudo ---
RUN chown -R "${USER_UID}:${USER_GID}" "${NPM_CONFIG_PREFIX}"

# --- Give sudo access ---
RUN apt-get update \
  && apt-get install -y sudo \
  && echo $USERNAME ALL=\(root\) NOPASSWD:ALL > /etc/sudoers.d/$USERNAME\
  && chmod 0440 /etc/sudoers.d/$USERNAME \
  && rm -rf /var/lib/apt/lists/*

# --- Copy entrypoint and bashrc ---
COPY entrypoint.sh /entrypoint.sh
COPY bashrc /home/${USERNAME}/.bashrc
RUN apt-get update && apt-get install -y \
    hstr \
    bash-completion \
    && rm -rf /var/lib/apt/lists/*
RUN hstr --show-configuration >> /home/${USERNAME}/.bashrc
# Ensure history file exists for the configured user so hstr doesn't error.
RUN touch /home/${USERNAME}/.bash_history \
  && chown ${USER_UID}:${USER_GID} /home/${USERNAME}/.bashrc /home/${USERNAME}/.bash_history
ARG UBUNTU_VERSION=24.04

# --- Switch user and set defaults ---
WORKDIR /home/${USERNAME}
USER ${USERNAME}
ENTRYPOINT ["/bin/bash", "/entrypoint.sh"]
CMD ["bash"]
