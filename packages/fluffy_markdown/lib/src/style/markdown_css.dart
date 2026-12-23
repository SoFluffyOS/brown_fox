/// A plain style sheet for the elements Markdown makes, for light and dark
/// themes alike: its lines and fills are translucent grey over whatever is
/// behind, and the text keeps the color around it.
///
/// Add your own rules after it, as in `'$markdownCss a { color: teal }'`.
const String markdownCss = '''
body { margin: 0 }
body > :first-child { margin-top: 0 }
body > :last-child { margin-bottom: 0 }
h1, h2, h3, h4, h5, h6 { font-weight: 600; line-height: 1.25; margin: 1.5em 0 .6em }
h1 { font-size: 1.9em }
h2 { font-size: 1.45em }
h3 { font-size: 1.2em }
h4, h5, h6 { font-size: 1em }
h1, h2 { padding-bottom: .3em; border-bottom: 1px solid rgba(128, 128, 128, .3) }
p, ul, ol, blockquote, pre, table { margin: 0 0 1em }
ul, ol { padding-left: 1.8em }
li > ul, li > ol, li > p:last-child { margin-bottom: 0 }
li + li { margin-top: .25em }
a { color: #2f7fd8; text-decoration: none }
code { font-family: ui-monospace, Menlo, Consolas, monospace; font-size: .88em; background: rgba(128, 128, 128, .18); padding: .15em .4em; border-radius: 5px }
pre { background: rgba(128, 128, 128, .14); padding: 14px 16px; border-radius: 8px; overflow: auto; line-height: 1.5 }
pre code { background: none; padding: 0 }
blockquote { padding: 0 1em; border-left: 4px solid rgba(128, 128, 128, .4); opacity: .8 }
table { border-collapse: collapse }
th, td { border: 1px solid rgba(128, 128, 128, .35); padding: 6px 13px }
th { font-weight: 600; background: rgba(128, 128, 128, .12) }
hr { height: 2px; border: 0; background: rgba(128, 128, 128, .3); margin: 1.6em 0 }
img { max-width: 100% }
li:has(> input) { list-style: none }
li > input { margin: 0 .4em 0 -1.4em }
''';
