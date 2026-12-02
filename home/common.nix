{ pkgs, ... }:

{
  home.packages = with pkgs; [
    ripgrep
    dnsutils # dig, nslookup, etc.
    gh
  ];

  programs.git.enable = true;
  programs.git.lfs.enable = true;
  programs.git.settings."url \"git@github.com:\"".insteadOf = "https://github.com/";
  programs.home-manager.enable = true;

  # GPG. gpg-agent's pinentry is platform-specific -- set per-host.
  programs.gpg.enable = true;

  # Shell configuration -- platform-specific bits (Homebrew, macOS Keychain)
  # are layered on top in home/darwin.nix.
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    profileExtra = ''
      # oh-my-zsh's kubectl plugin needs this set (and existing) before it's sourced
      export ZSH_CACHE_DIR="$HOME/.cache/zsh"
      mkdir -p "$ZSH_CACHE_DIR/completions"
    '';

    plugins = [
      {
        name = "kubectl";
        src = "${pkgs.oh-my-zsh}/share/oh-my-zsh/plugins/kubectl";
      }
    ];
    initContent = ''
      # Nix
      if [ -e '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh' ]; then
        . '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh'
      fi

      # The kubectl plugin above only defines its aliases if `kubectl` is
      # already on $PATH the moment it's sourced, once, at shell startup --
      # it misses kubectl pulled in later by direnv/nix-direnv (e.g. a
      # project flake's devShell). If kubectl isn't around yet, keep
      # checking on each prompt and load the plugin's aliases the first
      # time kubectl actually shows up.
      if (( ! $+commands[kubectl] )); then
        _kubectl_plugin_autoload() {
          (( $+commands[kubectl] )) || return
          autoload -Uz add-zsh-hook
          add-zsh-hook -d precmd _kubectl_plugin_autoload
          source "${pkgs.oh-my-zsh}/share/oh-my-zsh/plugins/kubectl/kubectl.plugin.zsh"
        }
        autoload -Uz add-zsh-hook
        add-zsh-hook precmd _kubectl_plugin_autoload
      fi

      # GitHub token for Nix fetches (github: inputs, flake updates), so they
      # don't hit the 60 req/hour anonymous API rate limit. Fetched from gh
      # per invocation and passed via NIX_CONFIG, so it's never written to a
      # file and only reaches the command being run, not the whole shell
      # environment. Without a gh login, the command runs unauthenticated.
      _with_nix_github_token() {
        local token config
        token=$(gh auth token 2>/dev/null)
        if [[ -n $token ]]; then
          config="access-tokens = github.com=$token"
          [[ -n $NIX_CONFIG ]] && config+=$'\n'"$NIX_CONFIG"
          NIX_CONFIG=$config "$@"
        else
          "$@"
        fi
      }
      # Only for commands likely to hit GitHub: resolving refs in `nix flake
      # update`/`lock`, or anything naming a github: flake. Everything else
      # (builds/evals of already-fetched flakes) skips the gh call.
      nix() {
        if [[ $1 == flake && $2 == (update|lock) ]] || (( ''${@[(I)*github:*]} )); then
          _with_nix_github_token command nix "$@"
        else
          command nix "$@"
        fi
      }
    '';
  };

  # fzf-powered history search (ctrl-r), file/dir completion (**<tab>)
  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  # Direnv integration
  programs.direnv = {
    enable = true;
    enableZshIntegration = true;
    nix-direnv.enable = true;
  };

  # Workaround for nix-direnv 3.2.0 (nix-community/nix-direnv#786):
  # _nix_refresh_gcroots touches .direnv/flake-profile-*, which also matches the
  # watched flake-profile-<hash>.rc, so every load invalidates every other
  # shell's cache and two terminals in one repo reload each other forever.
  # Upstream's fix (PR #790) drops the refresh entirely; nothing here needs it
  # (no nh, no mtime-based gcroot cleaner), so make it a no-op.
  # Sourced after home-manager's hm-nix-direnv.sh thanks to the zz- prefix; kept
  # out of direnvrc because nix-direnv watches that file itself.
  # Remove once nixpkgs ships a nix-direnv with #790 merged.
  home.file.".config/direnv/lib/zz-nix-direnv-no-gcroot-touch.sh".text = ''
    _nix_refresh_gcroots() { :; }
  '';

  # Ghostty terminal. ghostty-bin (prebuilt) only exists for aarch64-darwin
  # in nixpkgs; everywhere else falls back to the source build.
  programs.ghostty = {
    enable = true;
    package = if pkgs.stdenv.hostPlatform.system == "aarch64-darwin"
      then pkgs.ghostty-bin
      else pkgs.ghostty;
    settings = {
      font-family = "FiraCode Nerd Font Mono";
      font-size = 22;
      background = "#0d0f16";
      window-padding-x = 8;
      window-padding-y = 8;
      # In bytes, not lines (Ghostty default is 10 MB). 100 MB per surface,
      # allocated lazily as scrollback fills.
      scrollback-limit = 100000000;
      mouse-hide-while-typing = true;
      keybind = [
        "global:cmd+shift+y=toggle_quick_terminal"
      ];
      copy-on-select = "clipboard";
    };
  };

  # Starship prompt
  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    settings = {
      format = ''
        $os$directory$git_branch$git_state$git_status$kubernetes$nix_shell$cmd_duration$status
        $character'';

      # Which machine this prompt is on: the Apple logo on the Mac, the NixOS
      # snowflake in the mixos guest. Nerd Font glyphs, written as code points
      # because the characters themselves are invisible in most editors.
      os = {
        disabled = false;
        format = "[$symbol]($style)";
        style = "bold blue";
        symbols = {
          Macos = builtins.fromJSON ''"\uf179 "''; # nf-fa-apple
          NixOS = builtins.fromJSON ''"\uf313 "''; # nf-linux-nixos
        };
      };

      kubernetes = {
        disabled = false;
        format = "[$symbol$context( \\($namespace\\))]($style) ";
        style = "bold blue";
      };

      status = {
        disabled = false;
        style = "bold red";
      };

      cmd_duration = {
        min_time = 2000;
        style = "bold yellow";
      };

      character = {
        success_symbol = "[❯](bold green)";
        error_symbol = "[❯](bold red)";
      };
    };
  };

  # Neovim configuration files
  home.file.".config/nvim/lua" = {
    source = ../nvim/lua;
    recursive = true;
  };

  # Neovim configuration
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
    withRuby = false;
    withPython3 = false;

    plugins = with pkgs.vimPlugins; [
      # Color scheme
      tokyonight-nvim

      # LSP and completion
      nvim-lspconfig
      nvim-cmp
      cmp-nvim-lsp
      cmp-buffer
      cmp-path
      cmp-cmdline
      luasnip
      cmp_luasnip

      # Treesitter
      (nvim-treesitter.withPlugins (p: [
        p.go
        p.terraform
        p.hcl
        p.yaml
        p.lua
        p.vim
        p.bash
        p.python
        p.json
        p.markdown
      ]))

      # Telescope
      telescope-nvim
      telescope-fzf-native-nvim
      plenary-nvim

      # File explorer
      nvim-tree-lua
      nvim-web-devicons

      # Status line
      lualine-nvim

      # Git integration
      gitsigns-nvim
      diffview-nvim

      # Quality of life
      comment-nvim
      nvim-autopairs
      which-key-nvim
    ];

    extraPackages = with pkgs; [
      # LSP servers
      gopls
      terraform-ls
      yaml-language-server
      bash-language-server

      # Formatters and linters
      gofumpt
      gotools
      shfmt
      shellcheck
    ];

    initLua = ''
      -- Load configuration modules
      require('config.settings')
      require('config.lsp')
      require('config.completion')
      require('config.treesitter')
      require('config.telescope')
      require('config.plugins')
    '';
  };
}
