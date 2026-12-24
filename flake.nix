{
  description = "Auto-updating prebuilt NInfer for the RTX 3090, with a NixOS module";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
    in
    {
      packages.${system} = rec {
        ninfer = pkgs.callPackage ./package.nix { };
        download-qwen4 = pkgs.callPackage ./download.nix { };
        default = ninfer;
      };

      nixosModules.default = import ./module.nix self;
    };
}
