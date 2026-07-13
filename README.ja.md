# agent-trace

**並列で動くAIコーディングエージェントのセッション可視化＋ファイル競合警告。**

[English README](README.md)

同じプロジェクトで複数のAIエージェント（Claude Code、Codex、Gemini CLIなど）を
並列に走らせると、互いの編集を上書きし合うことがあります。agent-traceは
各セッションを互いに「見える化」します：

- **セッション登録** — セッション開始時に自分自身（エージェント種別・ブランチ・目的）を登録
- **編集フットプリント** — ファイル編集をセッションごとに記録
- **競合警告** — 他の*アクティブな*セッションが最近編集したファイルを編集しようと
  すると、コンテキストに警告を注入（*別のgit worktree*で同じファイルを触っている
  場合も検知）
- **ステータス表示** — `agent-trace status` で「今、誰が何をやっているか」を一覧

技術選定は意図的に地味です：**bash + SQLite（WALモード）のみ。デーモンなし、
ネットワークなし、MCPサーバーなし**。Claude Code統合は純粋なフックなので、
伝えるべきことがあるとき以外はコンテキストを1トークンも消費しません。

agent-traceは意図的に「誰が何を編集しているか」の把握だけを担当します。
エージェント同士の会話も必要なら、任意のエージェント間メッセージングツールと
組み合わせてください。特定のツールへの依存や統合はありません。

## 必要環境

- `bash` と `sqlite3` ≥ 3.38（どちらもmacOS標準装備。主要Linuxディストリビューションにもあり）

## インストール

```bash
git clone https://github.com/togishima/agent-trace.git
cd agent-trace
./install.sh
```

インストーラーは以下を行います：

1. CLIを `~/.agents/agent-trace/bin/agent-trace` にコピー
   （`~/.local/bin` があればsymlinkも作成）
2. `~/.claude/settings.json` に5つのフックをマージ
   （事前にタイムスタンプ付きバックアップを作成。導入済みならスキップ）
3. Claude Code用 `/agent-trace` コマンドをインストール

インストール後、Claude Codeセッションを再起動するとフックが有効になります。

## 仕組み

| フック | 役割 |
|--------|------|
| `SessionStart` | セッションを登録し、同一プロジェクトの他のアクティブセッションを通知 |
| `UserPromptSubmit` | 最初のプロンプトをそのセッションの「目的」として記録 |
| `PreToolUse` (Edit/Write) | 他のアクティブセッションが最近同じファイルを編集していたら警告 |
| `PostToolUse` (Edit/Write) | 編集を記録 |
| `SessionEnd` | セッション終了をマーク |

状態はすべて `~/.agents/agent-trace/trace.db`（SQLite・WALモード）に保存されます。
6時間活動のないセッションはアクティブ扱いから外れます
（`AGENT_TRACE_ACTIVE_TTL` で変更可能）。

## CLI

```
agent-trace status [--all|--project DIR]   アクティブセッションと編集中ファイルを表示
agent-trace files [FILE]                   FILEを触ったセッション一覧 / 競合ホットスポット一覧
agent-trace prune [DAYS]                   DAYS日より古い記録を削除（デフォルト7）
```

### 汎用API（Codex・Gemini CLI・スクリプトなど）

シェルコマンドを実行できるエージェントならフックなしで参加できます：

```
agent-trace register --session ID [--agent NAME] [--project DIR] [--intent TEXT]
agent-trace touch    --session ID --file PATH [--op OP]
agent-trace check    --file PATH [--session ID]
agent-trace end      --session ID
```

Codex CLI向けの推奨セットアップ（`AGENTS.md` への指示記載）は
[docs/codex.md](docs/codex.md) を参照してください。

## worktree対応

編集の突合は、絶対パスの完全一致に**加えて**「リポジトリの同一性＋リポジトリ相対
パス」でも行います。同じリポジトリのworktreeはすべてgitの*common dir*を共有して
おり、agent-traceはこれをリポジトリのIDとして使います。そのため、別々のworktree
で同じ `src/auth.ts` を編集しているセッション同士も警告し合い、警告には
`in another worktree (<パス>)` と相手側のパスが表示されます。兄弟worktreeの
セッションは `SessionStart` の通知・`status`・`files` のホットスポット一覧にも
互いに現れます。gitリポジトリ外のファイルは従来どおり絶対パス一致で判定します。

## 制限事項

- 警告は助言（コンテキスト注入）であり、編集をブロックしません。

## テスト

```bash
tests/run.sh
```

## ライセンス

[MIT](LICENSE)
