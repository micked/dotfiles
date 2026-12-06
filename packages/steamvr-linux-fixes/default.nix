# BnuuySolutions/SteamVRLinuxFixes: an implicit Vulkan layer that patches
# SteamVR's vrcompositor (refresh-rate selection, present timing, ...).
#
# display-mode-filter.patch adds STEAMVR_LINUX_FIXES_REFRESH / refreshHz: hide
# every direct-mode display mode except the given refresh rate. vrcompositor
# only picks among modes matching the HMD's reported resolution, so this is the
# only way to get the Bigscreen Beyond's 3840x1920@90 mode while its
# 5088x2544@75 mode is listed. null leaves the mode list alone.
{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  vulkan-headers,
  vulkan-loader,
  refreshHz ? null,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "steamvr-linux-fixes";
  version = "0-unstable-2026-10-06";

  src = fetchFromGitHub {
    owner = "BnuuySolutions";
    repo = "SteamVRLinuxFixes";
    rev = "b95aa0d558ffece98362ca2ff1607307d817b2dd";
    fetchSubmodules = true; # funchook
    hash = "sha256-Ls8pP/PDh3Zn2BQv+D/XCUAzFCV6NqlBm1TOSs/tQgo=";
  };

  patches = [./display-mode-filter.patch];

  # No .git in the source; report the pinned revision in the layer's log line.
  # vrcompositor runs in the Steam runtime and has its own libstdc++ loaded
  # already, so link ours statically and keep its symbols private.
  postPatch =
    ''
      substituteInPlace CMakeLists.txt \
        --replace-fail 'GIT_COMMIT_HASH="''${GIT_COMMIT_HASH}"' 'GIT_COMMIT_HASH="${finalAttrs.src.rev}"'
      # (upstream's CMakeLists.txt has no trailing newline)
      printf '\n%s\n' 'target_link_options(steamvr_linux_fixes PRIVATE -static-libstdc++ -static-libgcc -Wl,--exclude-libs,ALL)' >> CMakeLists.txt
    ''
    + lib.optionalString (refreshHz != null) ''
      echo 'target_compile_definitions(steamvr_linux_fixes PRIVATE DEFAULT_DISPLAY_REFRESH_HZ=${toString refreshHz})' >> CMakeLists.txt
    '';

  nativeBuildInputs = [cmake];
  buildInputs = [vulkan-headers vulkan-loader];

  # funchook FetchContent's its disassembler; hand it the tag it pins instead.
  cmakeFlags = [
    (lib.cmakeFeature "FETCHCONTENT_SOURCE_DIR_DISTORM" "${fetchFromGitHub {
      owner = "gdabah";
      repo = "distorm";
      rev = "3.5.2b";
      hash = "sha256-2ftEV3TMS3HT7f96k+Pwt3Mm31fVEXcHpcbbz05jycU=";
    }}")
  ];

  # The manifest's relative library_path would resolve next to wherever the
  # manifest is linked from (e.g. ~/.local/lib), not into the store.
  postInstall = ''
    manifest=$out/share/vulkan/implicit_layer.d/VkLayer_steamvr_linux_fixes.json
    substituteInPlace "$manifest" \
      --replace-fail '"../../../lib/libsteamvr_linux_fixes.so"' "\"$out/lib/libsteamvr_linux_fixes.so\""
  '';

  meta = {
    description = "Vulkan layer fixing SteamVR's compositor on Linux";
    homepage = "https://github.com/BnuuySolutions/SteamVRLinuxFixes";
    license = lib.licenses.mit;
    platforms = ["x86_64-linux"];
  };
})
