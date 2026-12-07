{
  lib,
  stdenv,
  nodejs_24,
  pnpm_10,
  fetchPnpmDeps,
  pnpmConfigHook,
  python3,
  makeBinaryWrapper,
}:
let
  pnpm = pnpm_10.override { nodejs-slim = nodejs_24; };
  root = ../.;
  # Only the inputs the daemon + static web export need. Keeping docs, e2e,
  # specs, etc. out of the source avoids rebuilds when unrelated files change.
  src = lib.fileset.toSource {
    inherit root;
    fileset = lib.fileset.unions (
      [
        ../package.json
        ../pnpm-lock.yaml
        ../pnpm-workspace.yaml
        ../scripts
        ../apps
        ../packages
        ../tools
        ../shells
        ../e2e/package.json
        ../skills
        ../design-systems
        ../design-templates
        ../craft
        ../prompt-templates
        ../assets
        ../data
        ../plugins
      ]
    );
  };
  # Workspace packages whose dependency closure we install and build.
  workspaces = [
    "@open-design/daemon..."
    "@open-design/web..."
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "open-design";
  version = (lib.importJSON ../package.json).version;
  inherit src;

  pnpmWorkspaces = workspaces;
  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname version src pnpmWorkspaces;
    inherit pnpm;
    fetcherVersion = 5;
    hash = "sha256-C3XNPBsZGFUUUFiWxhFW/TQwbVnBVmr3IaZs+MBUGus=";
  };

  nativeBuildInputs = [
    nodejs_24
    pnpm
    pnpmConfigHook
    python3
    makeBinaryWrapper
  ];

  env = {
    CI = "true";
    NEXT_TELEMETRY_DISABLED = "1";
  };

  buildPhase = ''
    runHook preBuild

    # Native addon: compile better-sqlite3 against the Nix node headers.
    pnpm rebuild --filter @open-design/daemon better-sqlite3 \
      || (cd node_modules/.pnpm/better-sqlite3@*/node_modules/better-sqlite3 \
          && npm_config_nodedir=${nodejs_24} ${nodejs_24}/lib/node_modules/npm/bin/node-gyp-bin/node-gyp rebuild)

    # Build workspace libraries the daemon and web import, then the apps.
    pnpm --filter "@open-design/daemon^..." --filter "@open-design/web^..." \
      --workspace-concurrency=4 run build
    pnpm --filter @open-design/daemon run build
    pnpm --filter @open-design/web exec next build

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    app=$out/lib/open-design
    mkdir -p $app/apps/web $out/bin

    # Production deploy of the daemon with its own flat node_modules.
    pnpm --config.inject-workspace-packages=true --filter @open-design/daemon deploy --prod --offline $app/apps/daemon
    find $app/apps/daemon/node_modules -xtype l -delete || true

    cp -r apps/web/out $app/apps/web/out
    cp -r skills design-systems design-templates craft prompt-templates data $app/
    mkdir -p $app/assets $app/plugins
    cp -r assets/frames assets/community-pets $app/assets/
    cp -r plugins/_official $app/plugins/
    if [ -d plugins/registry ]; then cp -r plugins/registry $app/plugins/; fi
    cp package.json $app/

    makeWrapper ${lib.getExe nodejs_24} $out/bin/open-design \
      --set-default NODE_ENV production \
      --add-flags "$app/apps/daemon/dist/cli.js"

    runHook postInstall
  '';

  meta = {
    description = "Open Design daemon + web UI (headless)";
    homepage = "https://github.com/nexu-io/open-design";
    license = lib.licenses.asl20;
    mainProgram = "open-design";
    platforms = lib.platforms.linux;
  };
})
