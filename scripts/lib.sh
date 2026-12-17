# Shared by the scripts that start and stop Sosia. Source it; don't run it.

sosia_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sosia_app="$sosia_root/build/Sosia.app"
sosia_exe="$sosia_app/Contents/MacOS/Sosia"

# Pids of Sosia processes started from this repo's build, with or without arguments. Prints nothing if none.
sosia_pids() {
  pgrep -f "^$sosia_exe( |\$)" || true
}
