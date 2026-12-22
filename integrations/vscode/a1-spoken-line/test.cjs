'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const {convert} = require('./grammar');
const {applyLine} = require('./extension');
const loop='For X in range of Y';
const examples = [
 ['python',loop+'.','for x in range(y):'],
 ['python',loop+', new line print X.', 'for x in range(y):\n    print(x)'],
 ['python','Print X Hello World.', 'print(x, "Hello World")'],
 ['python','New line.', '\n'],
 ['python','  new line indent', '  \n      '],
 ['python','for i in range of ten new line','for i in range(10):\n    '],
 ['python','print inputValue','print(inputValue)'],
 ['javascript',loop,'for (let x = 0; x < y; x++) {'],
 ['typescript',loop+' new line print X', 'for (let x = 0; x < y; x++) {\n    console.log(x);\n}'],
 ['go',loop,'for x := 0; x < y; x++ {'],
 ['rust',loop,'for x in 0..y {'],
 ['swift',loop,'for x in 0..<y {'],
 ['markdown',loop,null], ['plaintext','New line.',null], ['python','for if in range of y',null],
 ['python','for x in range of X',null], ['python','for x in range of 09',null],
 ['python','print x()',null], ['python','I said '+loop,null], ['python','print x\nprint y',null],
 ['python',loop+' new line run it',null], ['python','new line of products',null]
];
for (const [lang, input, output] of examples) test(lang+' '+input,()=>assert.equal(convert(lang,input),output));
test('one bounded edit with native indentation and EOL',()=>{
 const changes=[];
 const editor={document:{languageId:'python',uri:{scheme:'file'},eol:2,lineAt:()=>({text:'  '+loop+' new line print x',range:'current'})},
  selections:[{}],selection:{isEmpty:true,active:{line:1,character:loop.length+19}},options:{tabSize:2,insertSpaces:true}};
 const api={window:{activeTextEditor:editor},EndOfLine:{CRLF:2}};
 const edit={replace:(range,text)=>changes.push([range,text])};
 assert.equal(applyLine(editor,edit,api),true);
 assert.deepEqual(changes,[['current','  for x in range(y):\r\n    print(x)']]);
 editor.selection.active.character=1;
 assert.equal(applyLine(editor,edit,api),false);
 editor.selection.active.character=loop.length+19;
 editor.selection.isEmpty=false;
 assert.equal(applyLine(editor,edit,api),false);
 editor.selection.isEmpty=true;
 editor.selections.push({});
 assert.equal(applyLine(editor,edit,api),false);
 editor.selections.pop();
 api.window.activeTextEditor=null;
 assert.equal(applyLine(editor,edit,api),false);
 assert.equal(changes.length,1);
});
