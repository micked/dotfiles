# The WiVRn revision both ends are built from. The client/server handshake
# compares a hash of the serialised protocol types (common/protocol_version.h),
# so the board's client and the PC's server have to come from the same
# commit; nixpkgs' wivrn (26.9) predates the client's V4L2 decoder (2191884e,
# 2026-09-25) and wouldn't talk to it.
#
# To bump: update rev/hash, then `monadoRev` from the new tree's `monado-rev`
# and its hash:
#   nix run nixpkgs#nix-prefetch-github -- WiVRn WiVRn --rev <rev>
#   nix run nixpkgs#nix-prefetch-git -- --url https://gitlab.freedesktop.org/monado/monado.git --rev <monado-rev>
{ fetchFromGitHub, fetchgit }:
rec {
  version = "26.9-unstable-2026-11-11";
  rev = "c26740b62dc1371948efa8d4072ffdf43e8965f9";

  src = fetchFromGitHub {
    owner = "WiVRn";
    repo = "WiVRn";
    inherit rev;
    hash = "sha256-E1Shf36zSTr0ekg9mF2/v7wD+iPgxkuQyp6/jVJhMos=";
  };

  # Only the server builds Monado (as its compositor), from this exact rev.
  monadoSrc = fetchgit {
    url = "https://gitlab.freedesktop.org/monado/monado.git";
    rev = "8b259763fdd23c46592fd4cdd30b4eea997d4b70";
    hash = "sha256-yGkuD2jAG/ACSGkH1Cz8o23wHLtEqtNCUe2kS5OyC68=";
  };

  # GitVersion.cmake can't ask git inside the sandbox; these end up in the
  # version string both ends log.
  cmakeVersionFlags = [
    "-DGIT_DESC=v${version}"
    "-DGIT_COMMIT=${rev}"
  ];
}
