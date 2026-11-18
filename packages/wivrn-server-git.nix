# nixpkgs' WiVRn server, rebuilt from the commit the Dragon Q8B's client comes
# from (wivrn-src.nix), so the two agree on the protocol hash. Copied from
# ~/sync/dev/dragon_link/pkgs/wivrn-server-git.nix; wivrn-src.nix is kept
# byte-identical to the one there, so to bump both ends:
#
#   cp ~/sync/dev/dragon_link/pkgs/wivrn-src.nix packages/
{
  wivrn,
  callPackage,
  applyPatches,
}:
let
  src' = callPackage ./wivrn-src.nix { };
in
wivrn.overrideAttrs (finalAttrs: old: {
  inherit (src') version src;

  monado = applyPatches {
    src = src'.monadoSrc;
    postPatch = ''
      ${finalAttrs.src}/patches/apply.sh ${finalAttrs.src}/patches/monado/*
    '';
  };

  # The upstream check compares against monado.src.rev, which applyPatches
  # over fetchgit doesn't carry through.
  postUnpack = ''
    theirMonadoRev=$(cat ${finalAttrs.src.name}/monado-rev)
    if [ "$theirMonadoRev" != "${src'.monadoSrc.rev}" ]; then
      echo "monado-rev is $theirMonadoRev, wivrn-src.nix pins ${src'.monadoSrc.rev}" >&2
      return 1
    fi
  '';

  cmakeFlags =
    builtins.filter (
      f: !(builtins.match "-DGIT_TAG.*" f != null) && !(builtins.match "-DFETCHCONTENT_SOURCE_DIR_MONADO.*" f != null)
    ) old.cmakeFlags
    ++ src'.cmakeVersionFlags
    ++ [ "-DFETCHCONTENT_SOURCE_DIR_MONADO=${finalAttrs.monado}" ];
})
