# 🐧 AskepiosVault - NixOS Backup

My personal **NixOS + Hyprland + Quickshell** configuration, backed up to restore my environment in minutes.

> *"Configuration as Code" — My system is a text file.*

---

## 📂 Repository Structure

    nixOSBackUp/
    ├── hyprland/           # Hyprland configuration (Wayland compositor)
    ├── nixconfig/          # configuration.nix and hardware-configuration.nix
    └── quickshell/         # Custom bar, launcher and widgets in QML

---

## 🖥️ System

| Component | Detail |
| :--- | :--- |
| **OS** | NixOS 26.05 (Yarara) |
| **Kernel** | Linux 6.18.55 |
| **WM** | Hyprland 0.54.2 (Wayland) |
| **Shell** | Quickshell (bar, launcher, power menu) |
| **Terminal** | Kitty |
| **Editor** | Neovim (LazyVim) |
| **Font** | JetBrainsMono Nerd Font |
| **Theme** | Catppuccin / Shades of Purple |
| **Hardware** | Lenovo LOQ 15IRX10 · i5-13450HX · RTX 5050 · 32GB RAM |

---

## 🛠️ Technologies

- **NixOS**: Declarative and reproducible system with atomic rollback.
- **Hyprland**: Wayland compositor with dynamic tiling and animations.
- **Quickshell**: QML framework for building custom Wayland interfaces.
- **Home Manager**: Declarative dotfile management *(in progress)*.
- **Flakes**: Dependency management and reproducibility *(in progress)*.

---

## 🚀 How to Restore

### 1. Install base NixOS
Install NixOS from the official ISO and create your user.

### 2. Clone this repository

    git clone git@github.com:Askepios-Dev/nixos-backup.git ~/AskepiosVault/nixOSBackUp

### 3. Copy the NixOS configuration

    sudo cp ~/AskepiosVault/nixOSBackUp/nixconfig/*.nix /etc/nixos/
    sudo nixos-rebuild switch

### 4. Copy user configurations

    cp -r ~/AskepiosVault/nixOSBackUp/hyprland/* ~/.config/hypr/
    cp -r ~/AskepiosVault/nixOSBackUp/quickshell/* ~/.config/quickshell/

### 5. Reboot

    sudo reboot

---

## 📸 Screenshots

![Desktop](screenshots/sc1.png)

![Barra](screenshots/sc2.png)

![Launcher](screenshots/sc3.png)
---

## 🎯 Philosophy

> *"NixOS is not just an operating system, it's a way of thinking. Everything is reproducible, everything is reversible, everything is declarative. If something breaks, you roll back in seconds."*

This repo is my safety net. If I ever wipe my laptop, in under 30 minutes I have my perfect environment back.

---
