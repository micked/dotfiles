{
  config,
  pkgs,
  lib,
  ...
}: let
  firefox_wrapped = config.lib.nixGL.wrap pkgs.firefox;
  fx = pkgs.writeShellScriptBin "fx" "${firefox_wrapped}/bin/firefox $@";
  chr = pkgs.writeShellScriptBin "chr" "${pkgs.chromium}/bin/chromium $@";
  calc = pkgs.writeShellScriptBin "calc" "${pkgs.gnome-calculator}/bin/gnome-calculator $@";
  c2_pass = pkgs.writeShellScriptBin "c2_pass" ''
    ${pkgs.pass}/bin/pass c2
    ${pkgs.oath-toolkit}/bin/oathtool -v --totp=sha256 --digits=8 $(${pkgs.pass}/bin/pass c2_secret) | tail -n1
  '';
  sophos_pass = pkgs.writeShellScriptBin "sophos_pass" ''
    set -euo pipefail
    # sophos_combined: line 1 = password, line 2 = TOTP secret (one decrypt)
    { IFS= read -r PASS; IFS= read -r SECRET || [ -n "$SECRET" ]; } < <(${pkgs.pass}/bin/pass sophos_combined)
    TOKEN=$(${pkgs.oath-toolkit}/bin/oathtool --totp=sha1 --digits=6 "$SECRET")
    echo "$PASS$TOKEN"
  '';
  # Bring up the NM VPN with a freshly computed <password><TOTP>. The secret is
  # piped to nmcli's own secret agent, so it never touches disk or the clipboard.
  sophos_up = pkgs.writeShellScriptBin "sophos_up" ''
    set -euo pipefail
    PW=$(${sophos_pass}/bin/sophos_pass)
    printf 'vpn.secrets.password:%s\n' "$PW" \
      | nmcli connection up id sslvpn-msk-client-config passwd-file /dev/stdin
  '';
  sophos_login = pkgs.writeShellScriptBin "sophos_login" ''
    curl 'https://remote.evaxion-biotech.com:8090/login.xml' \
      -X POST \
      -H 'Content-Type: application/x-www-form-urlencoded' \
      -H 'Origin: https://remote.evaxion-biotech.com:8090' \
      -H 'Referer: https://remote.evaxion-biotech.com:8090/' \
      -H 'Sec-Fetch-Dest: empty' \
      -H 'Sec-Fetch-Mode: cors' \
      -H 'Sec-Fetch-Site: same-origin' \
      --data-raw "mode=191&username=msk&password=$(${sophos_pass}/bin/sophos_pass)&a=1695366061783&producttype=0"
  '';
in {
  home.packages = with pkgs; [
    # my stuff
    fx
    chr
    calc
    c2_pass
    sophos_pass
    sophos_up
    sophos_login

    # bluetooth
    # blueman

    # other
    firefox_wrapped
    nemo-with-extensions
    vlc
    pavucontrol
    htop
    inkscape
    gnome-calculator
    pass
    libreoffice-stable
    file-roller
    evince
    scrot
    eog
    gimp
    openvpn
    ncdu
    jq
    tomb
    pinentry-curses
    gnupg
    yubikey-manager
    cloudflared
    ffmpeg
    imagemagick

    meslo-lgs-nf
  ];

  imports = [
    ./inkscape.nix
    ./superslicer.nix
    ./git.nix
    ./vim.nix
    ./hx.nix
    ./zsh.nix
    ./fonts
    ./dev.nix
    ./blender.nix
  ];

  fonts.fontconfig.enable = true;

  programs.alacritty = {
    enable = true;
    settings = {
      env = {
        WINIT_X11_SCALE_FACTOR = "1";
      };
      font.normal.family = "MesloLGS NF";
    };
  };

  programs.kitty = {
    enable = true;
    font = {
      package = pkgs.meslo-lgs-nf;
      name = "MesloLGS NF";
    };
    settings = {
      enable_audio_bell = "no";
      background_opacity = "0.9";
      include =
        pkgs.fetchFromGitHub {
          owner = "kdrag0n";
          repo = "base16-kitty";
          rev = "fe5862c";
          sha256 = "+pdXnjuYl7E++QvKOrdSokBc32mkYf3e4Gmnn0xS2iQ=";
        }
        + "/colors/base16-gruvbox-dark-pale.conf";
    };
    #theme = "Afterglow";
  };

  home.file.kitten_ssh = {
    target = ".config/kitty/ssh.conf";
    text = ''
      share_connections no
    '';
  };

  xdg = {
    userDirs = {
      enable = true;
      desktop = "$HOME";
      documents = "$HOME/keep";
      download = "$HOME/downloads";
      music = "$HOME";
      pictures = "$HOME/pictures";
      publicShare = "$HOME/.local/public";
      templates = "$HOME/templates";
      videos = "$HOME";
      projects = "$HOME/keep";
      createDirectories = true;
      setSessionVariables = true;
    };
    mimeApps = {
      enable = true;
      defaultApplications = {
        "application/pdf" = ["org.gnome.Evince.desktop"];
        "image/png" = ["org.gnome.eog.desktop"];
        "image/jpeg" = ["org.gnome.eog.desktop"];
        "image/gif" = ["org.gnome.eog.desktop"];
        "text/plain" = ["dev.zed.Zed.desktop"];
      };
    };
  };

  # This is illegal according to the manual
  home.activation = {
    purgeMimeAppsList = lib.hm.dag.entryBefore ["checkLinkTargets"] ''
      $DRY_RUN_CMD rm -rf ~/.config/mimeapps.list
    '';
  };

  # pass decrypts with subkeys on the YubiKey. Import the public key once per
  # machine with `gpg --import keys/msk.asc` (not via publicKeys: its boot-time
  # import leaves keyboxd running and holding pubring.db.lock).
  # Stubs for the card keys are created by `gpg --card-status`.
  programs.gpg = {
    enable = true;
    # Go through pcscd so ykman/FIDO can share the YubiKey with scdaemon
    scdaemonSettings = {
      disable-ccid = true;
      pcsc-shared = true;
    };
  };

  services.gpg-agent = {
    enable = true;
    extraConfig = ''
      default-cache-ttl 36000
      max-cache-ttl 36000
    '';
    pinentry.package = pkgs.pinentry-tty;
  };

  # keyboxd never releases its lock on shutdown. If the stale PID in the lock
  # gets reused by another process on the next boot, gpg waits on it forever.
  systemd.user.services.keyboxd-stale-lock = {
    Unit.Description = "Remove stale keyboxd lock from a previous boot";
    Service = {
      Type = "oneshot";
      ExecStart = "${pkgs.writeShellScript "keyboxd-stale-lock" ''
        if ! ${pkgs.procps}/bin/pgrep -u "$(id -u)" -x keyboxd >/dev/null; then
          rm -f "$HOME"/.gnupg/public-keys.d/pubring.db.lock "$HOME"/.gnupg/public-keys.d/.#lk*
        fi
      ''}";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
