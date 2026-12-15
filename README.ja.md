[English](README.md) | 日本語

# cc-skill-context-injector

Agent SKILLのSKILL.mdを改変せずにAIへの指示(Context)を書き足す(Inject)仕組みを提供するプラグイン。

この日本語版READMEが正本で、英語版の README.md は、これを訳したものです。食い違いがあれば、日本語版を優先してください。

## このプラグインが解決したい問題

外部から入手して導入したSKILL.mdを微修正したい場面は多いはずです。
（例：Anthropic公式のSkill CreatorにはSKILLの命名則が書かれていないので、追記したい）
しかし本家(Original)のSKILL.mdが更新されると、手元の修正との間で分岐が起きてしまい、オリジナルの更新への追従と手元の修正の両立が難しくなってしまいます。

また、例えば外部SKILLの管理にAgent Package Manager (APM)等を使っている場合、APM由来のSKILLを手元で修正すると、以降はAPM経由での本家の更新の取り込みが失敗します。

一方で、微修正のためだけに、Gitリポジトリを丸ごとフォークするのも面倒です。

## このプラグインが提供するソリューション

この`cc-skill-context-injector`は、
外部由来のSKILL.mdを修正することなく、追加のプロンプト (Context)を当該SKILLに追記します。
例えばSkill Creatorに対しては`.claude/cc-skill-context-injector/context/skill-creator.md`を作成すると、
Skill Creatorが発動する度に`skill-creator.md`の中身が追記される仕組みです。

この仕組みを使うことで、
外部由来のSKILL.mdを改変せずに任意の指示を当該SKILLに追記でき、SKILLのカスタマイズ要求とメンテナンス性の両立が実現します。

## 動作環境

- 対応OS: macOS
  - Linux と Windows（コマンドプロンプト、PowerShell、WSL）は未検証です。
- 依存パッケージ: jq
  - 最近の macOS にはデフォルトで `/usr/bin/jq` が入っています。入っていなければ、別途インストールしてください。
- 動作確認済 Claude Code: 2.1.347

## インストール

```sh
claude plugin marketplace add f-kana/cc-skill-context-injector
claude plugin install cc-skill-context-injector@cc-skill-context-injector
```

## 使い方

`.claude/cc-skill-context-injector/context/<SKILL名>.md` を作ると、そのSKILLが呼ばれる度に、中身がContextへ追記されます（以下、このファイルをContextファイルと呼びます）。

- 全プロジェクト共通のContextは、`~/.claude/cc-skill-context-injector/context/` に置きます（`CLAUDE_CONFIG_DIR` を設定している場合は、その下）。
  プロジェクト用と両方あれば、ユーザー用、プロジェクト用の順に追記します。
- プロジェクト用は、Claude Codeを起動したディレクトリの `.claude/` から探します。
  サブディレクトリで起動すると、リポジトリのルートにあるファイルは読まれません。
- プラグイン由来のSKILL（`プラグイン名:SKILL名`）も、プラグイン名を除いた `SKILL名.md` で探します。
  プラグインが違っても、同名のSKILLには同じContextが追記されます。

動作確認用の例として `examples/.claude/cc-skill-context-injector/context/skill-creator.md` が同梱されています。プロジェクトまたはホームディレクトリにコピーすると、Skill Creatorに命名則と、Claude Code独自の拡張（引数など）の説明が追記されます。

1つのSKILLへの追記は、ユーザー用とプロジェクト用を合わせて10,000文字までにしてください。
制限値を超えると、Claudeに渡るのは先頭だけで、全文を読むようには指示されません。
制限値を超えたときは、このプラグインが警告を出します。

## 注意点

- SKILL.mdへのプロンプト (Context)の追記しかできません。元々のSKILL.mdの記述は消せないので、例えばSKILL.mdとInjectするContextに正反対のことが書かれていると、AIは確率論に従ってどちらかの指示を無視することがあります。
- 追記したContextに強制力はありません。
- クローンしたリポジトリに `.claude/cc-skill-context-injector/` が含まれていると、その中のContextファイルも、SKILLが呼ばれる度に追記されます。中身はAIへの指示なので、信頼できないリポジトリでは、CLAUDE.mdと同じように、このディレクトリの中身を確認してください。

## その他 詳細仕様

- プロジェクト毎のインストール時は、シンボリックリンクは無視します。
  - リポジトリの外のファイル（`~/.ssh` など）をContextに読み込ませないためです。
  - ユーザーのホームディレクトリへのインストール時はシンボリックリンクに対応します。

## 開発

テストは `tests/run.sh` です（bashとjqだけで動きます）。
インストールせずに試すには、`claude --plugin-dir .` を使います。

リリースのたびに `plugin.json` の `version` を上げ、`claude plugin tag --push` でタグを打ちます。
`version` が変わらないと、利用者の手元は更新されません。
