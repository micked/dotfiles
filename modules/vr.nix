{
  config,
  osConfig,
  pkgs,
  ...
}: let
  cfgHome = config.xdg.configHome;

  # Vulkan layer patching SteamVR's vrcompositor (only activates inside it).
  # SteamVR only picks among display modes at the HMD's reported resolution,
  # so the Beyond 2 is stuck at 5088x2544@75 while that mode is listed;
  # refreshHz hides every other rate so SteamVR selects 3840x1920@90 (1920²
  # per eye, upscaled in the headset - the same mode Monado's
  # XRT_COMPOSITOR_DESIRED_MODE=1 uses). null = leave the mode list alone.
  # Override per run with STEAMVR_LINUX_FIXES_REFRESH=<Hz> (0 = no filter) or
  # DISABLE_STEAMVR_LINUX_FIXES=1.
  #
  # 90 does NOT work yet: the mode gets selected, but vrcompositor still
  # renders at the HMD's reported 5088x2544, the GPU MMU-faults (NVIDIA Xid
  # 31) and the render-thread watchdog aborts after ~6 s. The HMD itself
  # would have to report 1920 per eye.
  steamvr-linux-fixes = pkgs.callPackage ../packages/steamvr-linux-fixes {
    refreshHz = null;
  };

  # Switch the OpenXR/OpenVR runtime between Monado, WiVRn and SteamVR.
  # Monado's and WiVRn's files are staged by home-manager under
  # openxr_monado/openxr_wivrn/openvr_monado (below) and symlinked into place;
  # SteamVR's openvrpaths is a real file that SteamVR and vrpathreg edit, so it
  # is moved aside rather than regenerated.
  #
  # WiVRn is run with --no-manage-active-runtime (sys_modules/vr.nix): left to
  # itself it swaps the files in when it starts and puts the previous ones back
  # as soon as the first headset session ends, which leaves them pointing at a
  # stopped Monado while wivrn.service is still up.
  vr-runtime = pkgs.writeShellApplication {
    name = "vr-runtime";
    runtimeInputs = with pkgs; [coreutils gnugrep procps];
    text = ''
      xr="${cfgHome}/openxr/1/active_runtime.json"
      vr="${cfgHome}/openvr/openvrpaths.vrpath"
      vr_steam="$vr.steamvr"
      monado_xr="${cfgHome}/openxr_monado/1/active_runtime.json"
      wivrn_xr="${cfgHome}/openxr_wivrn/1/active_runtime.json"
      # xrizer, used for OpenVR games under both Monado and WiVRn
      monado_vr="${cfgHome}/openvr_monado/openvrpaths.vrpath"
      steam_xr="${config.xdg.dataHome}/Steam/steamapps/common/SteamVR/steamxr_linux64.json"

      current() {
        local target
        target=$(readlink -f "$xr" 2>/dev/null || true)
        if [ -z "$target" ] || [ ! -e "$target" ]; then echo none
        elif [ "$target" = "$(readlink -f "$wivrn_xr")" ]; then
          if systemctl --user -q is-active wivrn.service; then echo wivrn; else echo "wivrn (service not running)"; fi
        elif [ "$target" = "$(readlink -f "$monado_xr")" ]; then
          if systemctl --user -q is-active monado.socket; then echo monado; else echo "monado (socket not listening)"; fi
        elif [ "$target" = "$(readlink -f "$steam_xr")" ]; then echo steamvr
        else echo "other ($target)"
        fi
      }

      status() {
        echo "active:  $(current)"
        echo "openxr:  $(readlink -f "$xr" 2>/dev/null || echo missing)"
        echo "openvr:  $(if [ -L "$vr" ]; then readlink "$vr"; elif [ -f "$vr" ]; then echo "file (SteamVR-managed)"; else echo missing; fi)"
        [ -e "$vr_steam" ] && echo "saved SteamVR openvrpaths: $vr_steam"
        return 0
      }

      stash_steamvr_paths() {
        if [ -f "$vr" ] && [ ! -L "$vr" ] && grep -q 'steamapps/common/SteamVR' "$vr"; then
          mv -f "$vr" "$vr_steam"
        fi
      }

      stop_all() {
        systemctl --user stop wivrn.service monado.socket monado.service
        # Left behind by a WiVRn that managed the files itself
        rm -f "$xr.wivrn-backup" "$vr.wivrn-backup"
      }

      if pgrep -x vrserver >/dev/null || pgrep -x vrcompositor >/dev/null; then
        [ "''${1:-status}" = status ] || { echo "SteamVR is running; close it first." >&2; exit 1; }
      fi

      mkdir -p "$(dirname "$xr")" "$(dirname "$vr")"

      case "''${1:-status}" in
        monado)
          stop_all
          stash_steamvr_paths
          ln -sfn "$monado_xr" "$xr"
          ln -sfn "$monado_vr" "$vr"
          systemctl --user start monado.socket
          ;;
        wivrn)
          stop_all
          stash_steamvr_paths
          ln -sfn "$wivrn_xr" "$xr"
          ln -sfn "$monado_vr" "$vr"
          systemctl --user start wivrn.service
          # Type=simple: a server that dies on startup (e.g. another
          # wivrn-server already holding the port) still "starts" fine.
          sleep 1
          if ! systemctl --user -q is-active wivrn.service; then
            echo "wivrn.service failed to start:" >&2
            journalctl --user -u wivrn.service -n 5 --no-pager -o cat >&2
            if others=$(pgrep -d ' ' -f 'bin/wivrn-server'); then
              echo "another wivrn-server is running outside the service (pid $others); stop it first." >&2
            fi
            exit 1
          fi
          ;;
        steamvr)
          stop_all
          if [ -e "$vr_steam" ]; then
            mv -f "$vr_steam" "$vr"
          elif [ -L "$vr" ]; then
            # SteamVR regenerates it on next launch (external drivers need re-registering)
            rm -f "$vr"
          fi
          ln -sfn "$steam_xr" "$xr"
          ;;
        status) ;;
        *)
          echo "usage: vr-runtime [monado|wivrn|steamvr|status]" >&2
          exit 1
          ;;
      esac
      status
    '';
  };
in {
  home.packages = [
    vr-runtime
    # slimevr
    pkgs.wayvr
    #(config.lib.nixGL.wrap baballonia)
    #baballonia
    #index_camera_passthrough
  ];

  xdg.dataFile."vulkan/implicit_layer.d/VkLayer_steamvr_linux_fixes.json".source = "${steamvr-linux-fixes}/share/vulkan/implicit_layer.d/VkLayer_steamvr_linux_fixes.json";

  xdg.configFile."openxr_monado/1/active_runtime.json".source = "${osConfig.services.monado.package}/share/openxr/1/openxr_monado.json";
  xdg.configFile."openxr_wivrn/1/active_runtime.json".source = "${osConfig.services.wivrn.package}/share/openxr/1/openxr_wivrn.json";
  xdg.configFile."openvr_monado/openvrpaths.vrpath".text = let
    steam = "${config.xdg.dataHome}/Steam";
  in
    builtins.toJSON {
      version = 1;
      jsonid = "vrpathreg";

      external_drivers = null;
      config = ["${steam}/config"];

      log = ["${steam}/logs"];

      runtime = [
        "${pkgs.xrizer}/lib/xrizer"
        # OR
        #"${pkgs.opencomposite}/lib/opencomposite"
        # OR (using nixpkgs-xr)
        # "${pkgs.vapor}/lib/VapoR"
      ];
    };
}
