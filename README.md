# akgm dotfiles

[![Last Commit](https://img.shields.io/github/last-commit/akgm3i/.dotfiles)](https://github.com/akgm3i/.dotfiles/commits/master)


## About

### OS

macOS (Intel / Apple Silicon) / Linux / Ubuntu (WSL2)

### Tools

- `Git`: Git global config & ignore
- `GitHub CLI (gh)`: GitHub CLI settings
- `iTerm2`: macOS terminal preferences
- `Mise`: Polyglot runtime & CLI tool manager
- `Sheldon`: Zsh plugin manager
- `Zsh`: Primary interactive shell
- `Bash`: Standalone POSIX-compatible fallback shell

## インストール

```bash
curl -fsSL https://raw.githubusercontent.com/akgm3i/.dotfiles/master/install.sh | bash
```

既にローカルにリポジトリをクローンしている場合は、リポジトリ直下で実行できます。シンボリックリンクのみを再適用したい場合は `--links-only` を指定します。

```bash
./install.sh --links-only
```

### インストール内容

`install.sh` は以下の処理を順に実行する。

1.  システム依存関係のチェック:
    *   `git`, `zsh`, `curl`（Linux の場合は加えて `cc`, `make` などの C ビルドツール）がインストールされているかを確認する。
    *   必要なコマンドがすべて揃っている場合は、`brew` や `apt-get` などのパッケージマネージャの更新・インストール処理を完全にスキップする。
    *   不足がある場合のみ、OS に応じて `brew` (macOS) または `apt-get` / `dnf` / `pacman` / `apk` (Linux) でインストールする（macOS で Homebrew が未導入の場合は自動インストールする）。

2.  .dotfiles のクローン / fast-forward 更新:
    *   `DOTPATH` で指定された場所にリポジトリが存在しない場合、[.dotfiles](https://github.com/akgm3i/.dotfiles) をクローンする。
    *   既に存在する場合は `git pull --ff-only` により fast-forward 更新を行う（upstream 未設定やローカル変更・分岐がある場合はスキップする）。

3.  ファイル単位のシンボリックリンク作成:
    *   設定ファイルへのシンボリックリンクを `$XDG_CONFIG_HOME` や `$HOME` 配下にファイル単位で作成する。
    *   従来のディレクトリ単位のシンボリックリンクが存在する場合は自動的にファイル単位へマイグレーションし、`gh/hosts.yml` や `*secret*.zsh` などのローカル認証・秘密ファイルは Git 管理外のまま保持する。
    *   既存のファイル等と衝突する場合は、`$XDG_DATA_HOME/dotfiles/backup_YYYYMMDDHHMMSS/` 以下にバックアップする。
    *   macOS 環境では iTerm2 の設定参照先を `$XDG_CONFIG_HOME/iterm2` に設定し、終了時の自動上書きを防ぐため保存モードを手動（`Manually`）に設定する。
    *   `./install.sh --links-only` でシンボリックリンクの作成のみを再実行できる。

4.  `mise` によるツール導入:
    *   `mise` が未導入の場合はインストールし、`$XDG_CONFIG_HOME/mise/config.toml` を `mise trust` した上で `mise install` を実行する。
    *   `sheldon` が未利用・未導入の場合はフォールバックとしてスタンドアロンインストールを行う。

5.  デフォルトシェルの Zsh への切り替え:
    *   対話環境（`CI` 等を除く）でデフォルトシェルが Zsh でない場合、`chsh` により Zsh へ変更する。

### 環境変数

#### `DOTPATH`

.dotfiles リポジトリをクローン・参照する場所を指定する。
未指定の場合、ローカルのリポジトリ直下から `install.sh` を実行したときはそのリポジトリディレクトリ、それ以外（`curl ... | bash` 等）のときは `$HOME/.dotfiles` となる。

> 例: `~/Projects/github.com/akgm3i/.dotfiles` にインストールする場合
> ```bash
> curl -fsSL https://raw.githubusercontent.com/akgm3i/.dotfiles/master/install.sh | DOTPATH="$HOME/Projects/github.com/akgm3i/.dotfiles" bash
> ```

## アンインストール

```bash
./uninstall.sh
```

管理対象のシンボリックリンクのみを削除し、`install.sh` 実行時に作成したバックアップを復元する（Git 管理外のローカルファイルや外部シンボリックリンクは保持される）。非対話環境も含めてスタンドアロン導入した `sheldon` / `mise` 本体もあわせて削除する場合は `./uninstall.sh --purge-tools` を指定する（その場合も `~/.config/mise` 内の未管理設定や復元済み設定は保持される）。

## Zsh設定
### Plugins
- [romkatv/zsh-defer](https://github.com/romkatv/zsh-defer): Deferred loading of plugins in Zsh
- [sindresorhus/pure](https://github.com/sindresorhus/pure): Pretty, minimal and fast ZSH prompt
- [zsh-users/zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions): Fish-like autosuggestions for Zsh
- [zsh-users/zsh-completions](https://github.com/zsh-users/zsh-completions): Additional completion definitions for Zsh
- [zsh-users/zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting): Fish shell like syntax highlighting for Zsh

### Aliases
#### Common aliases (shared with Bash)
##### ls

| Alias | Command | Description |
| :--- | :--- | :--- |
| `..` | `cd ../` | Move to parent directory |
| `ls` | `eza --git --icons` | List files with eza (git & icons) |
| `ld` | `eza -ld` | Show info about the directory |
| `ll` | `eza -lF` | Show long file information |
| `la` | `eza -aF` | Show hidden files |
| `lla` | `eza -laF` | Show hidden all files |
| `lx` | `eza -lXB` | Sort by extension |
| `lk` | `eza -lSr` | Sort by size, biggest last |
| `lt` | `eza -ltr` | Sort by date, most recent last |
| `lc` | `eza -ltcr` | Sort by and show change time, most recent last |
| `lu` | `eza -ltur` | Sort by and show access time, most recent last |
| `lr` | `eza -lR` | Recursive ls |

##### cat

| Alias | Command | Description |
| :--- | :--- | :--- |
| `cat` | `bat` | Display file content with bat |

## Bash設定

Bash は `sheldon` を必要としないシンプルなスタンドアロン構成を採用している。

- `bash/.bashrc` と `bash/.bash_profile` をそれぞれ `~/.bashrc` / `~/.bash_profile` へリンクする。
- `bash/.bashrc` は `shell/env.sh`（共通環境変数・`PATH`）と `shell/aliases.sh`（共通エイリアス）を直接読み込み、Zsh と基本環境を共有する。
- `mise` が存在する場合は `mise activate bash` を有効化し、`~/.bashrc.local` や `~/.bash_profile.local` が存在すれば続けて読み込む。

## シェル環境・履歴・ローカル秘密設定

- **言語ツール bin の `PATH` 優先順位 (`shell/env.sh`)**:
  - 有効化済みの仮想環境（`$VIRTUAL_ENV/bin`）がある場合は先頭を維持し、以降は `DOTPATH/bin` > `~/bin` > `~/.local/bin` > `mise/shims` > `${CARGO_HOME:-$MISE_CARGO_HOME}/bin`（既存の `~/.cargo/bin` がある場合は続けて追加） > `$XDG_DATA_HOME/npm/bin` > `${GOBIN:-${GOPATH%%:*}/bin}` > Homebrew / システム `PATH` の順で解決する。
  - `CARGO_HOME` / `RUSTUP_HOME` 自体は未設定時に上書きしないため、既存の `~/.cargo` や `~/.rustup` 環境とも共存する（外部で `CARGO_HOME` または `MISE_CARGO_HOME` を指定した場合はそのパスを優先する）。
- **Zsh キーバインド・`fzf` 統合 (`zsh/20_keybinds.zsh`)**:
  - ZLE 有効な対話シェルかつ `fzf` 0.48+ の環境では `fzf --zsh` により `Ctrl-R`（履歴）・`Ctrl-T`（ファイル）・`Alt-C`（ディレクトリ移動）・`**<Tab>`（`fzf-completion`）が有効になる（旧版 `fzf` 環境では安全な `Ctrl-R` フォールバックが動作する）。
- **Zsh 履歴管理 (`zsh/.zshenv`, `zsh/50_setopt.zsh`)**:
  - 履歴は `${XDG_STATE_HOME}/zsh/history`（ディレクトリ権限 `0700`）に `inc_append_history` で実行ごとに即時追記される（開いている別タブの `↑` 履歴には混ざらない）。
  - 一時的なトークン指定など履歴に残したくないコマンドは、**先頭に半角スペースを入れて実行**すると `hist_ignore_space` により記録されない。
- **ローカル秘密設定 (`sheldon/plugins.toml`, `zsh/99_deinit.zsh`)**:
  - `$ZDOTDIR/*secret*.zsh`（`~/.config/zsh/*secret*.zsh`）は Git 管理外とし、`sheldon` の直接読込から除外した上で `99_deinit.zsh` の権限検査を経て1回だけ読み込む。
  - `chmod 600` を推奨する。他ユーザ所有、グループ/その他ユーザ書込可能（`0660` / `0666` 等）、または権限検証不能なファイルは安全のため読込をスキップする。

## Mise設定

`mise/config.toml` で以下のツールと言語ランタイムを管理する。

### Tools

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| `antigravity-cli` | `latest` | Antigravity CLI |
| `bat` | `latest` | `cat` 代替のファイル表示 |
| `cmake` | `latest` | CMake ビルドツール |
| `codex` | `latest` | OpenAI Codex CLI |
| `eza` | `latest` | `ls` 代替のファイル一覧 |
| `fd` | `10.3.0` | ファイル検索 |
| `fzf` | `latest` | fuzzy finder |
| `gh` | `latest` | GitHub CLI |
| `ghq` | `latest` | repository manager |
| `http:gwscli` | `current` | Google Workspace CLI |
| `jq` | `latest` | JSON processor |
| `neovim` | `latest` | テキストエディタ |
| `cargo:sheldon` | `0.8.5` | Zsh プラグインマネージャー（`vendored` feature） |
| `usage` | `latest` | CLI usage helper |
| `yarn` | `1` | JavaScript パッケージマネージャー |

### Languages

| Runtime | Version |
| :--- | :--- |
| `deno` | `2.5` |
| `go` | `1.25` |
| `node` | `22` |
| `python` | `3.13` |
| `rust` | `1.89` |

## テスト

`./tests/run.sh` で構文検証・ShellCheck（導入済み環境または `--require-shellcheck` 指定時）・全テストスイートを一括実行できる。自動収集の対象範囲は以下の通り。

- **POSIX `sh`（`sh -n` + ShellCheck）**: `shell/*.sh`
- **Bash（`bash -n` + ShellCheck）**: `install.sh`, `uninstall.sh`, `bash/.bashrc`, `bash/.bash_profile`, `bash/*.bash`, および `scripts/`・`tests/` 配下の全 `*.sh`（`tests/fixtures/*` を除く）
- **Zsh（`zsh -n`）**: `zsh/.zshenv`, `zsh/.zshrc`, `zsh/*.zsh`（`*secret*.zsh` を除く）, `bin/motd`
- **テストスイート実行**: `tests/test_*.sh`（個別のテストやドキュメント同期検証も単体実行可能）

```bash
./tests/run.sh
./tests/test_shell_startup.sh
./tests/test_install_symlinks.sh
./tests/test_update_script.sh
./tests/test_runner.sh
./scripts/update_zsh_docs.sh --check
```
