{
  self,
  inputs,
  lib,
  ...
}:
{
  flake.nixosModules.TheUnreliable-hardware =
    {
      config,
      pkgs,
      modulesPath,
      ...
    }:
    {
      imports = [
        (modulesPath + "/installer/scan/not-detected.nix")
        inputs.nixos-hardware.nixosModules.framework-16-7040-amd
      ];

      boot.initrd.availableKernelModules = [
        "nvme"
        "xhci_pci"
        "thunderbolt"
        "usbhid"
        "usb_storage"
        "sd_mod"
      ];
      boot.initrd.kernelModules = [ ];
      boot.kernelModules = [ "kvm-amd" ];
      boot.extraModulePackages = [ ];

      fileSystems."/" = {
        device = "/dev/disk/by-uuid/423e0974-fb4f-4e4d-8e61-78213584088b";
        fsType = "ext4";
      };

      boot.initrd.luks.devices = {
        "luks-1f1eff14-7736-4c3f-be41-027a7a2bab3c".device =
          "/dev/disk/by-uuid/1f1eff14-7736-4c3f-be41-027a7a2bab3c";
        "luks-c781dcd3-48f1-4489-aa58-afe4d2ea3e8e".device =
          "/dev/disk/by-uuid/c781dcd3-48f1-4489-aa58-afe4d2ea3e8e";
      };

      fileSystems."/boot" = {
        device = "/dev/disk/by-uuid/EFCA-BC36";
        fsType = "vfat";
        options = [
          "fmask=0077"
          "dmask=0077"
        ];
      };

      swapDevices = [
        { device = "/dev/disk/by-uuid/b13fc3f8-2563-4a5a-9ad9-62d68b5212e5"; }
      ];

      # Resume from hibernate
      boot.resumeDevice = "/dev/disk/by-uuid/b13fc3f8-2563-4a5a-9ad9-62d68b5212e5";

      # Enables DHCP on each ethernet and wireless interface. In case of scripted networking
      # (the default) this is the recommended approach. When using systemd-networkd it's
      # still possible to use this option, but it's recommended to use it in conjunction
      # with explicit per-interface declarations with `networking.interfaces.<interface>.useDHCP`.
      # networking.useDHCP = lib.mkDefault true;

      nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

      # --- System-level hardware configuration (power, graphics, audio, bluetooth) ---

      # Framework specific stuff
      hardware.framework.enableKmod = true;
      hardware.inputmodule.enable = true;

      # Graphics configuration
      hardware.graphics.enable = true;
      hardware.graphics.extraPackages = with pkgs; [
        libva
      ];

      # Bluetooth
      hardware.bluetooth.enable = true;
      hardware.bluetooth.powerOnBoot = true;

      # Sound with Pipewire
      services.pulseaudio.enable = false;
      security.rtkit.enable = true;
      services.pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = true;
        pulse.enable = true;
      };

      # Printing
      services.printing.enable = true;

      # Power Management
      powerManagement.enable = true;
      services.power-profiles-daemon.enable = true;
      services.tlp.enable = false;
      powerManagement.powertop.enable = false;

      services.upower.enable = true;
      hardware.acpilight.enable = true;

      # Power state behaviour
      # Suspend first then hibernate when closing the lid
      services.logind.settings.Login.HandleLidSwitch = "suspend-then-hibernate";
      # # Suspend-then-hibernate on power button pressed
      services.logind.settings.Login.HandlePowerKey = "ignore";
      services.logind.settings.Login.HandlePowerKeyLongPress = "suspend-then-hibernate";
      # Define time delay for hibernation
      systemd.sleep.settings.Sleep = {
        HibernateDelaySec = "1h";
        SuspendState = "mem";
      };

      # Stuff
      hardware.enableRedistributableFirmware = true;

      # Device tweaks
      # Disable eDP Panel Replay (0x400) alongside nixos-hardware's PSR disable
      # (0x10 -> 0x410): on Linux 7.3+ (DMUB 0x08006500, amdgpu_dm_ism), live
      # 60Hz -> 165Hz switches stall dmub_replay_enable for up to 500ms on dc_lock.
      hardware.amdgpu.dcDebugMask.disableReplay = true;
      boot.kernelParams = [
        "amd_pstate=active"
        "amdgpu.abmlevel=3"
        "usbcore.autosuspend=1"
        "pcie_aspm=force"
        "pcie_aspm.policy=powersupersave"
      ];

      # Declarative runtime power management for PCIe and NVMe
      services.udev.extraRules = ''
        # Enable runtime PM for all PCI devices
        ACTION=="add", SUBSYSTEM=="pci", ATTR{power/control}="auto"
        # Enable runtime PM for NVMe devices
        ACTION=="add", SUBSYSTEM=="nvme", ATTR{power/control}="auto"
      '';

      # The fingerprint reader drops off USB during hibernation and reconnects just
      # after resume. Noctalia's lock screen looks for it once and gives up, so hold
      # the session until it is back. systemd-sleep runs this before thawing it.
      environment.etc."systemd/system-sleep/wait-for-fingerprint-reader".source =
        pkgs.writeShellScript "wait-for-fingerprint-reader" ''
          [ "$1" = post ] && [ "$SYSTEMD_SLEEP_ACTION" = hibernate ] || exit 0

          sleep=${lib.getExe' pkgs.coreutils "sleep"}
          # Let the old device finish disconnecting, then wait up to 5s for the new one
          $sleep 0.5
          for _ in {1..50}; do
            for id in /sys/bus/usb/devices/*/idVendor; do
              if [ "$(< "$id")" = 27c6 ]; then
                ${lib.getExe' config.systemd.package "udevadm"} settle --timeout=2
                exit 0
              fi
            done 2>/dev/null
            $sleep 0.1
          done
        '';

      # Filesystem and tmp optimisations
      services.fstrim.enable = true;
      boot.tmp.useTmpfs = true;

      # Swap optimizations
      boot.zswap = {
        enable = true;
        compressor = "lz4";
      };

      # Drive mounting
      fileSystems."/too" = {
        device = "/dev/disk/by-label/data_too";
        fsType = "btrfs";
        options = [
          "nofail"
          # Shares a drive with Windows, which rearranges partitions on update.
          # Bound the wait for the device too, not just the mount (default 90s).
          "x-systemd.device-timeout=5s"
          "x-systemd.mount-timeout=5s"
        ];
      };
    };
}
