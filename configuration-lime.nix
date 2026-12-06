{inputs}: {
  pkgs,
  config,
  lib,
  ...
}: {
  imports = [
    ./configuration-common.nix
    ./hardware-configuration-lime.nix
    (import ./sys_modules/vr.nix {inherit inputs;})
    ./sys_modules/dev.nix
  ];

  config = {
    boot = {
      loader.systemd-boot.enable = true;
      loader.efi.canTouchEfiVariables = true;
      kernelPatches = [
        {
          name = "BSB UVC Fix";
          patch = ./sys_modules/0001-Change-device-uvc_version-check-on-dwMaxVideoFrameSi.patch;
        }
      ];
      # kernelParams = ["nvidia-modeset.conceal_vrr_caps=1"];
    };

    security.pam.loginLimits = [
      {
        domain = "@users";
        type = "-";
        item = "rtprio";
        value = "95";
      }
      {
        domain = "@users";
        type = "-";
        item = "nice";
        value = "-20";
      }
    ];

    environment.systemPackages = [inputs.agenix.packages.x86_64-linux.default];
    age.secrets.oblivion_nixkey.file = ./secrets/oblivion_nixkey.age;
    age.identityPaths = ["/etc/ssh/ssh_host_ed25519_key"];
    nix.settings.secret-key-files = [config.age.secrets.oblivion_nixkey.path];

    services.openssh.enable = true;
    systemd.services.sshd.wantedBy = pkgs.lib.mkForce [];

    networking.hostName = "lime";
    networking.networkmanager = {
      enable = true;
      plugins = [pkgs.networkmanager-openvpn];
    };

    networking.hosts = {
      "192.168.0.9" = ["git.micked.com"];
    };

    services.xserver.xkb.layout = lib.mkForce "us";

    boot.binfmt.emulatedSystems = ["aarch64-linux"];
    # virtualisation.docker.enable = true;

    networking.firewall.allowedTCPPorts = [9090];

    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings = {
        General = {
          Experimental = true;
          FastConnectable = true;
        };
        Policy = {
          AutoEnable = true;
        };
      };
    };

    hardware.graphics = {
      enable = true;
    };

    programs.weylus = {
      enable = true;
      openFirewall = true;
      users = ["msk"];
    };

    services.xserver = {
      videoDrivers = ["nvidia"];
      dpi = 96;
      displayManager.lightdm.enable = false;
      windowManager.awesome.enable = lib.mkForce false;
    };

    services.pipewire.enable = true;
    programs.niri.enable = true;

    services.greetd = {
      enable = true;
      settings = {
        initial_session = {
          user = "msk";
          command = "${pkgs.niri}/bin/niri-session";
        };

        default_session = {
          user = "greeter";
          command = "${pkgs.tuigreet}/bin/tuigreet --time --cmd ${pkgs.niri}/bin/niri-session";
        };
      };
    };

    security.pam.services.greetd.enableGnomeKeyring = true;
    services.gnome.gnome-keyring.enable = true;

    hardware.nvidia = {
      modesetting.enable = true;
      powerManagement.enable = false;
      powerManagement.finegrained = false;
      open = true;
      nvidiaSettings = true;
      # package = config.boot.kernelPackages.nvidiaPackages.stable;
      package = config.boot.kernelPackages.nvidiaPackages.mkDriver {
        version = "620.73.04";
        sha256_64bit = "sha256-tfLi1dqENbMlOTBAFbib9+si/grsjNaQW3puip+bjxs=";
        sha256_aarch64 = "sha256-45QZFS3Hs9hN4tKRrfmripADVpZQqksB7pAEZaS+XkA=";
        openSha256 = "sha256-+GPU2bXC/QWZTt0eH3dTvI0bMAta1GCdU2WFI4E4LWE=";
        settingsSha256 = "sha256-Wrv0F7Eo9X/0Xv5DclI9aIe3FcRtbu9okQJuWBjL8es=";
        persistencedSha256 = "sha256-QOndl1q7veD5aB6AfEe0/K2QHR8+ftLsei/aQrUCN3Q=";
        patchesOpen = [
          # Bigscreen Beyond: force max DP link config + VESA DSC 1.1 QP tables
          ./sys_modules/nvidia-bsb-dsc-fix.patch
          # HP Reverb G2 at 90 Hz, rebased from the 610.57.04 patch at
          # https://vronlinux.org/docs/hardware/wmr/#reverb-g2-on-nvidia
          # (its DSC table hunks are identical to the BSB patch and dropped).
          # ./sys_modules/nvidia-g2-90hz.patch
        ];
      };
    };

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      users.msk = {
        config,
        pkgs,
        ...
      }: {
        home.homeDirectory = "/home/msk";
        home.username = "msk";
        home.stateVersion = "25.11";
        imports = [
          ./modules/common.nix
          ./modules/private.nix
          ./modules/vr.nix
          ./modules/niri.nix
        ];
        #services.picom.enable = pkgs.lib.mkForce false;
        xresources.properties."Xft.dpi" = 96;
        #xdg.configFile = {
        #"openxr/1/active_runtime.json".source = "${pkgs.monado}/share/openxr/1/openxr_monado.json";
        #};
      };
      extraSpecialArgs = {
        inherit inputs;
        pkgs2411 = import inputs.nixpkgs2411 {system = "x86_64-linux";};
        pkgs2305 = import inputs.nixpkgs2305 {
          system = "x86_64-linux";
          config = {allowUnfree = true;};
        };
      };
    };

    #services.autorandr.enable = true;

    system.stateVersion = "25.11";
  };
}
