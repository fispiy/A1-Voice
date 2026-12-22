'use strict';
const { convert } = require('./grammar');

function applyLine(editor, edit, api) {
  const doc = editor.document;
  if (editor !== api.window.activeTextEditor || !['file','untitled'].includes(doc.uri.scheme)
      || editor.selections.length !== 1 || !editor.selection.isEmpty) return false;
  const line = doc.lineAt(editor.selection.active.line);
  if (line.text.length > 300 || editor.selection.active.character < line.text.trimEnd().length) return false;
  const width = editor.options.tabSize;
  const spaces = Number.isInteger(width) && width >= 1 && width <= 16 ? width : 4;
  const unit = editor.options.insertSpaces === false ? '\t' : ' '.repeat(spaces);
  const result = convert(doc.languageId, line.text, unit, doc.eol === api.EndOfLine.CRLF ? '\r\n' : '\n');
  if (result === null) return false;
  edit.replace(line.range, result);
  return true;
}

function activate(context) {
  const api = require('vscode');
  context.subscriptions.push(api.commands.registerTextEditorCommand('a1.convertLine', (editor, edit) => {
    if (!applyLine(editor, edit, api)) {
      api.window.setStatusBarMessage('A1 · Place the caret at the end of a spoken command in a supported file.', 3000);
    }
  }));
}
module.exports = { activate, applyLine };
