'use strict';
const languages = new Set(['python','typescript','javascript','typescriptreact','javascriptreact','swift','go','rust']);
const reserved = new Set('as and async await break case class const continue def do else enum false fn for from func function if import in interface is let loop match mut nil none not null of or pass range return self static struct switch this throw true try type var while with yield _'.split(' '));
const digits = 'zero one two three four five six seven eight nine ten'.split(' ');
function name(text) {
  if (!/^[A-Za-z_][A-Za-z_0-9]*$/.test(text) || reserved.has(text.toLowerCase())) return null;
  return text.length === 1 ? text.toLowerCase() : text;
}
function print(lang, words) {
  const args = /^print +(.+)$/i.exec(words);
  if (!args) return null;
  const value = /^hello world$/i.test(args[1]) ? '"Hello World"' :
    lang === 'python' && /^x hello world$/i.test(args[1]) ? 'x, "Hello World"' : name(args[1]);
  if (value === null) return null;
  switch (lang) {
    case 'python': case 'swift': return 'print(' + value + ')';
    case 'go': return 'fmt.Println(' + value + ')';
    case 'rust': return 'println!("{}", ' + value + ');';
    default: return 'console.log(' + value + ');';
  }
}
function convert(lang, line, unit='    ', eol='\n') {
  if (!languages.has(lang) || line.length > 300 || /[\r\n]/.test(line)) return null;
  const pad = /^[ \t]*/.exec(line)[0];
  const text = line.trim().replace(/[.?!]$/, '').replace(/[ \t]+/g,' ');
  if (/^(?:new ?line|next line)(?: (?:and )?indent)?$/i.test(text))
    return pad + eol + pad + (/indent$/i.test(text) ? unit : '');
  const single = print(lang,text);
  if (single) return pad + single;
  const m = /^for (\w+) in range(?: (?:of )?(\w+)|\((\w+)\))([,:.]? new ?line(?: (?:and )?indent)?(?:[.,:]? (.+))?)?$/i.exec(text);
  if (!m) return null;
  const x = name(m[1]), raw = m[2] || m[3];
  const index = digits.indexOf(raw.toLowerCase());
  const y = index >= 0 ? String(index) : /^(?:0|[1-9][0-9]{0,5})$/.test(raw) ? raw : name(raw);
  if (!x || !y || x === y) return null;
  let head;
  switch(lang) {
    case 'python': head = 'for '+x+' in range('+y+'):'; break;
    case 'swift': head = 'for '+x+' in 0..<'+y+' {'; break;
    case 'rust': head = 'for '+x+' in 0..'+y+' {'; break;
    case 'go': head = 'for '+x+' := 0; '+x+' < '+y+'; '+x+'++ {'; break;
    default: head = 'for (let '+x+' = 0; '+x+' < '+y+'; '+x+'++) {';
  }
  if (!m[4]) return pad + head;
  const body = m[5] ? print(lang,m[5]) : '';
  if (body === null) return null;
  return pad + head + eol + pad + unit + body + (body && lang !== 'python' ? eol + pad + '}' : '');
}
module.exports = { convert };
