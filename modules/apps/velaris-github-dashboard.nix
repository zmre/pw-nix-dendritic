{inputs, ...}: {
  # Nightly GitHub activity journals in ~/iCloud/dashboard/github, written by
  # ledgeline-repo-journal from the ledgeline flake input (it needs a ledgeline
  # with the `user` subcommand and download tracking):
  # - NAME.journal per repo below: commits, lines of code, issues, PRs, stars,
  #   forks, watchers, traffic, releases, release and crates.io downloads;
  # - github-user-zmre-YEAR.journal: zmre's activity in every other repo;
  # - github.journal: the root including them, rewritten each run.
  # velaris only: two Macs appending to the same iCloud files would make
  # conflicted copies.
  flake.modules.homeManager.velaris-github-dashboard = {
    pkgs,
    lib,
    config,
    ...
  }: let
    inherit (pkgs.stdenvNoCC.hostPlatform) system;
    home = config.home.homeDirectory;
    repoJournal = inputs.ledgeline.packages.${system}.ledgeline-repo-journal;
    login = "zmre";
    # Each repo zmre/NAME gets NAME.journal (ledgeline.journal is already there).
    repos = ["ledgeline" "pwnvim" "nix-pai" "ironstash" "mbr-markdown-browser" "contacts2mdsync"];
    # Extra flags for the user journal, e.g. ["--public-only"] or ["--skip" "IronCoreLabs/*"].
    userFlags = [];
    dashDir = "${home}/Library/Mobile Documents/com~apple~CloudDocs/dashboard/github";
    # Clones the repo syncs read commits from (no working tree). Re-cloned when missing.
    cloneDir = "${home}/.local/state/github-dashboard/repos";
    logFile = "${home}/Library/Logs/github-dashboard.log";
    bash = "${pkgs.bash}/bin/bash";
    sysPath = "/usr/bin:/bin:/usr/sbin:/sbin"; # brctl, nc, caffeinate, osascript, cmp

    script = pkgs.writeText "github-dashboard.sh" ''
      set -u
      export PATH=${lib.makeBinPath [repoJournal pkgs.git pkgs.gh pkgs.coreutils]}:${sysPath}
      # Ignore ~/.gitconfig (URL rewrites, pagers, diff drivers): fetches and
      # numstat output must not depend on personal git settings.
      export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
      dash=${lib.escapeShellArg dashDir}
      clones=${lib.escapeShellArg cloneDir}
      login=${lib.escapeShellArg login}
      repos=(${lib.escapeShellArgs repos})
      user_flags=(${lib.escapeShellArgs userFlags})
      failed=()

      log() { echo "$(date '+%F %T') $*"; }
      notify() {
        osascript -e "display notification \"$1\" with title \"GitHub dashboard\" sound name \"Basso\"" || true
      }

      log "starting (pid $$)"
      # Stay awake until this script exits; fds detached so launchd doesn't wait on it.
      caffeinate -i -w $$ </dev/null >/dev/null 2>&1 &

      # After a wake the network may not be up yet: wait up to ~10 min for GitHub.
      online() { nc -z -G 5 api.github.com 443 >/dev/null 2>&1; }
      for _ in $(seq 1 20); do online && break; sleep 30; done
      if ! online; then
        log "GitHub unreachable; skipping this run"
        exit 0
      fi

      # iCloud Drive is TCC-protected. launchd starts this bash, so it is the
      # "responsible process", and git, gh and curl inherit its access.
      if ! mkdir -p "$dash" || ! ls "$dash" >/dev/null; then
        log "no access to $dash: grant Full Disk Access to ${bash} (again whenever that path changes)"
        notify "No access to iCloud Drive. See ~/Library/Logs/github-dashboard.log"
        exit 1
      fi
      mkdir -p "$clones"

      # An evicted iCloud file is only a .NAME.icloud placeholder. Download it
      # first: a sync that finds no file starts a new journal from scratch.
      materialize() {
        local f=$1 stub
        stub="$(dirname "$f")/.$(basename "$f").icloud"
        [ -e "$f" ] && return 0
        [ -e "$stub" ] || return 0 # genuinely new: the sync creates it
        brctl download "$f" >/dev/null 2>&1 || true
        for _ in $(seq 1 90); do
          [ -e "$f" ] && return 0
          sleep 2
        done
        return 1
      }

      # A clone with no working tree; the sync fetches origin/<default branch>
      # itself (--fetch). HTTPS with gh's token, so no ssh-agent is needed.
      clone_dir() {
        local r=$1 d="$clones/''${1#*/}"
        if [ ! -d "$d/.git" ]; then
          rm -rf "$d"
          git -c 'credential.helper=!gh auth git-credential' \
            clone --quiet --no-checkout "https://github.com/$r.git" "$d" >&2 || return 1
          git -C "$d" config credential.helper '!gh auth git-credential'
        fi
        echo "$d"
      }

      # The root lists only files that exist: hledger rejects an include, or an
      # include glob, that matches nothing. Rewritten only when it changes.
      write_root() {
        local root="$dash/github.journal" tmp name u
        tmp=$(mktemp) || return 1
        {
          echo "; GitHub dashboard root, rewritten by the velaris-github-dashboard launchd job."
          echo "; Edit modules/apps/velaris-github-dashboard.nix, not this file."
          for name in "''${repos[@]}"; do
            if [ -e "$dash/$name.journal" ]; then echo "include $name.journal"; fi
          done
          for u in "$dash"/github-user-*.journal; do
            if [ -e "$u" ]; then echo "include $(basename "$u")"; fi
          done
        } >"$tmp"
        if cmp -s "$tmp" "$root"; then rm -f "$tmp"; else mv "$tmp" "$root"; fi
      }

      # Repo journals first: the user journal leaves out every repo the root has
      # a journal for.
      stubs_left=0
      for name in "''${repos[@]}"; do
        r="$login/$name"
        f="$dash/$name.journal"
        if ! materialize "$f"; then
          log "$f is still only in iCloud; skipping $r"
          failed+=("$r")
          stubs_left=1
          continue
        fi
        if ! d=$(clone_dir "$r"); then
          log "couldn't clone $r"
          failed+=("$r")
          continue
        fi
        log "sync $r"
        ledgeline-repo-journal sync --file "$f" --repo "$r" --git-dir "$d" --fetch || failed+=("$r")
      done

      for stub in "$dash"/.github-user-*.journal.icloud; do
        [ -e "$stub" ] || continue
        b=$(basename "$stub")
        b=''${b#.}
        materialize "$dash/''${b%.icloud}" || stubs_left=1
      done

      # A repo journal missing from the root would put that repo's activity in
      # the user journal as well, counted twice, so a placeholder skips it.
      if [ "$stubs_left" = 0 ]; then
        write_root
        log "user $login"
        ledgeline-repo-journal user "$login" --root "$dash/github.journal" "''${user_flags[@]}" ||
          failed+=("user $login")
        write_root
      else
        log "skipping the user journal: a journal is still only in iCloud"
      fi

      if [ ''${#failed[@]} -gt 0 ]; then
        log "FAILED: ''${failed[*]}"
        notify "Sync failed for ''${failed[*]}. See ~/Library/Logs/github-dashboard.log"
        exit 1
      fi
      log "done"
    '';
  in {
    launchd.agents.velaris-github-dashboard = {
      enable = true;
      config = {
        # bash is launched directly so it is the TCC "responsible process": grant
        # it Full Disk Access (or allow its iCloud Drive prompt), and again when
        # its store path changes (the log names it).
        ProgramArguments = [bash "${script}"];
        # Calendar interval (not StartInterval): if asleep at 3:15, runs once on wake.
        StartCalendarInterval = [
          {
            Hour = 3;
            Minute = 15;
          }
        ];
        ProcessType = "Background";
        LowPriorityIO = true;
        Nice = 10;
        StandardOutPath = logFile;
        StandardErrorPath = logFile;
      };
    };
  };
}
