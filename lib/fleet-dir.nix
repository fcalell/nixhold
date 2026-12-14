# Where the fleet checkout lives in a checkout directory: `<repo>` of
# `layout.repoUrl`'s `<owner>/<repo>`, under <repositoriesPath>.
# `programs.nixhold.fleetDir` defaults to it (modules/cli), and the
# installer images clone there (lib/installer.nix), so the installed
# system looks for the checkout where the install put it.
repositoriesPath: repoUrl: "${repositoriesPath}/${baseNameOf repoUrl}"
