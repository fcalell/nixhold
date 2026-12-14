# Where the operator's checkouts live, as an absolute path: a
# checkout directory (`nixhold.home.repositoriesDir`, the framework's
# default when none is given) with its leading `~` resolved against
# one home. modules/home derives `nixhold.home.repositoriesPath` from
# it with the configured directory; the installer images, which
# evaluate no host, with the default, so the clone they make lands
# where the installed system looks for it.
{
  home,
  repositoriesDir ? (import ./defaults.nix).repositoriesDir,
}:
import ./expand-home.nix home repositoriesDir
