{
  description = "qoiz";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
      };
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          zig_0_17
          zls_0_17
          libGL
          xorg.libX11
          xorg.libXrandr
          xorg.libXinerama
          xorg.libXi
          xorg.libXcursor
        ];

        shellHook = ''
          nu
        '';

      };
    };
}
