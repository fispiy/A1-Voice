# A1 Spoken Line

Optional local VS Code fallback for a command already inserted as plain English. It uses no network, clipboard, microphone, background watcher, or files outside the active document.

In a supported source file, place the caret at the end of a spoken command on its own line and press **Command–Option–L**. For example, `For X in range of Y, new line, print X.` becomes a language-aware loop using the editor's indentation and line endings. One Undo restores the original line.

Run `node --test test.cjs` to verify the closed grammar. Launch a development host with `code --extensionDevelopmentPath="$PWD"`. This remains an optional development integration; it is not marketplace-published.
