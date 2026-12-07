{
  description = "Open Design — local-first design daemon (headless server package)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f (
            import nixpkgs {
              inherit system;
              config.allowUnfreePredicate = pkg: nixpkgs.lib.getName pkg == "claude-code";
            }
          )
        );
    in
    {
      packages = forAllSystems (pkgs: rec {
        open-design = pkgs.callPackage ./nix/package.nix { };
        # Pinned alongside open-design so hosts on older nixpkgs still get a
        # current Claude Code CLI.
        claude-code = pkgs.claude-code;
        default = open-design;
      });

      nixosModules = rec {
        open-design = import ./nix/module.nix self;
        default = open-design;
      };
    };
}
