# Setup Isaac Sim & Isaac Lab

- Reference: [Isaac Lab 2.1.0 local installation](https://isaac-sim.github.io/IsaacLab/v2.1.0/source/setup/installation/index.html)
- Reference: [Isaac Lab 2.3.0 pip installation](https://isaac-sim.github.io/IsaacLab/v2.3.0/source/setup/installation/pip_installation.html)

## Prerequisites

Install NVIDIA driver and CUDA first using `./nvidia_setup.sh`, then install dependencies:

```bash
sudo apt install -y libgl1 libglu1-mesa-dev
pip install usd-core
```

## Install Anaconda

You can use `modules/apps/conda.sh` or run manually:

```bash
bash modules/apps/conda.sh
source "$HOME/anaconda3/etc/profile.d/conda.sh"
conda config --set auto_activate_base false
```

## Setup Isaac Lab 2.1.0 (Isaac Sim 4.5.0)

- Reference: [Isaac Sim 4.5.0 Python Environment Installation](https://isaac-sim.github.io/IsaacLab/v2.1.0/source/setup/installation/pip_installation.html)

```bash
mkdir -p ~/lib/isaaclab && cd ~/lib/isaaclab
conda create -n env_isaaclab python=3.10 -y
conda activate env_isaaclab
conda install -c conda-forge gcc=12.1.0 -y
pip install torch==2.7.0+cu128 torchvision==0.22.0+cu128 torchaudio==2.7.0+cu128 --index-url https://download.pytorch.org/whl/cu128
# For RTX 50 Series (if nightly needed):
# pip install --pre torch torchvision torchaudio --index-url https://download.pytorch.org/whl/nightly/cu128
pip install pyyaml typeguard
pip install "isaacsim[all,extscache]==4.5.0" --extra-index-url https://pypi.nvidia.com
```

### Install Isaac Lab 2.1.0

```bash
git clone git@github.com:nyxrobotics/IsaacLab.git
cd IsaacLab
git checkout feature/beyond_mimic
./isaaclab.sh --install
./isaaclab.sh -i rsl_rl
pip install torch==2.7.0+cu128 torchvision==0.22.0+cu128 torchaudio==2.7.0+cu128 --index-url https://download.pytorch.org/whl/cu128
```

## Setup Isaac Lab 2.3.0 (Isaac Sim 5.1.0)

- Reference: [Isaac Sim 5.1.0 Python Environment Installation](https://isaac-sim.github.io/IsaacLab/v2.3.0/source/setup/installation/pip_installation.html)

```bash
mkdir -p ~/lib/isaaclab && cd ~/lib/isaaclab
conda create -n env_isaaclab python=3.11 -y
conda activate env_isaaclab
pip install torch==2.7.0+cu128 torchvision==0.22.0+cu128 torchaudio==2.7.0+cu128 --index-url https://download.pytorch.org/whl/cu128
pip install pyyaml typeguard==4.4.0 typing_extensions==4.12.2 fastapi==0.45.0
pip install "isaacsim[all,extscache]==5.1.0" --extra-index-url https://pypi.nvidia.com
```

### Install Isaac Lab 2.3.0

```bash
git clone -b v2.3.0 git@github.com:isaac-sim/IsaacLab.git
cd IsaacLab
./isaaclab.sh --install
./isaaclab.sh -i rsl_rl
./isaaclab.sh -i skrl
pip install torch==2.7.0+cu128 torchvision==0.22.0+cu128 torchaudio==2.7.0+cu128 --index-url https://download.pytorch.org/whl/cu128
```

## Run Isaac Sim / Isaac Lab

```bash
conda activate env_isaaclab
isaacsim
```

```bash
# Train (--headless: without GUI)
./isaaclab.sh -p scripts/reinforcement_learning/rsl_rl/train.py --task Isaac-Velocity-Flat-G1-v0 --headless
./isaaclab.sh -p scripts/reinforcement_learning/rsl_rl/train.py --task Isaac-Velocity-Rough-G1-v0 --headless

# Play
./isaaclab.sh -p scripts/reinforcement_learning/rsl_rl/play.py --task Isaac-Velocity-Flat-Kuroko-Play-v0 --num_envs 16
```

## Remove `env_isaaclab`

```bash
conda activate base
conda remove --name env_isaaclab --all -y
```
