{
  config,
  osConfig,
  pkgs,
  ...
}: let
  cfgHome = config.xdg.configHome;
  # Switch the OpenXR/OpenVR runtime between Monado, WiVRn and SteamVR.
  # Monado's files are staged by home-manager under openxr_monado/openvr_monado
  # (below) and symlinked into place; WiVRn points the runtime at itself while
  # its service runs; SteamVR's openvrpaths is a real file that SteamVR and
  # vrpathreg edit, so it is moved aside rather than regenerated.
  vr-runtime = pkgs.writeShellApplication {
    name = "vr-runtime";
    runtimeInputs = with pkgs; [coreutils gnugrep procps];
    text = ''
      xr="${cfgHome}/openxr/1/active_runtime.json"
      vr="${cfgHome}/openvr/openvrpaths.vrpath"
      vr_steam="$vr.steamvr"
      monado_xr="${cfgHome}/openxr_monado/1/active_runtime.json"
      monado_vr="${cfgHome}/openvr_monado/openvrpaths.vrpath"
      steam_xr="${config.xdg.dataHome}/Steam/steamapps/common/SteamVR/steamxr_linux64.json"

      current() {
        if systemctl --user -q is-active wivrn.service; then echo wivrn; return; fi
        local target
        target=$(readlink -f "$xr" 2>/dev/null || true)
        if [ -z "$target" ] || [ ! -e "$target" ]; then echo none
        elif [ "$target" = "$(readlink -f "$monado_xr")" ]; then echo monado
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
          systemctl --user stop monado.socket monado.service
          stash_steamvr_paths
          systemctl --user restart wivrn.service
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

  xdg.configFile."openxr_monado/1/active_runtime.json".source = "${osConfig.services.monado.package}/share/openxr/1/openxr_monado.json";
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
